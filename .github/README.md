<div align="center">

<img title="Risha" alt="Risha" height="128" src="../Risha/Resources/Assets.xcassets/AppIcon.appiconset/Risha-Any.png">

# Risha

An on-device signer and installer for iPhone, iPad and Apple TV apps, using your own developer certificate. Based on [Feather](https://github.com/claration/feather).

*Risha* (ريشة) is Arabic for feather.

[![Release](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2FaRamadi%2Frisha%2Frefs%2Fheads%2Fmain%2Fsource.json&query=%24.apps%5B0%5D.version&prefix=v&label=release&color=blue)](https://github.com/aRamadi/risha/releases/latest)
[![License](https://img.shields.io/badge/license-GPL--3.0-c06ba8)](../LICENSE)

</div>

Risha was called Feather AER before 3.2.0. It's a separate project, and isn't affiliated with Feather's developers. Please report problems with it here, not to them.

> [!NOTE]
> Risha is a personal project, developed with AI assistance ("vibe coded") for the maintainer's own use. It's shared as is, without warranty. Back up anything important before you rely on it.

## What's different

### Apple TV

- **Install tvOS apps over Wi-Fi.** Pair an Apple TV with the code on its screen, then install to it from the Library. It doesn't need a computer or a VPN.
- **tvOS apps are labelled**, and show their icons in the wide Apple TV shape, in both Library and Sources.
- **tvOS apps are detected automatically.** Only certificates with a tvOS profile are offered when signing them.
- **Checks before installing.** Risha warns you if the app's profile has expired, isn't for tvOS, or doesn't include that Apple TV.

### Installing

- **Fully Local works again.** It relied on backloop.dev, whose certificate was revoked. Risha now makes its own local certificate on your device, which you install and trust once. You can also use a certificate for your own domain. The local certificate and paired Apple TVs are kept through updates, even if you sign them another way.
- **Install errors in plain language,** with what caused them and what to do.
- **Links ask first** before they add a certificate or a source.
- **Installs run in the background.** Swipe the install sheet away and carry on. Each install shows its progress in a pill, and several can run at once.
- **Risha can update itself.** Settings > Updates downloads, signs and installs a new version without losing your data, and can go back to an older one. It only checks by itself if you turn that on.

### Signing

- **Use Certificate's Bundle ID** signs an app with the identifier its profile was made for, which features such as push notifications need.
- **Edit entitlements** for each app, see which ones your certificate doesn't allow, and save them as presets.
- **Fix Shared App Data** makes an app and its widgets, Top Shelf and other extensions share data through a group your certificate allows.
- **Separate Keychain** keeps each app's saved logins apart from other apps signed with the same certificate.
- **Signing History** keeps the bundle ID, keychain groups and shared groups each app was signed with, for each certificate, to use again.
- **Updates** lists the apps in your Library that have a newer version in their source. One tap downloads it, signs it with the same options as last time and installs it.
- **Checks before signing.** Risha warns you if an app is still encrypted, isn't made for your device or won't fit, or if your device isn't in the certificate's profile.
- **Sign Several Apps** at once from your Library, each the way it was signed last time.
- **Info.plist editor.** Add, change or remove entries when you sign an app.
- **Fix File Picker** and **Enable iPhone Duo Support** for apps that need them.
- **Saved Tweaks** keeps your .dylib, .deb, .framework, .bundle and .appex files in Risha, to choose from when you sign an app. A .zip or folder of them becomes a group that's added as one, and any tweak can be added automatically to every app or to the ones you pick.
- **Logs.** Watch each signing step live, including every tweak and any error. Each app you sign or install keeps its own log, with a button to copy it. Risha also warns you when an install stops making progress.
- **Unique IDs** sign apps with an ID that starts with your certificate's, so more than one can be installed, and each can use its own shared group.
- **Add Profile to Extensions** gives widgets, Top Shelf and other extensions the profile some need to find data they share with the app.
- **Signing progress** is shown as a percentage.
- **Apps are sent to iOS without extra encryption**, which was the slowest part of sending them. They never leave your device. **Compatible Installs** in Settings goes back to the slower way.
- **Faster signing and installing.** Files are hashed with Apple's own code on every core, and installs send the app straight from its files instead of packaging it first.
- **Certificates are grouped by device**, with iPhone and iPad ones apart from Apple TV ones.

### Other changes

- **Storage Used** shows what takes up space and clears what isn't needed.
- **Tab bar settings** show or hide names, shrink the bar while scrolling, and choose the tab Risha opens on.
- The donation card is gone from Settings.

## Download

Add this source in Risha, under **Sources**. Its address never changes, and new versions show up in it by themselves:

```
https://raw.githubusercontent.com/aRamadi/risha/refs/heads/main/source.json
```

Or get `Risha.ipa` from the [latest release](https://github.com/aRamadi/risha/releases/latest). Sign it with your own certificate, as the builds aren't signed for any device.

## Setup

### Fully Local

1. In Risha, open **Settings > Installation** and tap **Install Local Certificate**. Allow the download in Safari.
2. In the iPhone's Settings app, open **Profile Downloaded** and install it.
3. Go to **General > About > Certificate Trust Settings** and turn on **Risha Local Root CA**. It's called **Feather Local Root CA** if you installed it before the app became Risha.

The certificate is made on your device and only works for localhost addresses.

### Apple TV

You need a certificate with a tvOS profile that includes your Apple TV's UDID. One for iPhone only won't work.

1. On the Apple TV, open **Settings > Remotes and Devices > Remote App and Devices** and stay on that screen.
2. In Risha, open **Settings > Installation > Apple TV**, tap your Apple TV and enter its code.
3. Tap the paired Apple TV if you need to copy its UDID.
4. Import and sign a tvOS app, tap **Install**, and choose the Apple TV.

### Updating Risha

1. Open **Settings > Updates**. If there's a new version, tap **Update**.
2. Risha downloads it and signs it with the same certificate as the copy you're using.
3. Leave Risha open until it closes by itself.

You can also import `Risha.ipa` and sign it yourself. Tap **Identifier > Update This Copy of Risha** before signing, so it replaces the copy you have.

The bundle ID changed to `com.ramadi.risha` in 3.3.0. If you're on 3.1.0 or older, install 3.2.0 first, as those versions don't recognise the new ID as an update.

### Backing up and moving

**Settings > Backup** saves everything Risha keeps to one encrypted file: certificates, sources, settings, signing history, logs, pairings, apps and tweaks. You can leave out apps and tweaks to keep it small.

To move to a copy with another bundle ID, make a backup in the old one, save it outside Risha's own folder, and restore it in the new one. Delete the old copy only once you've checked that everything is there.

## Also in Risha

- Sign and install apps on your device, with no tracking or analytics.
- Supports [AltStore](https://faq.altstore.io/distribute-your-apps/make-a-source#apps) repositories.
- Change an app's name, icon, identifier, appearance and other options when signing.
- Inject `.deb`, `.dylib`, `.framework`, `.bundle` and `.appex` tweaks, using [Ellekit](https://github.com/tealbathingsuit/ellekit).

## Building

You need a Mac with Xcode 26.

```bash
git clone https://github.com/aRamadi/risha.git
cd risha
make iphoneos
```

The IPA is saved as `packages/Risha.ipa`.

## Credits

Risha is based on [Feather](https://github.com/claration/feather) by [Samara](https://github.com/claration) and its contributors, who made nearly all of it. If you like the app, please [sponsor them](https://github.com/sponsors/claration).

- [Ksign](https://github.com/Nyasami/Ksign) - The idea for signing with the certificate's bundle ID.
- [RyukSign](https://github.com/faroukbmiled/RyukSign) - Fix File Picker and iPhone Duo support are based on it, and the ideas for the Info.plist editor, storage screen and tab bar settings.
- [Quill](https://github.com/NuzProjects/Quill) - The ideas for checking apps before signing, explaining install errors, asking before links add things, and updating in one tap.
- [kara-ui](https://github.com/hzblj/kara-ui) - A way to bring back the tab bar when scrolling up.
- [idevice](https://github.com/jkcoxson/idevice) - Backend for builds with this included, used for communication with `installd`, and for pairing with and installing to an Apple TV.
- [Vapor](https://github.com/vapor/vapor) - A server-side Swift HTTP web framework.
- [Zsign](https://github.com/zhlynn/zsign) - Allowing to sign on-device, reimplimented to work on other platforms such as iOS.
- [Zsign-Package](https://github.com/khcrysalis/Zsign-Package) and [IDeviceKit](https://github.com/khcrysalis/IDeviceKit) - Swift packages for Zsign and idevice, included here with changes. The local certificate is also based on unfinished work from the Feather repository.
- [LiveContainer](https://github.com/LiveContainer/LiveContainer) - Fixes/some help
- [Nuke](https://github.com/kean/Nuke) - Image caching.
- [Asspp](https://github.com/Lakr233/Asspp) - Some code for setting up the http server.
- [plistworker](https://github.com/palera1n/plistworker) - Hosted on https://api.palera.in, This repository is the new repository for plistserver (now plistworker), the original repository is going to be abandoned due to the current owner not wanting to transfer because of the stars, even though I asked them to fork it in the first place, and it being primarily used for [Feather](https://github.com/claration/feather)'s userbase.

## License

Licensed under the GPL-3.0, like the original. See [LICENSE](../LICENSE).
