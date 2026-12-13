# Dynamic Notch

[![Build](https://github.com/Dio465/dynamic-notch-macos/actions/workflows/build.yml/badge.svg)](https://github.com/Dio465/dynamic-notch-macos/actions/workflows/build.yml)
[![Release](https://img.shields.io/github/v/release/Dio465/dynamic-notch-macos?display_name=tag)](https://github.com/Dio465/dynamic-notch-macos/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black.svg)](https://github.com/Dio465/dynamic-notch-macos)

**The MacBook notch, as a media island.**

Dynamic Notch is a menu-bar-less macOS app that sits on the hardware notch. Hover it and it opens into now playing: artwork, title, transport, a seek bar, and Apple Music-style word-synced lyrics. It is the native sibling of [Dynamic Notch for Linux](https://github.com/Dio465/dynamic-notch).

![Demo](assets/demo.gif)

> The GIF above is a schematic placeholder. A screen recording will replace `assets/demo.gif`.

## Features

- **Hover to open.** The panel springs open on the notch and closes as soon as the pointer leaves. It stays open while you drag the seek bar.
- **Click-through.** Only the notch captures the pointer. Clicks everywhere else go to the windows underneath.
- **Now Playing.** Rounded artwork, white title, grey artist, previous / play-pause / next, and a thin seek bar with elapsed and remaining time. A small equalizer moves while audio is playing.
- **System-wide media.** Spotify, Music, and browsers through the system Now Playing session. On macOS 15.4 and later, private MediaRemote access is blocked for third-party apps, so the app loads a small bridge inside `/usr/bin/perl`. If that bridge cannot start, Spotify and Music are controlled with ScriptingBridge and AppleScript instead. Seeking and the transport buttons always use the same source as the readout.
- **Word-synced lyrics.** The speech-bubble button opens an Apple Music-style view. The current line is large and white, and each word fills in from the timings. Past and upcoming lines are dimmed. The list eases to the current line, and clicking a nearby line seeks there. If a source only has line timings, word timings are estimated from syllables.
- **Two shapes.** Hardware notch, flush with the top of the built-in display, or a floating pill at the top center. Macs and displays without a notch use the pill automatically.
- **Settings.** Launch at login, notch or pill, lyrics offset, and quit. Open them from the gear, from a right-click, or by opening the app again.

## Why this exists

Menu-bar media controllers take a slot in the menu bar and stay a fixed size. The notch is already a black cutout at the top of the screen. Dynamic Notch uses that cutout: collapsed, it is the notch; expanded, it is the player.

| | Dynamic Notch | A menu-bar player | Linux Dynamic Notch |
|---|---|---|---|
| Where it lives | On the hardware notch, above the menu bar, on every Space | In the menu bar | On the Wayland top layer |
| Input | Only the island; the rest clicks through | The status item | Only the island |
| Lyrics | Word-synced, with a line-timing fallback | Rarely | The same lyrics behavior |
| Players | The system Now Playing session, plus Spotify and Music | Usually one app | Any MPRIS player |

The lyrics timing, the hover behavior, and the layout follow the Linux project so the two apps feel like one product.

## Requirements

- macOS 13 or newer
- A built-in display for the hardware-notch shape. Anything else gets the floating pill
- Something playing: Spotify, Music, or a browser tab
- A network connection the first time a song's lyrics are fetched

## Install

Download `DynamicNotch-macos.zip` or the disk image from [Releases](https://github.com/Dio465/dynamic-notch-macos/releases). Unzip it, and move `DynamicNotch.app` to `/Applications`.

The build is **ad-hoc signed** so Apple Silicon can launch it. It is not signed with a Developer ID and it is not notarized, so Gatekeeper quarantines the download.

1. Right-click `DynamicNotch.app` and choose **Open**, then confirm.
2. Or clear the quarantine flag and open it normally:

```sh
xattr -dr com.apple.quarantine /Applications/DynamicNotch.app
open /Applications/DynamicNotch.app
```

There is no Dock icon and no menu bar item. The island is the whole interface. Open the app again, click the gear, or right-click the island to reach Settings. Quit is in that window and in the right-click menu.

### Permissions

Dynamic Notch does not ask for the microphone, Accessibility, or Full Disk Access.

If the system Now Playing bridge is unavailable, controlling **Spotify** or **Music** triggers an Automation prompt (`NSAppleEventsUsageDescription`). Allow it in System Settings → Privacy & Security → Automation. Browsers do not use AppleScript; they only appear through the system bridge.

Launch at login uses `SMAppService`. macOS may ask you to approve the login item under System Settings → General → Login Items. Keep the app in `/Applications` so that item still resolves after a reboot.

## Build from source

You need Xcode (or the Command Line Tools) on macOS 13 or newer.

```sh
git clone https://github.com/Dio465/dynamic-notch-macos.git
cd dynamic-notch-macos
./scripts/build-app.sh
open dist/DynamicNotch.app
```

`scripts/build-app.sh` compiles a universal binary when the SDK can (`arm64` and `x86_64`) and assembles `dist/DynamicNotch.app` with the Info.plist, the perl bridge, `MediaBridge.dylib`, and the icon. It ad-hoc signs the app. `make app` is the same script. `swift test` runs the lyrics parser tests.

The sources, `Support/Info.plist`, `Support/DynamicNotch.entitlements`, `assets/`, `native/`, `scripts/`, and `.github/workflows/build.yml` are all in the repository. Nothing needed to build is downloaded at compile time except the system SDK.

## Usage

- Move the pointer onto the notch. The island opens. Move it away and the island closes.
- Click previous, play/pause, or next. Drag or click the bar to seek. The times are elapsed and minus remaining.
- Click the speech bubble for lyrics. Click a line near the current one to jump there. Click the bubble again to return to the player.
- If the words are early or late, open Settings and nudge **Lyrics offset**. Positive if they light up late, negative if they arrive early.
- Right-click the island for Settings and Quit.

## Settings

| Setting | What it does |
|---|---|
| Style | **Hardware notch** follows `NSScreen.safeAreaInsets` and the auxiliary areas beside the camera. **Floating pill** is a 178×32 capsule, 6 points below the top center. If the display has no notch, the pill is used either way. |
| Lyrics offset | Seconds added to the playback clock before lyrics are matched. Stored between launches. |
| Launch at login | Registers this app with `SMAppService`. |

The notch geometry is read from the system. You do not have to measure the camera housing.

## Troubleshooting

**Gatekeeper says the app is damaged or from an unidentified developer.**
The download is quarantined. Right-click → Open, or run `xattr -dr com.apple.quarantine` on the app. See [Install](#install).

**Nothing appears.**
The app has no Dock icon. Look at the top center of the built-in display. On a display without a notch, look for a small black pill just under the top edge. If you use a closed-lid Mac on an external display, the pill is on that display. Opening the app again shows Settings, which confirms it is running.

**The island is a pill even though this is a MacBook.**
macOS did not report a notch (`auxiliaryTopLeftArea` / `auxiliaryTopRightArea` / `safeAreaInsets`). External displays never get the hardware shape. Settings explains when the pill is the fallback.

**Playback from a browser never shows up.**
Browsers depend on the system bridge (`/usr/bin/perl` loading `MediaBridge.dylib`). Spotify and Music can still work through Automation. Settings shows which source is active. Details are appended to `~/Library/Logs/DynamicNotch.log`.

**Spotify or Music asks to control the app.**
That is the Automation fallback. Allow it, or fix the bridge (the log will say if `MediaRemote` failed to load). The app will not launch Spotify or Music on its own; it only talks to them when they are already running.

**Lyrics say "Lyrics unavailable".**
The title, artist, and duration have to match a recording within about 2 seconds. Instrumentals, very new uploads, and live or remix titles often miss. A result is cached per track for the session, and synced or plain lyrics are also cached on disk under `~/Library/Application Support/DynamicNotch/`. Toggle the bubble off and on to ask again.

**Lyrics are out of time.**
Change the offset in Settings. The same offset is applied when you click a line to seek.

**The island will not close.**
It stays open while the seek bar is dragging. Release the drag. It also stays open while the pointer is still over the island, including while the spring animation is running.

**Login item does nothing.**
Move the app to `/Applications` and toggle the setting again. If macOS says approval is required, enable Dynamic Notch under System Settings → General → Login Items.

## Roadmap

- A real screen recording in `assets/demo.gif`
- Per-app lyrics offset
- Album line and volume
- Notarized builds
- Calendar and notification snippets in the same island, the way the Linux notch sketches them

## Contributing

Issues and pull requests are welcome. Keep the interface, comments, and docs in English. `swift test` should pass, and `.github/workflows/build.yml` is the build that has to stay green.

```sh
swift test
./scripts/build-app.sh
```

The lyrics parser lives in `Sources/DynamicNotchCore` and is covered by `Tests/DynamicNotchCoreTests`. UI and the media bridge are in `Sources/DynamicNotch` and `native/`.

## Credits

- [Dynamic Notch for Linux](https://github.com/Dio465/dynamic-notch) is the Quickshell original. This app ports its layout, hover behavior, and lyrics timing.
- [LyricsPlus](https://github.com/ibratabian17/YouLyPlus) (the `lyricsplus.binimum.org` and `lyricsplus.atomix.one` mirrors) is a third-party community service. Word timings are requested from `/v2/lyrics/get`.
- [LRCLIB](https://lrclib.net) is the open fallback (`/api/get`, then `/api/search`). It is also a third-party community service. Availability and accuracy are not guaranteed.
- The Now Playing bridge follows the same idea as the open-source [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter): a helper loaded by `/usr/bin/perl`, which is how projects such as [boring.notch](https://github.com/TheBoredTeam/boring.notch) keep working after macOS 15.4. The bridge in this repository is written for Dynamic Notch. It is not a copy of those projects.

Only the track title, artist, album, and duration are sent, and only to those lyrics services.

## License

[MIT](LICENSE) © 2026 Dio465
