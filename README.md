# Network Utility

A Mac app that puts a window on the classic network tools: interface
information, Netstat, Ping, Lookup (dig), Traceroute, Whois, Finger, and Port
Scan (netcat). Requires macOS 14 or later.

![Design mockup](docs/mockup.png)

## Build

1. Install Xcode 16 or later. Use Xcode 26 or later to get the glass effects on
   macOS 26 and later; older versions of Xcode build the frosted look instead.
2. Open `NetworkUtility.xcodeproj` and choose Product > Run.

The app is signed to run on your own Mac. To give it to other people without
Gatekeeper blocking it, choose your team under Signing & Capabilities, archive a
Release build, and have Apple notarize it. Notarizing requires a paid Apple
Developer account.

## Tools

Every tool comes with macOS. The app runs those copies and bundles nothing.

| Tab | Tool |
| --- | --- |
| Netstat | `netstat` |
| Ping | `ping`, `ping6` |
| Lookup | `dig` |
| Traceroute | `traceroute`, `traceroute6` |
| Whois | `whois` |
| Finger | `finger` |
| Port Scan | `nc` |

Port Scan lists the open TCP ports on one host. `nc` checks ports one at a time,
so the app runs up to 32 copies at once, each on its own share of the ports. A
port that doesn't answer within one second counts as closed.

## Code layout

| Folder | Contents |
| --- | --- |
| `NetworkUtility/Core` | Commands, input checks, and running tools. No Apple-only code. |
| `NetworkUtility/System` | Reads network interfaces from macOS |
| `NetworkUtility/App`, `NetworkUtility/UI` | The app and its views |

`swift test` runs the tests for `Core` on a Mac or on Linux.

[docs/PORTING.md](docs/PORTING.md) describes how the app works for anyone
building it on another platform.

## License

This project doesn't have a license yet. It contains no third-party code.
