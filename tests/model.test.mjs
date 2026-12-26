import assert from "node:assert/strict"
import { createRequire } from "node:module"

const require = createRequire(import.meta.url)
const Model = require("../Model.js")

function makePlayer(overrides = {}) {
  return {
    dbusName: "org.mpris.MediaPlayer2.brave.instance5759",
    identity: "Brave",
    desktopEntry: "",
    isPlaying: true,
    canGoNext: true,
    canGoPrevious: true,
    trackTitle: "The Script - Hall Of Fame",
    trackArtist: "HardstyleUp2Datez",
    trackAlbum: "",
    metadata: {},
    ...overrides
  }
}

function makeWindow(overrides = {}) {
  return {
    address: "0x557e39c8b9c0",
    class: "brave-browser",
    initialClass: "brave-browser",
    title: "YouTube Music - Brave",
    pid: 5759,
    ...overrides
  }
}

// 1. Brave-only filtering: non-Brave players are always ignored.
{
  const chromium = makePlayer({
    dbusName: "org.mpris.MediaPlayer2.chromium.instance896888",
    identity: "Chromium",
    desktopEntry: "chromium"
  })
  const firefox = makePlayer({
    dbusName: "org.mpris.MediaPlayer2.firefox.instance1234",
    identity: "Mozilla Firefox"
  })
  const spotify = makePlayer({
    dbusName: "org.mpris.MediaPlayer2.spotify",
    identity: "Spotify"
  })
  const proxy = makePlayer({
    dbusName: "org.mpris.MediaPlayer2.playerctld",
    identity: "Brave",
    desktopEntry: "playerctld"
  })
  const res = Model.selectBraveYtMusicPlayer(
    [chromium, firefox, spotify, proxy],
    [makeWindow()],
    null,
    1000
  )
  assert.equal(res.matched, false)
  assert.equal(res.player, null)
  assert.equal(res.showBarDetails, false)
}

// 2. Brave playing YouTube Music with plain "YouTube Music - Brave" window title
//    (the exact real-world case where YTM omits the song title from document.title).
{
  const brave = makePlayer({ isPlaying: true })
  const wins = [
    makeWindow({ address: "0x1", title: "New Tab - Brave" }),
    makeWindow({ address: "0x2", title: "YouTube Music - Brave" })
  ]
  const res = Model.selectBraveYtMusicPlayer([brave], wins, null, 1000)
  assert.equal(res.matched, true)
  assert.equal(res.playing, true)
  assert.equal(res.showBarDetails, true)
  assert.equal(res.reason, "ytm-window-present")
  assert.equal(res.nextSessionState.active, true)
  assert.equal(res.nextSessionState.latchedPid, 5759)
}

// 3. Brave paused on YouTube Music while the YouTube Music tab is still open:
//    keep the title & controls visible in the taskbar; collapse only once the tab closes.
{
  const brave = makePlayer({ isPlaying: false })
  const wins = [makeWindow({ title: "YouTube Music - Brave" })]
  const pausedOpen = Model.selectBraveYtMusicPlayer([brave], wins, null, 1000)
  assert.equal(pausedOpen.matched, true)
  assert.equal(pausedOpen.playing, false)
  assert.equal(pausedOpen.showBarDetails, true)

  // Once the YouTube Music tab/window is closed (or navigated elsewhere), collapse immediately.
  const pausedClosed = Model.selectBraveYtMusicPlayer(
    [brave],
    [makeWindow({ title: "New Tab - Brave" })],
    pausedOpen.nextSessionState,
    1200
  )
  assert.equal(pausedClosed.matched, false)
  assert.equal(pausedClosed.showBarDetails, false)
}

