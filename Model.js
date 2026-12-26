var MAX_TEXT_LENGTH = 240
var MAX_LYRIC_LINES = 400
var BACKGROUND_GRACE_MS = 3500

function toList(seq) {
  if (!seq || typeof seq.length !== "number") return []
  var out = []
  for (var i = 0; i < seq.length; i++) out.push(seq[i])
  return out
}

function safeText(value, allowNewlines) {
  var text = String(value === undefined || value === null ? "" : value)
  if (allowNewlines) {
    text = text.replace(/\r\n?/g, "\n")
    text = text.replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, "")
  } else {
    text = text.replace(/[\u0000-\u001F\u007F]+/g, " ")
  }
  // Neutralize angle brackets so untrusted track/artist strings cannot be
  // interpreted as Qt RichText/HTML if passed to an AutoText sink.
  text = text.replace(/</g, "\u2039").replace(/>/g, "\u203A")
  text = text.trim()
  if (text.length > MAX_TEXT_LENGTH) {
    text = text.slice(0, MAX_TEXT_LENGTH - 1) + "\u2026"
  }
  return text
}

function formatTime(seconds) {
  var numeric = Number(seconds)
  if (!isFinite(numeric) || numeric <= 0) return "0:00"
  var totalSeconds = Math.floor(numeric)
  var hours = Math.floor(totalSeconds / 3600)
  var minutes = Math.floor((totalSeconds % 3600) / 60)
  var remaining = totalSeconds % 60
  var secText = (remaining < 10 ? "0" : "") + remaining
  if (hours > 0) {
    var minText = (minutes < 10 ? "0" : "") + minutes
    return hours + ":" + minText + ":" + secText
  }
  return minutes + ":" + secText
}

function parseSyncedLyrics(lrcText) {
  var raw = String(lrcText || "")
  if (!raw.trim()) return []
  var rawLines = raw.replace(/\r\n?/g, "\n").split("\n")
  var entries = []
  var tagRe = /\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]/g

  for (var i = 0; i < rawLines.length; i++) {
    var line = rawLines[i]
    var times = []
    tagRe.lastIndex = 0
    var match
    while ((match = tagRe.exec(line)) !== null) {
      var mins = Number(match[1])
      var secs = Number(match[2])
      var frac = match[3] || ""
      var ms = frac.length === 3 ? Number(frac)
        : frac.length === 2 ? Number(frac) * 10
        : frac.length === 1 ? Number(frac) * 100
        : 0
      if (isFinite(mins) && isFinite(secs) && secs < 60 && isFinite(ms)) {
        times.push(mins * 60 + secs + ms / 1000)
      }
    }
    if (times.length === 0) continue
    var text = safeText(line.replace(tagRe, ""), false)
    if (!text) continue
    for (var j = 0; j < times.length; j++) {
      entries.push({ timeSec: times[j], text: text })
      if (entries.length >= MAX_LYRIC_LINES) break
    }
    if (entries.length >= MAX_LYRIC_LINES) break
  }

  entries.sort(function(a, b) { return a.timeSec - b.timeSec })
  return entries
}

function parsePlainLyrics(plainText) {
  var raw = String(plainText || "")
  if (!raw.trim()) return []
  var rawLines = raw.replace(/\r\n?/g, "\n").split("\n")
  var entries = []
  var lastBlank = true

  for (var i = 0; i < rawLines.length; i++) {
    var text = safeText(rawLines[i], false)
    if (!text) {
      if (!lastBlank) {
        entries.push({ timeSec: -1, text: "" })
        lastBlank = true
      }
    } else {
      entries.push({ timeSec: -1, text: text })
      lastBlank = false
    }
    if (entries.length >= MAX_LYRIC_LINES) break
  }

  while (entries.length > 0 && entries[entries.length - 1].text === "") {
    entries.pop()
  }
  return entries
}

function activeLyricIndex(lines, positionSec) {
  var list = toList(lines)
  var pos = Number(positionSec)
  if (list.length === 0 || !isFinite(pos)) return -1
  var target = pos + 0.25
  var active = -1
  for (var i = 0; i < list.length; i++) {
    var t = Number(list[i] && list[i].timeSec)
    if (!isFinite(t) || t < 0) return -1
    if (t <= target) active = i
    else break
  }
  return active
}

function lyricsCacheKey(title, artist, durationSec) {
  var normTitle = normalizeForMatch(title)
  var normArtist = normalizeForMatch(artist)
  var dur = Number(durationSec)
  var bucket = isFinite(dur) && dur > 0 ? Math.round(dur / 5) : 0
  return normTitle + "\u001f" + normArtist + "\u001f" + bucket
}

