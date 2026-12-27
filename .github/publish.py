#!/usr/bin/env python3
"""Publishes an IPA as a release, and adds it to the source, which lists every release.

The source is kept in the repository, so its address never changes:
https://raw.githubusercontent.com/<owner>/<repo>/refs/heads/main/source.json
It's also attached to the release, as copies of Risha before 3.5.4 look for it there.

Usage: publish.py <ipa> [--only-write <releases.json>]
"""

import base64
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
PREFIX = "Risha-"
IPA = "Risha.ipa"
# What it was called before.
OLD_IPA = "Feather.ipa"
SOURCE = "source.json"
OLD_SOURCE = "app-repo.json"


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


def plain(text):
    """Notes without Markdown's marks. Releases on GitHub show those, but apps that read the source don't."""
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
    text = re.sub(r"\*\*(.+?)\*\*", r"\1", text)
    return re.sub(r"`([^`]+)`", r"\1", text)


def make_source(info, size, changes, releases):
    version = info["CFBundleShortVersionString"]

    def entry(version, date, size, changes, name=IPA):
        return {
            "version": version,
            "date": date,
            "localizedDescription": plain(changes),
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
    icon = f"https://raw.githubusercontent.com/{REPO}/main/Risha/Resources/Assets.xcassets/AppIcon.appiconset/Risha-Any.png"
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


def save_source(text, version):
    """Saves the source to main. This doesn't start another build."""
    address = f"repos/{REPO}/contents/{SOURCE}"
    current = gh("api", f"{address}?ref=main", "--jq", ".sha", check=False)
    replaced = ["-f", f"sha={current.stdout.strip()}"] if current.returncode == 0 else []
    gh("api", "-X", "PUT", address, "-f", f"message=Add {version} to the source [skip ci]", "-f", "branch=main",
       "-f", f"content={base64.b64encode(text.encode()).decode()}", *replaced)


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
    path = ipa.with_name(OLD_SOURCE)
    text = json.dumps(source, indent=2, ensure_ascii=False) + "\n"
    path.write_text(text)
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
    # Last, so that it never lists something that isn't there yet.
    save_source(text, version)
    print(f"Published {SITE}/releases/tag/{tag}")


if __name__ == "__main__":
    main()