// 4. Brave playing regular YouTube video even when another Brave window has "YouTube Music - Brave".
{
  const brave = makePlayer({
    isPlaying: true,
    trackTitle: "Building an OS in Rust",
    trackArtist: "Systems Channel"
  })
  const wins = [
    makeWindow({ address: "0x1", title: "YouTube Music - Brave" }),
    makeWindow({ address: "0x2", title: "(2) Building an OS in Rust - YouTube - Brave" })
  ]
  const res = Model.selectBraveYtMusicPlayer([brave], wins, null, 2000)
  assert.equal(res.matched, false)
  assert.equal(res.showBarDetails, false)
  assert.equal(res.reason, "none")
  assert.equal(res.evaluations[0].reason, "other-brave-window-matches-track")
}

// 5. Brave playing YouTube Music with song name in title ("<Song> - YouTube Music - Brave").
{
  const brave = makePlayer({
    isPlaying: true,
    trackTitle: "Midnight City"
  })
  const wins = [
    makeWindow({ address: "0x1", title: "Midnight City - YouTube Music - Brave" })
  ]
  const res = Model.selectBraveYtMusicPlayer([brave], wins, null, 2000)
  assert.equal(res.matched, true)
  assert.equal(res.showBarDetails, true)
  assert.equal(res.reason, "ytm-window-matches-track")
}

// 6. Dedicated Brave --app=https://music.youtube.com window.
{
  const brave = makePlayer({ isPlaying: true })
  const wins = [
    makeWindow({
      class: "brave-music.youtube.com__-Default",
      initialClass: "brave-music.youtube.com__-Default",
      title: "YouTube Music"
    })
  ]
  const res = Model.selectBraveYtMusicPlayer([brave], wins, null, 2000)
  assert.equal(res.matched, true)
  assert.equal(res.showBarDetails, true)
}

// 7. Background tab latch: user starts playing in YouTube Music, switches to GitHub tab
//    in the same Brave window while music keeps playing, then later switches to regular YouTube.
{
  const brave = makePlayer({ isPlaying: true, trackTitle: "Track One" })
  const step1 = Model.selectBraveYtMusicPlayer(
    [brave],
    [makeWindow({ title: "YouTube Music - Brave" })],
    null,
    1000
  )
  assert.equal(step1.showBarDetails, true)

  // User switches active tab to GitHub in same Brave window while Track One keeps playing.
  const step2 = Model.selectBraveYtMusicPlayer(
    [brave],
    [makeWindow({ title: "Pull Requests - GitHub - Brave" })],
    step1.nextSessionState,
    5000
  )
  assert.equal(step2.matched, true)
  assert.equal(step2.showBarDetails, true)
  assert.equal(step2.reason, "background-tab-latch")

  // Track auto-advances in background YouTube Music tab while still on GitHub tab.
  const braveNext = makePlayer({ isPlaying: true, trackTitle: "Track Two" })
  const step3 = Model.selectBraveYtMusicPlayer(
    [braveNext],
    [makeWindow({ title: "Pull Requests - GitHub - Brave" })],
    step2.nextSessionState,
    9000
  )
  assert.equal(step3.matched, true)
  assert.equal(step3.showBarDetails, true)

  // User opens regular YouTube and starts playing a video -> latch breaks immediately!
  const braveYoutube = makePlayer({ isPlaying: true, trackTitle: "Funny Cats Compilation" })
  const step4 = Model.selectBraveYtMusicPlayer(
    [braveYoutube],
    [makeWindow({ title: "Funny Cats Compilation - YouTube - Brave" })],
    step3.nextSessionState,
    12000
  )
  assert.equal(step4.matched, false)
  assert.equal(step4.showBarDetails, false)
  assert.equal(step4.nextSessionState.active, false)

  // User pauses in background for longer than grace window -> latch drops.
  const step5 = Model.selectBraveYtMusicPlayer(
    [makePlayer({ isPlaying: false, trackTitle: "Track Two" })],
    [makeWindow({ title: "Pull Requests - GitHub - Brave" })],
    step3.nextSessionState,
    9000 + Model.BACKGROUND_GRACE_MS + 100
  )
  assert.equal(step5.matched, false)
  assert.equal(step5.showBarDetails, false)
}

