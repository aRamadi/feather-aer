#!/usr/bin/env python3
"""Publishes an IPA as a release, with a source that lists every release.

The source is attached to the release, so this address always has the newest one:
https://github.com/<owner>/<repo>/releases/latest/download/app-repo.json

Usage: publish.py <ipa> [--only-write <releases.json>]
"""

import datetime
import json
import os
import pathlib
import plistlib
import re
import subprocess
import sys
import zipfile

REPO = os.environ["GITHUB_REPOSITORY"]
SITE = f"https://github.com/{REPO}"
# Not "v", which the original Feather's tags start with.
PREFIX = "aer-"
IPA = "Risha.ipa"
# What it was called before.
OLD_IPA = "Feather.ipa"
SOURCE = "app-repo.json"


def gh(*args, check=True):
    result = subprocess.run(["gh", *args], text=True, capture_output=True)
    if check and result.returncode:
        sys.exit(f"gh {args[0]} {args[1]} failed: {result.stderr.strip()}")
    return result


def order(version):
    return [int(part) for part in re.findall(r"\d+", version)]


def read_app(ipa):
    with zipfile.ZipFile(ipa) as package:
        name = next(n for n in package.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n))
        return plistlib.loads(package.read(name))


def read_changes(version):
    text = (pathlib.Path(__file__).parent / "CHANGELOG.md").read_text()
    found = re.search(rf"^## {re.escape(version)}\n(.*?)(?=^## |\Z)", text, re.M | re.S)
    return found.group(1).strip() if found else "Improvements and fixes."


def make_source(info, size, changes, releases):
    version = info["CFBundleShortVersionString"]

    def entry(version, date, size, changes, name=IPA):
        return {
            "version": version,
            "date": date,
            "localizedDescription": changes,
            "downloadURL": f"{SITE}/releases/download/{PREFIX}{version}/{name}",
            "size": size,
            "minOSVersion": info["MinimumOSVersion"],
        }

    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    versions = [entry(version, now, size, changes)]
    for release in releases:
        other = release["tag_name"].removeprefix(PREFIX)
        ipa = next((a for a in release["assets"] if a["name"] in (IPA, OLD_IPA)), None)
        if release["draft"] or not release["tag_name"].startswith(PREFIX) or other == version or not ipa:
            continue
        versions.append(entry(other, release["published_at"], ipa["size"], release["body"] or "", ipa["name"]))
    versions.sort(key=lambda v: order(v["version"]), reverse=True)

    newest = versions[0]
    icon = f"https://raw.githubusercontent.com/{REPO}/main/Feather/Resources/Assets.xcassets/AppIcon.appiconset/Risha-Any.png"
    return {
        "name": "Risha",
        "identifier": "aer.feather.source",
        "subtitle": "Builds of Risha",
        "website": SITE,
        "iconURL": icon,
        "tintColor": "14898f",
        "apps": [{
            "name": "Risha",
            "bundleIdentifier": info["CFBundleIdentifier"],
            "developerName": REPO.split("/")[0],
            "subtitle": "On-device signing application",
            "localizedDescription": "An on-device signer based on Feather, with Apple TV installs, background installs and self-updating.",
            "iconURL": icon,
            "tintColor": "14898f",
            "category": "utilities",
            "versions": versions,
            "version": newest["version"],
            "versionDate": newest["date"],
            "versionDescription": newest["localizedDescription"],
            "downloadURL": newest["downloadURL"],
            "size": newest["size"],
            "appPermissions": {},
            "screenshotURLs": [],
        }],
        "news": [],
    }


def main():
    ipa = pathlib.Path(sys.argv[1])
    info = read_app(ipa)
    version = info["CFBundleShortVersionString"]
    tag = PREFIX + version
    changes = read_changes(version)

    test = "--only-write" in sys.argv
    if test:
        releases = json.loads(pathlib.Path(sys.argv[3]).read_text())
    else:
        releases = json.loads(gh("api", f"repos/{REPO}/releases?per_page=100").stdout)

    source = make_source(info, ipa.stat().st_size, changes, releases)
    path = ipa.with_name(SOURCE)
    path.write_text(json.dumps(source, indent=2, ensure_ascii=False) + "\n")
    if test:
        return

    commit = os.environ["GITHUB_SHA"]
    title = f"Risha {version}"
    is_newest = source["apps"][0]["version"] == version

    # A version that's built again replaces the one before it.
    if gh("release", "view", tag, "-R", REPO, check=False).returncode == 0:
        gh("release", "upload", tag, str(ipa), str(path), "-R", REPO, "--clobber")
        if gh("api", f"repos/{REPO}/git/ref/tags/{tag}", check=False).returncode == 0:
            gh("api", "-X", "PATCH", f"repos/{REPO}/git/refs/tags/{tag}", "-f", f"sha={commit}", "-F", "force=true")
    else:
        # Nobody sees it until both files are there.
        gh("release", "create", tag, str(ipa), str(path), "-R", REPO, "--draft",
           "--target", commit, "--title", title, "--notes", changes)

    gh("release", "edit", tag, "-R", REPO, "--draft=false", "--title", title, "--notes", changes,
       f"--latest={'true' if is_newest else 'false'}")
    print(f"Published {SITE}/releases/tag/{tag}")


if __name__ == "__main__":
    main()
