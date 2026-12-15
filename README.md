<p align="center">
  <img src="docs/icon.png" width="128" alt="Island icon">
</p>

<h1 align="center">Island</h1>

<p align="center">
  A Dynamic Island for the MacBook notch, written in Swift and SwiftUI.<br>
  Music, a live audio visualiser, timers, calendar and system pop-ups, living in the notch.
</p>

<p align="center">
  <img src="docs/demo.gif" width="720" alt="Island demo">
</p>

## Features

- **Hover to open.** The notch springs open with a bouncy, iPhone-style animation and a light trackpad tap. Curved "ears" blend it into the top of the screen.
- **Now Playing.** Works with Spotify and Apple Music: album art, title, artist, a live progress bar and previous / play-pause / next.
- **Live audio visualiser.** Four bars beside the notch react to the actual audio (bass → treble), tinted with the album art's main colour.
- **Timer.** 1 / 5 / 15 / 25 minute presets, pause, +1 min, and a chime when it's done. The countdown sits beside the notch while it runs.
- **Volume and brightness pop-ups** beside the notch when you press the keys.
- **Charging glow** when you plug in.
- **Next calendar event**, e.g. "● Standup · in 25 min".
- **Clock, date and battery** at a glance.
- **Settings** (right-click → Settings…): turn each feature on or off, choose hover or click to open, hover delay, bounciness, haptics and equaliser colour.
- **Accessible:** VoiceOver labels on everything, click-to-open and a global **⌃⌥I** shortcut (no aiming for the notch), larger text, higher contrast and reduce motion. It also follows the Mac's own Reduce Motion and Increase Contrast settings.
- Works on Macs without a notch too (it shows as a floating island).

## Install

Requirements: macOS 14.2 or later, and Xcode or the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/FragmentLabz/Island.git
cd Island
./make-app.sh --install
```

This builds `Island.app`, copies it to `~/Applications` and opens it. Right-click the island for **Settings…**, **Open at Login** and **Quit**.

Pick a different icon with `ICON=Graphite ./make-app.sh --install` (`Notch`, `Graphite` or `Ink`).

### Permissions

Island asks for each of these the first time it needs it. Everything stays on your Mac.

| Permission | Why |
|---|---|
| Automation (Spotify / Music) | Read what's playing and send play / pause / skip |
| System Audio Recording | Make the visualiser bars react to the music. Nothing is recorded or saved |
| Calendars | Show your next event |

## How it works

| File | Job |
|---|---|
| `IslandApp.swift` | Starts the app, measures the notch, and creates a transparent, always-on-top, non-activating panel over it |
| `IslandView.swift` | Draws every state of the island, including the custom `IslandShape` with animated ears |
| `IslandModel.swift` | App state (`@Observable`), what shows beside the notch, opening/closing, Open at Login |
| `AppSettings.swift` | Every setting, saved in `UserDefaults`, plus the Mac's Reduce Motion / Increase Contrast |
| `SettingsView.swift` | The Settings window |
| `HotKey.swift` | The global ⌃⌥I shortcut (Carbon hot key, so no Accessibility permission needed) |
| `MusicController.swift` | Talks to Spotify / Music with AppleScript, driven by their playback notifications |
| `AudioVisualiser.swift` | Core Audio process tap → private aggregate device → Goertzel filters → 4 bar levels |
| `AccentColour.swift` | Picks a vivid main colour out of the album art |
| `SystemHUDMonitor.swift` | Core Audio volume listeners, plus display brightness |
| `BatteryMonitor.swift` | IOKit power-source notifications |
| `CalendarMonitor.swift` | Next event from EventKit |
| `CountdownTimer.swift` | Timer that stores its end time, so it never drifts |
| `make-app.sh` | Packs the build into a signed `Island.app` |

### Performance

Island is event-driven, so it does almost nothing until something happens:

- Music updates come from Spotify / Music's own playback notifications, not polling.
- Volume changes arrive through Core Audio property listeners, and battery changes through IOKit power-source notifications.
- The timer sets a single alarm for its end time.
- The audio tap only runs while music is playing, reads audio in ~43 ms chunks, and redraws the bars ~23 times a second without extra animation frames.
- AppleScript calls time out after 2 seconds, so a hung music app can't freeze the island.

## Roadmap

- [ ] Scroll on the island to change volume
- [ ] Drag the progress bar to seek
- [ ] AirPods connection pop-up
- [ ] Mic / camera in-use indicator
- [ ] File shelf

## Licence

MIT. See [LICENSE](LICENSE).