// 8. Explicit xesam:url takes precedence if a browser/extension ever supplies it.
{
  const ytmUrl = makePlayer({
    isPlaying: true,
    metadata: { "xesam:url": "https://music.youtube.com/watch?v=abc123" }
  })
  const resYes = Model.selectBraveYtMusicPlayer([ytmUrl], [], null, 1000)
  assert.equal(resYes.matched, true)
  assert.equal(resYes.reason, "mpris-url")
  assert.equal(resYes.showBarDetails, true)

  const regularYtUrl = makePlayer({
    isPlaying: true,
    metadata: { "xesam:url": "https://www.youtube.com/watch?v=abc123" }
  })
  const resNo = Model.selectBraveYtMusicPlayer(
    [regularYtUrl],
    [makeWindow({ title: "YouTube Music - Brave" })],
    null,
    1000
  )
  assert.equal(resNo.matched, false)
  assert.equal(resNo.showBarDetails, false)
}

// 9. Non-YouTube site in Brave with no YTM window open.
{
  const brave = makePlayer({ isPlaying: true, trackTitle: "Live Stream" })
  const res = Model.selectBraveYtMusicPlayer(
    [brave],
    [makeWindow({ title: "Twitch - Brave" })],
    null,
    1000
  )
  assert.equal(res.matched, false)
  assert.equal(res.showBarDetails, false)
}

// 10. UI Safety: markup-shaped untrusted input is neutralized for tooltip/notification sinks.
{
  const payload = '<img src="https://example.invalid/tracker"> <b>Track</b>\r\n\u0007'
  const cleaned = Model.safeText(payload, false)
  assert.equal(cleaned.includes("<"), false)
  assert.equal(cleaned.includes(">"), false)
  assert.equal(cleaned.includes("\n"), false)
  assert.equal(cleaned.includes("\u0007"), false)
  assert.ok(cleaned.includes("Track"))

  // Length capping prevents unbounded strings from distorting tooltips or UI.
  const huge = "A".repeat(1000)
  assert.equal(Model.safeText(huge, false).length, 240)
}

// 11. Time formatting.
{
  assert.equal(Model.formatTime(0), "0:00")
  assert.equal(Model.formatTime(-5), "0:00")
  assert.equal(Model.formatTime(65), "1:05")
  assert.equal(Model.formatTime(3661), "1:01:01")
}

// 12. QML list-like sequences (Array.isArray === false, numeric .length) work identically to Arrays.
{
  const qmlPlayers = { 0: makePlayer({ isPlaying: true }), length: 1 }
  const qmlWindows = { 0: makeWindow({ title: "YouTube Music - Brave" }), length: 1 }
  assert.equal(Array.isArray(qmlPlayers), false)
  const res = Model.selectBraveYtMusicPlayer(qmlPlayers, qmlWindows, null, 1000)
  assert.equal(res.matched, true)
  assert.equal(res.showBarDetails, true)
}

// 13. Plain HTML5 video site in Brave (e.g. kisskh with canGoNext=false & canGoPrevious=false)
//     is rejected even if an idle "YouTube Music - Brave" window sits open on another workspace.
{
  const kisskh = makePlayer({
    isPlaying: true,
    canGoNext: false,
    canGoPrevious: false,
    trackTitle: "Hi Venus Episode 3 | kisskh",
    trackArtist: "Episode 3"
  })
  const wins = [
    makeWindow({ address: "0x1", title: "YouTube Music - Brave" }),
    makeWindow({ address: "0x2", title: "Richup.io - Brave" })
  ]
  const res = Model.selectBraveYtMusicPlayer([kisskh], wins, null, 1000)
  assert.equal(res.matched, false)
  assert.equal(res.showBarDetails, false)
  assert.equal(res.evaluations[0].reason, "no-track-controls")
}