function miniBounds(screenW, screenH, cardW, cardH, barPosition, barSize, margin) {
  var sw = Math.max(1, Number(screenW) || 1)
  var sh = Math.max(1, Number(screenH) || 1)
  var cw = Math.max(1, Number(cardW) || 1)
  var ch = Math.max(1, Number(cardH) || 1)
  var pad = Math.max(0, Number(margin) || 0)
  var bar = Math.max(0, Number(barSize) || 0)
  var pos = String(barPosition || "top")

  var minX = pad + (pos === "left" ? bar : 0)
  var minY = pad + (pos === "top" ? bar : 0)
  var maxX = Math.max(minX, sw - cw - pad - (pos === "right" ? bar : 0))
  var maxY = Math.max(minY, sh - ch - pad - (pos === "bottom" ? bar : 0))
  return { minX: minX, minY: minY, maxX: maxX, maxY: maxY }
}

function defaultMiniOrigin(corner, screenW, screenH, cardW, cardH, barPosition, barSize, margin) {
  var b = miniBounds(screenW, screenH, cardW, cardH, barPosition, barSize, margin)
  var key = String(corner || "bottom-right").toLowerCase()
  var x = key.indexOf("left") !== -1 ? b.minX : b.maxX
  var y = key.indexOf("top") !== -1 ? b.minY : b.maxY
  return { x: Math.round(x), y: Math.round(y) }
}

function clampMiniOrigin(x, y, screenW, screenH, cardW, cardH, barPosition, barSize, margin) {
  var b = miniBounds(screenW, screenH, cardW, cardH, barPosition, barSize, margin)
  var nx = Number(x)
  var ny = Number(y)
  if (!isFinite(nx)) nx = b.maxX
  if (!isFinite(ny)) ny = b.maxY
  return {
    x: Math.round(Math.max(b.minX, Math.min(b.maxX, nx))),
    y: Math.round(Math.max(b.minY, Math.min(b.maxY, ny)))
  }
}

function findBraveAudioNode(nodes) {
  var list = toList(nodes)
  for (var i = 0; i < list.length; i++) {
    var node = list[i]
    if (!node || !node.isStream || !node.audio) continue
    var props = (node.ready && node.properties) ? node.properties : (node.properties || {})
    var label = [
      props["application.name"] || "",
      props["application.process.binary"] || "",
      props["node.name"] || "",
      node.description || "",
      node.name || ""
    ].join(" ")
    if (/\bbrave\b/i.test(label)) return node
  }
  return null
}

function volumeIcon(volume, muted) {
  var numeric = Number(volume)
  if (muted === true || !isFinite(numeric) || numeric <= 0.001) return "󰝟"
  if (numeric < 0.34) return "\uf026"
  if (numeric < 0.67) return "\uf027"
  return "󰕾"
}

function isBravePlayer(candidate) {
  if (!candidate) return false
  var dbusName = String(candidate.dbusName || "").toLowerCase()
  var identity = String(candidate.identity || "").trim().toLowerCase()
  var desktopEntry = String(candidate.desktopEntry || "").trim().toLowerCase()

  if (dbusName.indexOf("playerctld") !== -1 || desktopEntry === "playerctld") return false
  if (/^org\.mpris\.mediaplayer2\.brave(?:[-.]|$)/.test(dbusName)) return true
  if (identity === "brave" || identity === "brave browser" || identity === "brave-browser") return true
  if (/^brave(?:[-.]|$)/.test(desktopEntry)) return true
  return false
}

function playerPid(candidate) {
  if (!candidate) return 0
  var match = String(candidate.dbusName || "").match(/\.instance(\d+)$/)
  return match ? Number(match[1]) : 0
}

function isPlayerPlaying(candidate) {
  if (!candidate) return false
  if (candidate.isPlaying === true) return true
  var status = String(candidate.playbackStatus || "").toLowerCase()
  return status === "playing"
}

function hasTrackText(candidate) {
  if (!candidate) return false
  var title = String(candidate.trackTitle || "").trim()
  var artist = String(candidate.trackArtist || "").trim()
  return title !== "" || artist !== ""
}

function hasTrackControls(candidate) {
  if (!candidate) return false
  // If the candidate explicitly reports both canGoNext and canGoPrevious as false,
  // it is almost certainly a plain HTML5 <video> site (e.g. drama/streaming site)
  // rather than YouTube Music, which registers MediaSession prev/next handlers.
  if (candidate.canGoNext === false && candidate.canGoPrevious === false) return false
  return true
}

function isBraveWindow(win) {
  if (!win) return false
  var cls = String(win.class || "")
  var initCls = String(win.initialClass || "")
  var combined = cls + " " + initCls
  return /(?:^|[\s._-])brave(?:[\s._-]|$)/i.test(combined)
}

