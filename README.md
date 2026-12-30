# Network Utility

A Mac app that puts a window on the classic network tools: interface
information, Netstat, Ping, Lookup (dig), Traceroute, Whois, Finger, and Port
Scan (nmap). Requires macOS 14 or later.

![Design mockup](docs/mockup.png)

## Build

1. Install Xcode 16 or later. Use Xcode 26 or later to get the glass effects on
   macOS 26 and later; older versions of Xcode build the frosted look instead.
2. Clone the project to a folder whose path has no spaces.
3. Open `NetworkUtility.xcodeproj` and choose Product > Run.

The first build needs an internet connection. It downloads the nmap source,
checks it against a known checksum, and compiles nmap and finger, so it takes a
few minutes. Later builds reuse the result. If that step fails, the full log is
in `ThirdParty/.build/`.

The app is signed to run on your own Mac. To give it to other people without
Gatekeeper blocking it, choose your team under Signing & Capabilities, archive a
Release build, and have Apple notarize it. Notarizing requires a paid Apple
Developer account.

## Where the tools come from

The app uses the copy in macOS when there is one, and a bundled copy otherwise.

| Tab | Tool | Source |
| --- | --- | --- |
| Netstat | `netstat` | macOS |
| Ping | `ping`, `ping6` | macOS |
| Lookup | `dig` | macOS |
| Traceroute | `traceroute`, `traceroute6` | macOS |
| Whois | `whois` | macOS |
| Finger | `finger` | Bundled, from Apple's `adv_cmds-237` source |
| Port Scan | `nmap` | Bundled, version 7.993 |

To update nmap, change `NMAP_VERSION` and `NMAP_SHA256` at the top of
`Scripts/build-tools.sh`. Published checksums are at
<https://nmap.org/dist/sigs/>.

Port Scan makes ordinary TCP connections because the app doesn't run as root.
Nmap's SYN, UDP, and OS-detection scans need root and aren't available. Nmap is
also built without its scripting engine and without OpenSSL, so it can't look
inside encrypted services when identifying them.

## Code layout

| Folder | Contents |
| --- | --- |
| `NetworkUtility/Core` | Commands, input checks, and running tools. No Apple-only code. |
| `NetworkUtility/System` | Reads network interfaces from macOS |
| `NetworkUtility/App`, `NetworkUtility/UI` | The app and its views |
| `Scripts` | Builds the bundled tools and adds them to the app |
| `ThirdParty/finger` | Apple's finger source |

`swift test` runs the tests for `Core` on a Mac or on Linux.

[docs/PORTING.md](docs/PORTING.md) describes how the app works for anyone
building it on another platform.

## License

This project doesn't have a license yet. The choice is limited by nmap: its
[license](https://nmap.org/npsl/) treats an app that is designed to run nmap and
ships with it as a derivative work, which must be distributed under nmap's own
license. The licenses for nmap and finger are included in the app under Help >
Acknowledgments.
