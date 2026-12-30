# Building Network Utility on another platform

This describes what the app does and why, separately from Swift and macOS, so
that it can be rebuilt elsewhere. The Mac code is the reference: when this
document and `NetworkUtility/Core` disagree, the code is right.

## Parts to build

1. **Commands.** Turn each tab's fields into an executable and a list of arguments.
2. **Tool lookup.** Find the executable on the system.
3. **Runner.** Start the tool, stream its output, and stop it on request.
4. **Interface scanner.** Read the data for the Info tab.
5. **UI.** Eight tabs over the parts above.

Parts 1 to 3 are in `NetworkUtility/Core`. They already compile and pass their
tests on Linux, so a Swift port can reuse them. Part 4 is always specific to the
platform.

## Commands

| Tab | Arguments on macOS |
| --- | --- |
| Netstat | Routing table `-r -n`, statistics `-s`, multicast `-g -n`, sockets `-a -n` |
| Ping | `[-c COUNT] HOST` |
| Lookup | `[@SERVER] -t TYPE -q NAME`, or `[@SERVER] -x ADDRESS` for an IP address |
| Traceroute | `[-n] HOST` |
| Whois | `[-h SERVER] QUERY` |
| Finger | `[USER]@HOST` |
| Port Scan | `-z -G 1 HOST PORT` or `-z -G 1 HOST FIRST-LAST`, with `nc` |

An address with a colon is IPv6. On macOS, Ping and Traceroute then use `ping6`
and `traceroute6`.

### Differences on other platforms

| Tool | Linux | Windows |
| --- | --- | --- |
| Netstat | Part of `net-tools`, often not installed. `ip route` and `ss` are the modern equivalents. | `netstat` is included. Use `-r`, `-s`, and `-a -n`; multicast is `netsh interface ip show joins`. |
| Ping | Same options. `ping` handles IPv6 itself. | `-n COUNT`, and `-t` to continue until stopped. |
| Lookup | `dig` is in `dnsutils` or `bind-utils`. | Not included. Bundle `dig` or use `Resolve-DnsName`. |
| Traceroute | Often not installed. `tracepath` needs no special rights. | `tracert`, with `-d` instead of `-n`. |
| Whois | Usually a separate package. | Not included. |
| Finger | Usually a separate package. | `finger` is included. |
| Port Scan | Options depend on the version of `nc`. OpenBSD's needs `-z -v -w 1`, and `-v` also reports closed ports. | Not included. Make the TCP connections yourself. |

Whois and finger are simple enough to write yourself. Connect to TCP port 43 or
79, send one line ending in CR LF, and show what comes back until the server
closes the connection.

### Port Scan

- `nc` tries ports in order and waits up to a second (`-G 1`) for each. A firewall
  that ignores connections makes 1024 ports take 17 minutes, so split the ports
  into parts and run up to 32 copies of `nc` at once.
- Use parts of 8 ports, or more for big scans, to stay near 256 processes in all.
- With `-z`, Apple's `nc` prints a line ending in `succeeded!` for each open port,
  on standard error, and nothing for closed ports. It exits with 1 if none of its
  ports are open, which isn't a failure.
- Any other line is a problem, such as an unknown host. Every part would repeat
  it, so show it once and stop the scan.
- Pass on whole lines, so that output from two processes can't mix.

Connecting to the ports from your own code is just as good, and avoids the
processes.

### Checking input

- Pass arguments as a list. Never build a shell command from user input.
- Trim the value, then reject it if it's empty, starts with `-`, or contains
  spaces or control characters. Without the hyphen rule, someone could paste a
  "host name" that is really an option. Whois queries may contain spaces.
- Ports are a comma-separated list of numbers or ranges from 1 to 65535, with
  each range in ascending order. Sort them and merge any that overlap.
- Port Scan takes one host, so reject a network such as `192.0.2.0/24`.

`Tests/CoreTests/CommandTests.swift` lists the exact cases.

## Running a tool

- **Use a pseudo-terminal for output, not a pipe.** Many programs hold back their
  output when they write to a pipe, so Ping would seem frozen and then print
  everything at once. On Windows, use ConPTY.
- Send standard output and standard error to the same place, and connect standard
  input to the null device.
- Keep your own copy of the terminal's tool-side descriptor open until the tool
  exits. Closing it early can lose the last lines.
- The end of output is a zero-length read on macOS and an `EIO` error on Linux.
- Decode UTF-8 across reads, because a character can be split between two of them.
  Drop carriage returns.
- Stop with the equivalent of Control-C (`SIGINT`) so Ping prints its summary. If
  the tool is still running two seconds later, kill it.
- Stop every tool when the app quits.
- Limit how much output you keep. The Mac app drops the oldest half after 4 MB.

## Info tab

The tab refreshes every two seconds while it's visible.

| Field | macOS source | Linux | Windows |
| --- | --- | --- | --- |
| Interfaces, addresses, hardware address | `getifaddrs` | `getifaddrs` or netlink | `GetAdaptersAddresses` |
| Friendly name | `SCNetworkInterfaceCopyAll` | None; use the interface name | `FriendlyName` |
| Link status | `State:/Network/Interface/NAME/Link` in the dynamic store, or the up and running flags | `/sys/class/net/NAME/carrier` | `OperStatus` |
| Link speed | `ifi_baudrate`, or CoreWLAN for Wi-Fi | `/sys/class/net/NAME/speed`, or nl80211 for Wi-Fi | `TransmitLinkSpeed` |
| Packets, errors, collisions | `sysctl` with `NET_RT_IFLIST2` | `/sys/class/net/NAME/statistics` | `GetIfEntry2`, which has no collision count |
| Vendor and model | I/O Registry, on the interface or the device above it | `/sys/class/net/NAME/device` with the PCI and USB ID lists | `Description` |

- Use 64-bit counters. The 32-bit ones wrap around on busy interfaces.
- Show `—` for anything the system doesn't report. Virtual interfaces have no
  speed, vendor, or model.
- Show `0 Mbit/s` when the link is down, and switch to Gbit/s from 1000 Mbit/s.
- List interfaces that have a friendly name first, then the rest. Sort by number,
  so that `en2` comes before `en10`. Start with the first one that is active and
  has an address.

## UI

The design is in [mockup.png](mockup.png).

- One window, 896 by 540 points, that can be resized.
- The title is centered, with a round refresh button on the right. The button
  reloads the Info tab or runs the current tool again.
- Tabs are a centered capsule, in this order: Info, Netstat, Ping, Lookup,
  Traceroute, Whois, Finger, Port Scan. The selected tab has a blue fill
  (`#0058BF`, or `#1F7AE8` in dark mode) and white text.
- Info has a drop-down list, a link status badge, and two cards side by side.
- Every other tab has a card with its options and a Run or Stop button, above a
  card with the output. Output is read-only, selectable, monospaced, and
  scrollable. It follows new text unless the user has scrolled up.
- Each tab keeps its fields and output while the user is on another tab, and
  tools keep running.
- Pressing Return in a field runs the tool.

## Licensing

Check a tool's license before you bundle it. In particular, avoid bundling nmap:
its [license](https://nmap.org/npsl/) then applies to the whole app.
