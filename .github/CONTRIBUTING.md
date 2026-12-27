# Contributing

Risha is a personal project, developed with AI assistance. Reports and fixes are welcome, but there's no promise that they'll be answered or used.

- Follow the [Code of Conduct](./CODE_OF_CONDUCT.md).
- For anything large, [open an issue](https://github.com/aRamadi/risha/issues) first.
- Nothing that uses exploits, or that gets signing certificates owned by companies.
- Say what you tested, and on which iOS version.

## Building

You need a Mac with Xcode 26.

```sh
git clone https://github.com/aRamadi/risha.git
cd risha
make iphoneos
```

To edit it, open `Feather.xcodeproj`. The project and its scheme kept the original app's name.

## Licenses

- Risha, like Feather: GPL-3.0
- AltSourceKit, NimbleKit, IDeviceKitten and Zsign: MIT

Zsign and IDeviceKitten are kept in this repository, with changes that the original projects don't have.