function isYtMusicAppWindow(win) {
  if (!win || !isBraveWindow(win)) return false
  var classes = [String(win.class || ""), String(win.initialClass || "")]
  for (var i = 0; i < classes.length; i++) {
    if (/(?:^|-)music\.youtube\.com__(?:-|$)/i.test(classes[i])) return true
  }
  return false
}

function isYtMusicTitle(title) {
  var value = String(title || "").trim()
  if (!value) return false
  // Matches:
  //   "YouTube Music - Brave"
  //   "Song Name - YouTube Music - Brave"
  //   "Song Name • Artist - YouTube Music - Brave"
  //   "YouTube Music" (Brave --app window)
  // Does NOT match regular YouTube: "Video Name - YouTube - Brave"
  return /(?:^|[\s|•·–—-])YouTube Music(?:\s*[-–—]\s*Brave(?:\s*\([^)]*\))?)?$/i.test(value)
}

function isYtMusicWindow(win) {
  if (!win || !isBraveWindow(win)) return false
  return isYtMusicAppWindow(win) || isYtMusicTitle(win.title)
}

function normalizeForMatch(value) {
  var text = String(value || "").toLowerCase().trim()
  text = text.replace(/^\(\d+\)\s*/, "")
  text = text.replace(/^[\u25B6\u23F5\uD83D\uDD0A]\s*/, "")
  text = text.replace(/\s+/g, " ")
  return text
}

function windowMatchesTrack(windowTitle, trackTitle) {
  var normWin = normalizeForMatch(windowTitle)
  var normTrack = normalizeForMatch(trackTitle)
  if (!normWin || normTrack.length < 3) return false
  var probe = normTrack.length > 24 ? normTrack.slice(0, 24).trim() : normTrack
  if (probe.length < 3) return false
  return normWin.indexOf(probe) !== -1
}

function braveWindowsForPid(windows, pid) {
  var allBrave = []
  var samePid = []
  var list = toList(windows)
  for (var i = 0; i < list.length; i++) {
    var win = list[i]
    if (!isBraveWindow(win)) continue
    allBrave.push(win)
    if (pid > 0 && Number(win.pid) === pid) samePid.push(win)
  }
  return samePid.length > 0 ? samePid : allBrave
}

function findYtMusicWindow(windows) {
  var list = toList(windows)
  var fallback = null
  for (var i = 0; i < list.length; i++) {
    var win = list[i]
    if (!isYtMusicWindow(win)) continue
    if (isYtMusicAppWindow(win)) return win
    if (!fallback) fallback = win
  }
  return fallback
}

