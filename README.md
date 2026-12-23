# Lochanger

**English** | [Tiếng Việt](README.vi.md)

Lochanger simulates GPS location directly on your iPhone. It uses the same developer channel as Xcode's Simulate Location, with no jailbreak and no computer after installation.

**[Download the latest IPA](https://github.com/bolaconnect/Emulater-GPS/releases/latest/download/Lochanger.ipa)** or see [all releases](https://github.com/bolaconnect/Emulater-GPS/releases).

## Features

- Set a location from the map, search, coordinates or a Google Maps link
- Travel along real routes at a chosen speed, or move freely with a joystick
- Favorites with groups, recent places, GPX import and export
- Timer, daily schedules and Shortcuts actions
- Clear display of your real and simulated locations
- English and Vietnamese

## Requirements

- iOS 27 for pairing on the device. On iOS 26.4 or later you can import an existing RPPairing file instead
- Developer Mode turned on
- A signing tool such as ESign, and a certificate with the Network Extension entitlement. Without that entitlement, turn off "Use Lochanger's built-in VPN" and use LocalDevVPN

## Install

1. Download `Lochanger.ipa` and sign it. Keep the `TunnelProv` extension.
2. If you change the bundle ID, the extension must be `<app bundle ID>.tunnel`.
3. Install the app, turn on Wi-Fi and allow Local Network and Location access.
4. Tap **Pair on this iPhone**, then open Settings > Privacy & Security > Developer Mode and pair with Lochanger.
5. Return to the app and allow the VPN configuration. When the status says **Ready**, pick a place and tap **Set here**.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| iOS is blocking the connection | Turn Airplane Mode on for a few seconds, then off. This is common on cellular data |
| The VPN does not start | Check that the certificate has the Network Extension entitlement |
| The disk image does not mount | Connect to the Internet and try again. It must be mounted again after a restart |
| Something else | Tap the status, open **Connection log** and attach it to an issue |

iOS marks simulated locations, so apps can detect them. Some services restrict accounts for this. Use Lochanger for testing and on your own device.

A pairing file gives deep access to your iPhone. Never share it or attach it to an issue.

## Build

GitHub Actions builds every push to `main`. Raising `MARKETING_VERSION` in `project.yml` and adding a section to `CHANGELOG.md` publishes a new release.

| Folder | Contents |
| --- | --- |
| `App` | SwiftUI app and translations |
| `Core` | Connection core in C, on top of idevice |
| `Tunnel` | On-device VPN extension |

## Add a language

1. Copy `App/en.lproj` to a new folder such as `App/ja.lproj`.
2. Translate the text on the right of each `=`. Keep `%@`, `%lld` and `${...}` unchanged and in the same order.
3. Add the language code to `CFBundleLocalizations` in `project.yml` and open a pull request.

## Credits

Lochanger uses [idevice](https://github.com/jkcoxson/idevice) by Jackson Coxson (MIT). See [THIRD_PARTY.txt](THIRD_PARTY.txt).

Made by [bolaconnect](https://github.com/bolaconnect).
