<div align="center">

<img title="Feather" alt="Feather" height="180" src="landing.png">

# Feather AER

A personal fork of [Feather](https://github.com/claration/feather), the on-device signer and installer for developer certificates.

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="demo-dark.png"><source media="(prefers-color-scheme: light)" srcset="demo-light.png"><img alt="Feather" src="demo-light.png"></picture></p>

</div>

This fork isn't affiliated with Feather's developers. Please report problems with it here, not to them.

## What's different

### Apple TV

- **Install tvOS apps over Wi-Fi.** Pair an Apple TV with the code on its screen, then install to it from the Library. It doesn't need a computer or a VPN.
- **tvOS apps are labelled**, and show their icons in the wide Apple TV shape, in both Library and Sources.
- **tvOS apps are detected automatically.** Only certificates with a tvOS profile are offered when signing them.
- **Checks before installing.** Feather warns you if the app's profile has expired, isn't for tvOS, or doesn't include that Apple TV.

### Installing

- **Fully Local works again.** It relied on backloop.dev, whose certificate was revoked. Feather now makes its own local certificate on your device, which you install and trust once. You can also use a certificate for your own domain. The local certificate and paired Apple TVs are kept through updates, even if you sign them another way.
- **Installs run in the background.** Swipe the install sheet away and carry on. Each install shows its progress in a pill, and several can run at once.
- **Feather can update itself.** Import a newer build, sign it, and install it over the copy you're using without losing your data. It never checks for updates by itself.

### Signing

- **Use Certificate's Bundle ID** signs an app with the identifier its profile was made for, which features such as push notifications need.
- **Edit entitlements** for each app, see which ones your certificate doesn't allow, and save them as presets.
- **Fix Shared App Data** makes an app and its widgets, Top Shelf and other extensions share data through a group your certificate allows.
- **Separate Keychain** keeps each app's saved logins apart from other apps signed with the same certificate.
- **Signing History** keeps the bundle ID, keychain groups and shared groups each app was signed with, for each certificate, to use again.
- **Updates** lists the apps in your Library that have a newer version in their source.
- **Sign Several Apps** at once from your Library, each the way it was signed last time.
- **Saved Tweaks** keeps your .dylib and .deb files in Feather, to choose from when you sign an app.
- **Install Log** shows each step of your last installs, with a button to copy it. Feather also warns you when an install stops making progress.
- **Unique IDs** sign apps with an ID that starts with your certificate's, so more than one can be installed, and each can use its own shared group.
- **Add Profile to Extensions** gives widgets, Top Shelf and other extensions the profile some need to find data they share with the app.
- **Signing progress** is shown as a percentage.
- **Apps are sent to iOS without extra encryption**, which was the slowest part of sending them. They never leave your device. **Compatible Installs** in Settings goes back to the slower way.
- **Faster signing and installing.** Files are hashed with Apple's own code on every core, and installs send the app straight from its files instead of packaging it first.
- **Certificates are grouped by device**, with iPhone and iPad ones apart from Apple TV ones.

### Other changes

- The donation card is gone from Settings, and the version is labelled AER.

> [!NOTE]
> Apple TV support is new and hasn't been tested much on real devices.

## Download

Add this source in Feather, under **Sources**. Every build updates it by itself:

```
https://github.com/aRamadi/feather-aer/releases/latest/download/app-repo.json
```

Or get `Feather.ipa` from the [latest release](https://github.com/aRamadi/feather-aer/releases/latest). Sign it with your own certificate, as the builds aren't signed for any device.

## Setup

### Fully Local

1. In Feather, open **Settings > Installation** and tap **Install Local Certificate**. Allow the download in Safari.
2. In the iPhone's Settings app, open **Profile Downloaded** and install it.
3. Go to **General > About > Certificate Trust Settings** and turn on **Feather Local Root CA**.

The certificate is made on your device and only works for localhost addresses.

### Apple TV

You need a certificate with a tvOS profile that includes your Apple TV's UDID. One for iPhone only won't work.

1. On the Apple TV, open **Settings > Remotes and Devices > Remote App and Devices** and stay on that screen.
2. In Feather, open **Settings > Installation > Apple TV**, tap your Apple TV and enter its code.
3. Tap the paired Apple TV if you need to copy its UDID.
4. Import and sign a tvOS app, tap **Install**, and choose the Apple TV.

### Updating Feather

1. Download the new version from the source above, or import its `Feather.ipa`, and start signing it, with the same certificate as the copy you're using.
2. Tap **Identifier > Update This Copy of Feather**, then save and sign.
3. Install it, and leave Feather open until it closes by itself.

## Also in Feather

- Sign and install apps on your device, with no tracking or analytics.
- Supports [AltStore](https://faq.altstore.io/distribute-your-apps/make-a-source#apps) repositories.
- Change an app's name, icon, identifier, appearance and other options when signing.
- Inject `.deb` and `.dylib` tweaks, using [Ellekit](https://github.com/tealbathingsuit/ellekit).

## Building

You need a Mac with Xcode 26.

```bash
git clone https://github.com/aRamadi/feather-aer.git
cd feather-aer
make iphoneos
```

The IPA is saved as `packages/Feather.ipa`.

## Credits

This is a fork of [Feather](https://github.com/claration/feather) by [Samara](https://github.com/claration) and its contributors, who made nearly all of it. If you like the app, please [sponsor them](https://github.com/sponsors/claration).

- [Ksign](https://github.com/Nyasami/Ksign) - The idea for signing with the certificate's bundle ID.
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
