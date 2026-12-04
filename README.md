# 🍜 BadNoodle

Find the bad noodle in your drawer. A Mac menu bar app that shows what each USB-C and MagSafe cable is really doing, plus what the HDMI port is showing.

**[Website](https://ekoekode.github.io/badnoodle/)** · **[Download the beta](https://github.com/ekoekode/badnoodle/releases/tag/v0.5.20-beta)**

> Early beta: port reading checked on one MacBook Pro; much else only with sample data. The app is not notarized, so on first launch open
> System Settings → Privacy & Security and choose Open Anyway.

## What you get

| | |
|---|---|
| Edge card | Speed and power at the screen edge next to the port. Hover for the Mac → cable → device chain. |
| Thunderbolt | Hover shows the dock and what hangs off it as a tree. |
| HDMI | The screen's mode, marked with an HDMI-shaped icon. |
| Desktop Macs | Cards stack under the menu bar and name their port. No edge markers. |
| Updates | Optional daily check. One click downloads, installs and restarts. |
| Settings | Menu bar icon (six noodle bowls), startup, edge markers, refresh interval, updates, diagnostics and credits, on one page. |
| Window | A glass sidebar: Devices, Cables, Data and Power, then SD card and Display, with Settings at the bottom. |
| Menu panel | One line per port. Right-click for the menu. |
| Charge and data | The cable box marks ⚡ charge and ⇄ data: lit when seen in use or stated by the cable's chip, dim when not confirmed. |
| Data | Where the bottleneck is, what a better cable would save, and live read and write speed for drives and network adapters. |
| Devices | What is connected, as a tree with hubs and docks. |
| SD card | Card name, slot speed and mode, used and free space. |
| Power | Live watts, voltages the charger offers, dips. |
| Display | Resolution, refresh and link bandwidth. |
| Cable details | Type, speed and power rating, certification, known brands, chip warnings, why a chip was not read, and the charger's name. |
| Cables | Pin map, plug side, liquid and port health for what is plugged in, and a record for every cable with a chip: best actual data speed and power (session, 30 days, lifetime), plus a connection log. |

## How it reads

One reader (the WhatCable engine, plus port position, drive names and the SD slot). It runs when macOS reports a change, every
second while something is on screen or a cable has just been plugged in, and every 10 seconds while a known or remembered cable is
connected (choose 5, 10, 30 or 60 seconds, or only on changes, in Settings). Otherwise it does not run.

## Build

Apple Silicon, macOS 14 or later, command line tools with the macOS 26 SDK.

```bash
./build.sh
```

```bash
open BadNoodle.app
```

Try the screens without hardware:

```bash
BadNoodle.app/Contents/MacOS/BadNoodle --demo-data --demo
```

## Limits

- Live watts per port need an M3 or newer chip. Otherwise the agreed limit is shown, marked "up to".
- Live watts into the Mac are shown only when one charger is connected.
- Two identical cable models cannot be told apart. Cables without a chip cannot be remembered; they only appear in the log, by port.
- The MagSafe pin picture is a reference drawing, not a measurement.
- Behind a hub or dock, only the cable between the Mac and the hub can be identified. Devices show their own link speed.
- HDMI cables have no chip the Mac can read; only the screen mode is shown.
- Drives that connect over Thunderbolt itself (not USB) show no drive speed. Listing and ejecting them is untested on hardware.
- In a daisy chain, USB devices are listed under the first Thunderbolt box.
- Display checks cover DisplayPort over USB-C and Thunderbolt.
- New screens are English only.
- No network use unless you turn on the update check (off by default). It asks GitHub for the release list once a day. It downloads
  and installs only after you click Install Update, and only if the file matches the release's checksum. Releases are not signed
  with a Developer ID, so that check relies on the GitHub account being secure.
- Not signed with a Developer ID or notarized yet.

## Test on a real Mac

1. Run `BadNoodle.app/Contents/MacOS/BadNoodle --dump` with things plugged in. It prints what the app reads on each port.
2. Plug in: a charger (USB-C and MagSafe), a slow and a fast cable with a drive, a dock, a display.
3. Check each speed and wattage against what you know about the hardware.
4. Plug in a cable with a chip, then unplug and replug it twice quickly: it should appear on the Cables page and be flagged.

## Credits

Built on [CablePeek](https://github.com/diegobruegger-prog/cablepeek) (MIT, © 2026 diegobruegger-prog) and the engine of
[WhatCable](https://github.com/darrylmorley/whatcable) (MIT, © 2026 Darryl Morley), vendored in `Vendor/WhatCable/` at commit
`dd253886`, unchanged. No WhatCable Pro code is included. Not affiliated with either project or with Apple.

Menu bar icons include shapes from [Tabler Icons](https://github.com/tabler/tabler-icons) (MIT), [Material Design Icons](https://github.com/Templarian/MaterialDesign) and [Material Symbols](https://github.com/google/material-design-icons) (Apache 2.0); see `ICONS-LICENSE.txt`.
