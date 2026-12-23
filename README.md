<div align="center">

<img src="docs/images/icon.png" width="112" alt="Lochanger icon">

# Lochanger

**Simulate GPS on your iPhone, from your iPhone.**

[![Release](https://img.shields.io/github/v/release/bolaconnect/Lochanger?label=release&color=C9256F)](https://github.com/bolaconnect/Lochanger/releases/latest)
[![Build](https://github.com/bolaconnect/Lochanger/actions/workflows/build.yml/badge.svg)](https://github.com/bolaconnect/Lochanger/actions/workflows/build.yml)
![iOS 17.4 or later](https://img.shields.io/badge/iOS-17.4%2B-0A6CFF)
![English and Vietnamese](https://img.shields.io/badge/languages-EN%20%7C%20VI-555)

**English** | [Tiếng Việt](README.vi.md)

### [Download the latest IPA](https://github.com/bolaconnect/Lochanger/releases/latest/download/Lochanger.ipa)

</div>

<p align="center">
  <img src="docs/images/set-en.png" width="24%" alt="Map with a real location in blue, a simulated location in pink and a dotted line between them">
  <img src="docs/images/route-en.png" width="24%" alt="A route drawn on the map with travel progress and a speed slider">
  <img src="docs/images/joystick-en.png" width="24%" alt="Joystick next to the speed control">
  <img src="docs/images/favorites-en.png" width="24%" alt="Favorites grouped into Home, Work and Travel, ready to be reordered">
</p>
<p align="center"><sub>Illustrations of the app with a fictional map.</sub></p>

Lochanger changes the location that iOS reports to your apps. It uses the same developer channel as Xcode's Simulate Location, so there is no jailbreak, and no computer is needed once the app is installed.

## What it does

| | |
| --- | --- |
| **Set a location** | Tap the map, search, or paste coordinates or a Google Maps link |
| **Travel a route** | Follow real roads on foot, by bicycle, motorbike or car, from 1 to 120 km/h. Stop, turn back or start over on arrival |
| **Move freely** | Drag the joystick and change speed as you go |
| **Keep places** | Favorites in groups you can reorder, recent places, and backup to a file |
| **Automate** | Timer, daily schedules, and actions for Shortcuts and Siri |
| **Use GPX** | Open a GPX file as a route, or export the current one |
| **Know where you are** | Blue is always your real location. Pink is always the simulated one |

## Supported iOS versions

| iOS | Pairing | Developer disk image | Design | Status |
| --- | --- | --- | --- | --- |
| **27** | On the iPhone | Automatic | Liquid Glass | Used on a real device |
| **26.4 to 26.x** | File made on a computer | Automatic | Liquid Glass | Not tested yet |
| **26.0 to 26.3** | File made on a computer | Automatic, older format | Liquid Glass | Not tested yet |
| **17.4 to 18.x** | File made on a computer | Automatic, older format | Blurred cards | Not tested yet |
| **17.3 or earlier** | Not supported | | | Cannot be installed |

If you use a version marked as not tested, please [report](https://github.com/bolaconnect/Lochanger/issues) how it goes.

### Pairing before iOS 27

These versions cannot pair on the device, so a computer is needed once:

1. Turn on Developer Mode in Settings > Privacy & Security and connect the iPhone to a computer.
2. Make an **RPPairing** file with [iLoader](https://iloader.app). A Lockdown pairing file does not work.
3. Send the file to the iPhone. In Lochanger, open Settings > Connection and tap **Import a pairing file**.

Changing the iPhone passcode makes the file stop working. Make a new one when that happens.

## Install

You need **Developer Mode** turned on, and a signing tool such as ESign with a certificate that has the **Network Extension** entitlement.

1. **Sign and install.** Download `Lochanger.ipa`, keep the `TunnelProv` extension, then sign and install it.
2. **Allow access.** Turn on Wi-Fi, open Lochanger, and allow Local Network and Location.
3. **Pair once.** On iOS 27, tap **Pair on this iPhone**. Then open Settings > Privacy & Security > Developer Mode and pair with Lochanger. On older versions, [import a pairing file](#pairing-before-ios-27).
4. **Allow the VPN.** Return to the app and accept the VPN configuration.
5. **Go.** When the status shows **Ready**, pick a place and tap **Set here**.

<details>
<summary><b>Changed the bundle ID, or have no Network Extension entitlement?</b></summary>

- If you change the bundle ID, the extension must be `<app bundle ID>.tunnel`.
- Without the entitlement, turn off **Use Lochanger's built-in VPN** in Settings > Connection and use LocalDevVPN instead.

</details>

### On cellular data

iOS often refuses the connection while cellular data is on. The ready-made shortcut fixes this. It turns cellular data off and on each time you open Lochanger, and the app connects during that moment.

**[Get the shortcut](https://www.icloud.com/shortcuts/63e29fc87a8a431f88afae80ffa63b1c)** and keep its name. Check that its first line says Lochanger, Is Opened.

## How it works

```mermaid
flowchart LR
    A[Lochanger] -->|local VPN loop| B[iOS developer service]
    B -->|simulated location| C[iOS location system]
    C --> D[Maps and other apps]
```

The VPN never leaves your iPhone. It only sends packets for one private address back to the same device. The app goes online to load maps, search and find routes with Apple Maps, check GitHub for updates, and download and sign Apple's developer disk image when needed.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| iOS is blocking the connection | Add the shortcut above, or turn Airplane Mode on for a few seconds and then off |
| The VPN does not start | Check that the certificate has the Network Extension entitlement |
| It stopped working after a restart | Connect once with Internet on, so the disk image can be mounted again |
| Pairing fails after a passcode change | Pair again, or import a new pairing file |
| Something else | Open Settings > Connection > Connection log and attach it to an [issue](https://github.com/bolaconnect/Lochanger/issues) |

To stop, tap **Use real GPS**, or swipe the app away. Swiping it away also turns off its VPN.

> [!IMPORTANT]
> iOS marks simulated locations, so apps can detect them, and some services restrict accounts for it. Use Lochanger for testing, on your own device.

> [!WARNING]
> A pairing file gives deep access to your iPhone. Never share it or attach it to an issue.

## Build

GitHub Actions builds every push to `main`. A new `MARKETING_VERSION` in `project.yml`, with a matching section in [CHANGELOG.md](CHANGELOG.md), publishes a release.

| Folder | Contents |
| --- | --- |
| `App` | SwiftUI app and translations |
| `Core` | Connection core in C, on top of idevice |
| `Tunnel` | On-device VPN extension |
| `docs` | Images for this page |

## Add a language

1. Copy `App/en.lproj` to a new folder such as `App/ja.lproj`.
2. Translate the text on the right of each `=`. Keep `%@`, `%lld` and `${...}` unchanged and in the same order.
3. Add the language code to `CFBundleLocalizations` in `project.yml` and open a pull request.

## Credits

Made by [bolaconnect](https://github.com/bolaconnect). Built on [idevice](https://github.com/jkcoxson/idevice) by Jackson Coxson (MIT), see [THIRD_PARTY.txt](THIRD_PARTY.txt).
