# Omarchy Brave YouTube Music (`dxn.yt-music`)

A native [Omarchy](https://omarchy.org/) shell plugin built for playing **YouTube Music in Brave**. It detects YouTube Music strictly in Brave (ignoring other browsers, regular YouTube videos, and unrelated streaming tabs), shows track details and inline quick controls in the bar, fetches synced lyrics on demand, and includes a floating all-workspaces **vinyl-in-album-sleeve** mini-player popout.

## Snapshots

### Taskbar Widget

| Active (Playing / Paused in Brave) | Idle (No YouTube Music Tab) |
| :---: | :---: |
| <img src="docs/screenshots/bar-playing.png" alt="Taskbar widget while playing" width="360" /> | <img src="docs/screenshots/bar-idle.png" alt="Taskbar widget when idle" width="134" /> |

### Floating All-Workspaces Mini-Player & Synced Lyrics Popup

| Packed Vinyl Sleeve (Spins While Playing) | Expanded Floating Mini-Player |
| :---: | :---: |
| <img src="docs/screenshots/mini-vinyl.png" alt="Packed album cover with spinning vinyl disc" width="220" /> | <img src="docs/screenshots/mini-expanded.png" alt="Expanded floating mini-player with live lyric and volume" width="360" /> |

<p align="center">
  <img src="docs/screenshots/popup-lyrics.png" alt="Dropdown playback popup with synced lyrics" width="370" />
</p>

## Features

- **Brave-only YouTube Music detection:** Tracks `org.mpris.MediaPlayer2.brave*` matched against Hyprland Brave windows, rejecting Chromium/Firefox/Spotify, regular `youtube.com` videos, and plain HTML5 video players (even when an idle YouTube Music window is open on another workspace).
- **Smart bar visibility:** Shows the scrolling song title, artist, and inline `󰒮 󰏤 󰒭` quick controls while YouTube Music is open in Brave (stays visible when paused so you can resume right from the bar), and collapses back to the compact `󰗃` icon once no `music.youtube.com` tab is active.
- **Uses your normal Brave profile:** Opens `https://music.youtube.com` in Brave (or focuses your existing Brave YouTube Music workspace/window without spawning duplicate tabs), keeping your sign-in, playlists, and Brave Shields.
- **On-demand synced & plain lyrics:** Fetches lyrics lazily from the fixed HTTPS `lrclib.net` API only when the popup or mini-player is open, caches up to 20 tracks in memory, highlights the active line, auto-scrolls smoothly, and lets you click any synced line to seek. Hidden automatically when no lyrics exist.
- **Floating all-workspaces vinyl popout:** Wayland layer-shell `PanelWindow` (`WlrLayer.Top`, non-focus-stealing, click-through outside the widget) that follows every workspace:
  - **Packed mode:** Compact album cover showing the current track thumbnail with a vinyl disc that slides out and rotates while playing, tucks smoothly back inside when paused, zooms `1.5×` on hover, and shows the YouTube Music logo while the next thumbnail loads.
  - **Expanded mode:** Click the sleeve to open full playback controls, album art, live synced lyric teaser + expandable lyrics drawer, seek bar, and **Brave PipeWire stream volume/mute** control.
  - **Draggable & persistent:** Drag anywhere on screen, double-click the expanded header to snap back to your default corner, and stays visible across track changes until you close it.

## Install

```bash
omarchy plugin add https://github.com/LORDSINE/omarchy-brave-yt-music_plugin.git --enable
```

By default the widget lands in `centerEnd`. To move it to another section:

```bash
omarchy bar move dxn.yt-music --section centerEnd --after omarchy.weather
```

### Requirements

- **Omarchy** shell (Quickshell) on **Hyprland**
- **Brave** browser (`brave` or `~/.local/bin/brave`)
- `jq` and `python3` (for Brave window focus and optional LRCLIB lyrics lookup)

## Controls

### Taskbar Widget

| Action | Behavior |
| :--- | :--- |
| **Left-click** (icon / title) | Toggle dropdown controls & synced lyrics popup |
| **Right-click** (icon / title) | Toggle floating mini-player popout |
| **Double right-click** (icon / title) | Switch straight to your Brave YouTube Music workspace |
| **Middle-click** (icon / title) | Play / Pause |
| **Scroll wheel** (icon / title) | Previous / Next track |
| **Left-click `󰒮` / `󰏤` / `󰒭`** | Previous / Play-Pause / Next track |

### Dropdown Popup Keyboard Shortcuts

| Key | Action |
| :--- | :--- |
| `Space` / `Enter` | Play / Pause (or open Brave when idle) |
| `←` / `→` or `p` / `n` | Previous / Next track |
| `l` | Show / Hide lyrics |
| `m` | Toggle floating mini-player popout |
| `o` | Focus or open YouTube Music in Brave |
| `Esc` | Close popup |

### Floating Mini-Player Popout

| Action | Behavior |
| :--- | :--- |
| **Hover** (packed sleeve) | Smoothly zooms `1.5×` |
| **Left-click** (packed sleeve) | Expand full floating mini-player |
| **Drag** (sleeve or expanded header) | Move anywhere on screen |
| **Double-click** (expanded header) | Snap back to default corner |
| **Middle-click** (packed sleeve) | Play / Pause |
| **Right-click** (packed sleeve) | Close popout |
| **Click album art / `󰅀`** (expanded) | Pack back into the spinning vinyl sleeve |
| **Click `󰝚` or lyric line** (expanded) | Expand / collapse synced lyrics drawer |
| **Click any synced lyric line** | Seek directly to that timestamp |

## Settings

Configure any setting with `omarchy bar set dxn.yt-music <key> <value>`:

| Key | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `maxTitleWidth` | integer (`80`–`320`) | `180` | Max pixel width for the track label in the bar |
| `showArtist` | boolean | `true` | Show artist beside song title in the bar |
| `showIconWhenIdle` | boolean | `true` | Keep the `󰗃` icon visible when no YouTube Music tab is open |
| `appMode` | boolean | `false` | Launch Brave with `--app=https://music.youtube.com` instead of a normal tab |
| `autoPlayOnOpen` | boolean | `true` | Resume paused YouTube Music playback when opening Brave from idle |
| `scrollLongTitles` | boolean | `true` | Smoothly scroll long track titles in the bar while playing |
| `showLyrics` | boolean | `true` | Fetch synced/plain lyrics from `lrclib.net` on demand |
| `miniPosition` | string | `"bottom-right"` | Default popout corner (`bottom-right`, `bottom-left`, `top-right`, `top-left`) |
| `miniHideOnFullscreen` | boolean | `true` | Hide floating mini-player over fullscreen windows |

Examples:

```bash
omarchy bar set dxn.yt-music miniPosition top-right
omarchy bar set dxn.yt-music maxTitleWidth 220
omarchy bar set dxn.yt-music showLyrics false
```

## IPC & Keybindings

Bind any action to a Hyprland shortcut or inspect live detection state from the terminal:

```bash
omarchy-shell dxn.yt-music toggle                  # Toggle dropdown popup
omarchy-shell dxn.yt-music.controls toggleMini     # Toggle floating vinyl popout
omarchy-shell dxn.yt-music.controls openMini       # Open floating popout
omarchy-shell dxn.yt-music.controls closeMini      # Close floating popout
omarchy-shell dxn.yt-music.controls playPause      # Play / Pause
omarchy-shell dxn.yt-music.controls previous       # Previous track
omarchy-shell dxn.yt-music.controls next           # Next track
omarchy-shell dxn.yt-music.controls open           # Focus / open Brave YouTube Music
omarchy-shell dxn.yt-music.controls status         # JSON diagnostic output
```

## Validation & Tests

Run manifest validation, script checks, QML plain-text safety checks, and the 17 unit test suites:

```bash
./tests/check.sh
```

## License

[MIT](LICENSE) — Copyright (c) 2026 LORDSINE.

*Unofficial third-party plugin. Not affiliated with Google, YouTube, Brave Software, or LRCLIB.*