// 14. Synced LRC parsing: timestamps, multi-tag lines, sorting, active line, and markup neutralization.
{
  const lrc = [
    "[00:21.21] Yeah, you could be the greatest",
    "[00:10.50][00:40.00] Repeated chorus <img src=x>",
    "[00:24.35] You can be the King Kong",
    "[00:28.00]   ",
    "Not a timestamped line"
  ].join("\n")

  const lines = Model.parseSyncedLyrics(lrc)
  assert.equal(lines.length, 4)
  assert.equal(lines[0].timeSec, 10.5)
  assert.equal(lines[0].text.includes("<"), false)
  assert.equal(lines[0].text.includes(">"), false)
  assert.equal(lines[1].timeSec, 21.21)
  assert.equal(lines[2].timeSec, 24.35)
  assert.equal(lines[3].timeSec, 40)

  assert.equal(Model.activeLyricIndex(lines, 5), -1)
  assert.equal(Model.activeLyricIndex(lines, 10.4), 0)
  assert.equal(Model.activeLyricIndex(lines, 22), 1)
  assert.equal(Model.activeLyricIndex(lines, 50), 3)
}

// 15. Plain lyrics parsing: collapses excessive blanks, bounds lines, neutralizes markup.
{
  const plain = "\n\nLine 1 <b>bold</b>\n\n\n\nLine 2\n\n"
  const lines = Model.parsePlainLyrics(plain)
  assert.equal(lines.length, 3)
  assert.equal(lines[0].text.includes("<"), false)
  assert.equal(lines[1].text, "")
  assert.equal(lines[2].text, "Line 2")

  const huge = Array.from({ length: 600 }, (_, i) => `Line ${i}`).join("\n")
  assert.equal(Model.parsePlainLyrics(huge).length, Model.MAX_LYRIC_LINES)
}

// 16. Floating mini-player positioning & drag clamping across corners and bar edges.
{
  const br = Model.defaultMiniOrigin("bottom-right", 1920, 1080, 304, 180, "top", 26, 12)
  assert.deepEqual(br, { x: 1604, y: 888 })

  const tl = Model.defaultMiniOrigin("top-left", 1920, 1080, 304, 180, "top", 26, 12)
  assert.deepEqual(tl, { x: 12, y: 38 })

  const blBottomBar = Model.defaultMiniOrigin("bottom-left", 1920, 1080, 304, 180, "bottom", 26, 12)
  assert.deepEqual(blBottomBar, { x: 12, y: 862 })

  // Dragging off-screen clamps cleanly inside usable bounds.
  const clampedLow = Model.clampMiniOrigin(-500, -100, 1920, 1080, 304, 180, "top", 26, 12)
  assert.deepEqual(clampedLow, { x: 12, y: 38 })

  const clampedHigh = Model.clampMiniOrigin(9999, 9999, 1920, 1080, 304, 180, "top", 26, 12)
  assert.deepEqual(clampedHigh, { x: 1604, y: 888 })
}

// 17. PipeWire Brave audio stream lookup and volume icon mapping.
{
  const sink = { isStream: false, audio: { volume: 0.8 }, name: "alsa_output" }
  const firefox = { isStream: true, audio: { volume: 0.5 }, properties: { "application.name": "Firefox" } }
  const brave = { isStream: true, ready: true, audio: { volume: 0.7 }, properties: { "application.name": "Brave" } }

  assert.equal(Model.findBraveAudioNode([sink, firefox]), null)
  assert.equal(Model.findBraveAudioNode({ 0: sink, 1: firefox, 2: brave, length: 3 }), brave)

  assert.equal(Model.volumeIcon(0.8, true), "󰝟")
  assert.equal(Model.volumeIcon(0, false), "󰝟")
  assert.equal(Model.volumeIcon(0.2, false), "\uf026")
  assert.equal(Model.volumeIcon(0.5, false), "\uf027")
  assert.equal(Model.volumeIcon(0.9, false), "󰕾")
}

console.log("All 17 test suites passed.")