function evaluatePlayer(candidate, windows, sessionState, nowMs) {
  if (!isBravePlayer(candidate)) {
    return { matched: false, strength: 0, reason: "not-brave" }
  }

  var metadata = candidate.metadata || {}
  var url = String(metadata["xesam:url"] || "").trim()
  if (url !== "") {
    if (/^https?:\/\/music\.youtube\.com(?::\d+)?(?:[/?#]|$)/i.test(url)) {
      return { matched: true, strength: 4, reason: "mpris-url" }
    }
    return { matched: false, strength: 0, reason: "non-ytm-url" }
  }

  var pid = playerPid(candidate)
  var braveWins = braveWindowsForPid(windows, pid)
  var trackTitle = String(candidate.trackTitle || "").trim()

  var hasYtmWindow = false
  var hasYtmTrackWindow = false
  var hasOtherTrackWindow = false

  for (var i = 0; i < braveWins.length; i++) {
    var win = braveWins[i]
    var winTitle = String(win.title || "")
    var isYtm = isYtMusicWindow(win)
    if (isYtm) {
      hasYtmWindow = true
      if (windowMatchesTrack(winTitle, trackTitle)) {
        hasYtmTrackWindow = true
      }
    } else if (windowMatchesTrack(winTitle, trackTitle)) {
      hasOtherTrackWindow = true
    }
  }

  if (hasYtmTrackWindow) {
    return { matched: true, strength: 3, reason: "ytm-window-matches-track" }
  }

  // If another non-YTM Brave window (e.g. regular YouTube, Twitch, Spotify Web)
  // explicitly shows this track's title, reject immediately even if a YouTube Music
  // window is sitting idle in another workspace or a background latch was active.
  if (hasOtherTrackWindow) {
    return { matched: false, strength: 0, reason: "other-brave-window-matches-track" }
  }

  if (hasYtmWindow) {
    if (!hasTrackControls(candidate)) {
      return { matched: false, strength: 0, reason: "no-track-controls" }
    }
    return { matched: true, strength: 2, reason: "ytm-window-present" }
  }

  // Background-tab session latch: user started playing in YouTube Music in Brave,
  // then switched to another tab in that same Brave window while playback kept running.
  var state = sessionState || {}
  var sameLatchedPid = state.latchedPid !== undefined && state.latchedPid === pid
  var playing = isPlayerPlaying(candidate)
  var now = Number(nowMs) || 0
  if (state.active && sameLatchedPid && (playing || now <= Number(state.graceUntilMs || 0))) {
    return { matched: true, strength: 1, reason: "background-tab-latch" }
  }

  return { matched: false, strength: 0, reason: "no-ytm-window" }
}

function selectBraveYtMusicPlayer(players, windows, sessionState, nowMs) {
  var list = toList(players)
  var now = Number(nowMs) || 0
  var best = null
  var bestEval = null
  var evaluations = []

  for (var i = 0; i < list.length; i++) {
    var candidate = list[i]
    var result = evaluatePlayer(candidate, windows, sessionState, now)
    var playing = isPlayerPlaying(candidate)
    evaluations.push({
      dbusName: String(candidate && candidate.dbusName || ""),
      identity: String(candidate && candidate.identity || ""),
      title: String(candidate && candidate.trackTitle || ""),
      artist: String(candidate && candidate.trackArtist || ""),
      playing: playing,
      canGoNext: candidate ? candidate.canGoNext : undefined,
      canGoPrevious: candidate ? candidate.canGoPrevious : undefined,
      matched: result.matched,
      strength: result.strength,
      reason: result.reason
    })

    if (!result.matched) continue
    if (!best) {
      best = candidate
      bestEval = result
      continue
    }

    var bestPlaying = isPlayerPlaying(best)
    if (playing && !bestPlaying) {
      best = candidate
      bestEval = result
    } else if (playing === bestPlaying && result.strength > bestEval.strength) {
      best = candidate
      bestEval = result
    }
  }

  var bestIsPlaying = best ? isPlayerPlaying(best) : false
  var nextSessionState = { active: false, latchedPid: 0, graceUntilMs: 0 }

  if (best && bestEval) {
    var pid = playerPid(best)
    if (bestEval.strength >= 2) {
      // Directly verified via MPRIS URL or visible Brave YouTube Music window.
      // Latch if playing (or while directly visible so a brief tab switch right after play works).
      if (bestIsPlaying) {
        nextSessionState = {
          active: true,
          latchedPid: pid,
          graceUntilMs: now + BACKGROUND_GRACE_MS
        }
      }
    } else if (bestEval.reason === "background-tab-latch") {
      // Carry forward latch while playback remains active or inside the short transition grace.
      if (bestIsPlaying) {
        nextSessionState = {
          active: true,
          latchedPid: pid,
          graceUntilMs: now + BACKGROUND_GRACE_MS
        }
      } else if (sessionState && now <= Number(sessionState.graceUntilMs || 0)) {
        nextSessionState = {
          active: true,
          latchedPid: pid,
          graceUntilMs: Number(sessionState.graceUntilMs || 0)
        }
      }
    }
  }

  // Keep track title & controls in the taskbar whenever Brave has an active
  // YouTube Music session (playing or paused while a YouTube Music tab/window
  // is open); collapse only once no YouTube Music tab/session is active.
  var showBarDetails = !!(best && hasTrackText(best))

  return {
    player: best,
    playing: bestIsPlaying,
    matched: best !== null,
    showBarDetails: showBarDetails,
    reason: bestEval ? bestEval.reason : "none",
    strength: bestEval ? bestEval.strength : 0,
    nextSessionState: nextSessionState,
    evaluations: evaluations
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    BACKGROUND_GRACE_MS: BACKGROUND_GRACE_MS,
    MAX_LYRIC_LINES: MAX_LYRIC_LINES,
    safeText: safeText,
    formatTime: formatTime,
    parseSyncedLyrics: parseSyncedLyrics,
    parsePlainLyrics: parsePlainLyrics,
    activeLyricIndex: activeLyricIndex,
    lyricsCacheKey: lyricsCacheKey,
    miniBounds: miniBounds,
    defaultMiniOrigin: defaultMiniOrigin,
    clampMiniOrigin: clampMiniOrigin,
    findBraveAudioNode: findBraveAudioNode,
    volumeIcon: volumeIcon,
    isBravePlayer: isBravePlayer,
    playerPid: playerPid,
    isPlayerPlaying: isPlayerPlaying,
    hasTrackText: hasTrackText,
    isBraveWindow: isBraveWindow,
    isYtMusicAppWindow: isYtMusicAppWindow,
    isYtMusicTitle: isYtMusicTitle,
    isYtMusicWindow: isYtMusicWindow,
    normalizeForMatch: normalizeForMatch,
    windowMatchesTrack: windowMatchesTrack,
    braveWindowsForPid: braveWindowsForPid,
    findYtMusicWindow: findYtMusicWindow,
    evaluatePlayer: evaluatePlayer,
    selectBraveYtMusicPlayer: selectBraveYtMusicPlayer
  }
}
