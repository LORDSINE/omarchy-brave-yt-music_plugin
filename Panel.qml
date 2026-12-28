import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Model.js" as Model

Ui.Panel {
  id: root
  moduleName: "dxn.yt-music"
  ipcTarget: "dxn.yt-music"

  // Injected by Bar when a fullscreen window covers the bar strip.
  property bool underFullscreen: false
  readonly property bool acceptsUnderFullscreen: true

  // Preview overrides for `omarchy agent look plugin --set ...`
  property bool previewPlaying: false
  property string previewTitle: ""
  property string previewArtist: ""
  property string previewAlbum: ""
  property string previewLyrics: ""

  readonly property var players: Mpris.players ? Mpris.players.values : []
  readonly property var toplevels: Hyprland.toplevels ? Hyprland.toplevels.values : []

  property var braveWindows: []
  property var player: null
  property bool playerPlaying: false
  property bool barDetailsVisible: false
  property string matchReason: "none"
  property var sessionLatch: ({ active: false, latchedPid: 0, graceUntilMs: 0 })
  property string launchError: ""
  property string pendingFocusAddress: ""

  // On-demand lyrics state (fetched only while popup is open)
  property var lyricsLines: []
  property bool lyricsSynced: false
  property bool lyricsCollapsed: false
  property string lyricsLoadedKey: ""
  property string lyricsInFlightKey: ""
  property var lyricsCache: ({})
  property var lyricsCacheOrder: []

  // Floating all-workspaces mini-player state
  property bool miniOpen: false
  property bool miniKeepAlive: false

  readonly property bool vertical: bar ? bar.vertical : false
  readonly property int barSize: bar ? bar.barSize : Style.bar.sizeHorizontal
  readonly property color contentForeground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dimForeground: Qt.darker(contentForeground, 1.45)
  readonly property color barColor: bar ? bar.barForeground : Commons.Color.foreground
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property int maxTitleWidth: Math.max(80, Math.min(320, Number(setting("maxTitleWidth", 180))))
  readonly property bool showArtist: setting("showArtist", true) !== false
  readonly property bool showIconWhenIdle: setting("showIconWhenIdle", true) !== false
  readonly property bool appMode: setting("appMode", false) === true
  readonly property bool autoPlayOnOpen: setting("autoPlayOnOpen", true) !== false
  readonly property bool scrollLongTitles: setting("scrollLongTitles", true) !== false
  readonly property bool showLyrics: setting("showLyrics", true) !== false
  readonly property string miniPosition: setting("miniPosition", "bottom-right")
  readonly property bool miniHideOnFullscreen: setting("miniHideOnFullscreen", true) !== false

  readonly property bool playing: previewPlaying || playerPlaying
  readonly property bool showBarDetails: previewPlaying || barDetailsVisible
  readonly property bool hasSession: previewPlaying || player !== null
  readonly property bool lyricsSurfaceOpen: opened || miniOpen
  readonly property bool hasLyrics: showLyrics && hasSession && lyricsLines.length > 0
  readonly property real currentPosition: progressSlider.dragging
    ? progressSlider.liveValue
    : (player ? Number(player.position || 0) : 0)
  readonly property int currentLyricIndex: lyricsSynced
    ? Model.activeLyricIndex(lyricsLines, currentPosition)
    : -1

  readonly property string rawTrackTitle: previewPlaying
    ? (previewTitle || "Midnight City")
    : (player ? String(player.trackTitle || "") : "")
  readonly property string rawArtistName: previewPlaying
    ? previewArtist
    : (player ? String(player.trackArtist || "") : "")
  readonly property string rawAlbumName: previewPlaying
    ? previewAlbum
    : (player ? String(player.trackAlbum || "") : "")

  readonly property string trackTitle: Model.safeText(rawTrackTitle, false)
  readonly property string artistName: Model.safeText(rawArtistName, false)
  readonly property string albumName: Model.safeText(rawAlbumName, false)
  readonly property string artUrl: (!previewPlaying && player) ? String(player.trackArtUrl || player.artUrl || "") : ""

  readonly property string barTrackLabel: {
    if (!trackTitle && !artistName) return ""
    if (showArtist && trackTitle && artistName) return trackTitle + " · " + artistName
    return trackTitle || artistName
  }

  readonly property string barTooltipText: {
    if (showBarDetails && barTrackLabel !== "") {
      return Model.safeText(trackTitle + (artistName ? " — " + artistName : ""), false)
        + "\n" + strings.t("tooltip.playingHint")
    }
    return strings.t("tooltip.idle") + "\n" + strings.t("tooltip.idleHint")
  }

  readonly property bool hasYtMusicWindowOpen: Model.findYtMusicWindow(braveWindows) !== null

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  visible: showBarDetails || showIconWhenIdle || opened
  implicitWidth: visible ? barRow.implicitWidth : 0
  implicitHeight: barSize

  function updateWindows() {
    var list = []
    for (var i = 0; i < toplevels.length; i++) {
      var item = toplevels[i]
      if (item && item.lastIpcObject) list.push(item.lastIpcObject)
    }
    braveWindows = list
  }

  function refreshSelection() {
    var result = Model.selectBraveYtMusicPlayer(players, braveWindows, sessionLatch, Date.now())
    player = result.player
    playerPlaying = result.playing
    barDetailsVisible = result.showBarDetails
    matchReason = result.reason
    sessionLatch = result.nextSessionState
    if (sessionLatch && sessionLatch.active && !playerPlaying) {
      var remaining = Math.max(100, Number(sessionLatch.graceUntilMs || 0) - Date.now() + 50)
      graceExpiryTimer.interval = remaining
      graceExpiryTimer.restart()
    } else {
      graceExpiryTimer.stop()
    }
  }

  function playTrack() {
    if (!player) return
    if (player.canPlay) player.play()
    else if (player.canTogglePlaying && !playerPlaying) player.togglePlaying()
  }

  function togglePlayback() {
    if (!player) return
    if (player.canTogglePlaying) player.togglePlaying()
    else if (playerPlaying && player.canPause) player.pause()
    else if (!playerPlaying && player.canPlay) player.play()
  }

  function previousTrack() {
    if (player && player.canGoPrevious) player.previous()
  }

  function nextTrack() {
    if (player && player.canGoNext) player.next()
  }

  function clearLyricsDisplay() {
    lyricsLines = []
    lyricsSynced = false
    lyricsLoadedKey = ""
  }

  function storeLyricsCache(key, entry) {
    if (!key) return
    var nextCache = Object.assign({}, lyricsCache)
    var nextOrder = lyricsCacheOrder.filter(function(item) { return item !== key })
    nextCache[key] = entry
    nextOrder.push(key)
    while (nextOrder.length > 20) {
      var oldest = nextOrder.shift()
      delete nextCache[oldest]
    }
    lyricsCache = nextCache
    lyricsCacheOrder = nextOrder
  }

  function applyLyricsEntry(key, entry) {
    lyricsLoadedKey = key
    if (!entry || !entry.found) {
      lyricsLines = []
      lyricsSynced = false
      return
    }
    if (entry.synced && entry.synced.length > 0) {
      lyricsLines = entry.synced
      lyricsSynced = true
    } else if (entry.plain && entry.plain.length > 0) {
      lyricsLines = entry.plain
      lyricsSynced = false
    } else {
      lyricsLines = []
      lyricsSynced = false
    }
  }

  function currentLyricsKey() {
    if (!hasSession || rawTrackTitle.trim() === "") return ""
    var duration = (!previewPlaying && player && player.length > 0) ? Number(player.length) : 0
    return Model.lyricsCacheKey(rawTrackTitle, rawArtistName, duration)
  }

  function requestLyrics() {
    if (!showLyrics || !lyricsSurfaceOpen || !hasSession) return
    if (previewLyrics !== "") {
      var previewSynced = Model.parseSyncedLyrics(previewLyrics)
      if (previewSynced.length > 0) {
        applyLyricsEntry("preview", { found: true, synced: previewSynced, plain: [] })
      } else {
        var previewPlain = Model.parsePlainLyrics(previewLyrics)
        applyLyricsEntry("preview", { found: previewPlain.length > 0, synced: [], plain: previewPlain })
      }
      return
    }

    var key = currentLyricsKey()
    if (!key) {
      clearLyricsDisplay()
      return
    }
    if (key === lyricsLoadedKey) return
    if (lyricsCache[key] !== undefined) {
      applyLyricsEntry(key, lyricsCache[key])
      return
    }
    if (lyricsProc.running) {
      if (lyricsInFlightKey === key) return
      lyricsProc.running = false
    }

    // Clear stale lyrics from the previous track while fetching the new track.
    lyricsLines = []
    lyricsSynced = false
    lyricsLoadedKey = ""
    lyricsInFlightKey = key

    var scriptPath = decodeURIComponent(Qt.resolvedUrl("lyrics.py").toString().replace(/^file:\/\//, ""))
    var duration = (!previewPlaying && player && player.length > 0) ? Math.round(Number(player.length)) : 0
    lyricsProc.command = [
      "python3",
      scriptPath,
      "--title", rawTrackTitle,
      "--artist", rawArtistName,
      "--album", rawAlbumName,
      "--duration", String(duration)
    ]
    lyricsProc.running = true
  }

  function scheduleLyricsFetch() {
    if (!showLyrics || !lyricsSurfaceOpen || !hasSession) return
    var key = currentLyricsKey()
    if (key && lyricsCache[key] !== undefined) {
      applyLyricsEntry(key, lyricsCache[key])
      return
    }
    lyricsFetchDebounce.restart()
  }

  function openInBrave(alsoResume, preferExistingBrave) {
    if (launcherProc.running) return
    launchError = ""
    if (alsoResume && autoPlayOnOpen && player && !playerPlaying) {
      playTrack()
    }
    var scriptPath = decodeURIComponent(Qt.resolvedUrl("launch.sh").toString().replace(/^file:\/\//, ""))
    var cmd = ["bash", scriptPath]
    if (appMode) cmd.push("--app")
    if (preferExistingBrave || player !== null) {
      cmd.push("--prefer-brave")
      var pid = Model.playerPid(player)
      if (pid > 0) {
        cmd.push("--pid")
        cmd.push(String(pid))
      }
    }
    launcherProc.command = cmd
    launcherProc.running = true
  }

  function openMini() {
    miniUnloadTimer.stop()
    miniKeepAlive = true
    miniOpen = true
    if (opened) close()
    if (player) player.positionChanged()
    requestLyrics()
  }

  function closeMini() {
    miniOpen = false
    miniUnloadTimer.restart()
  }

  function toggleMini() {
    if (miniOpen) closeMini()
    else openMini()
  }

  function focusBraveWorkspace() {
    rightClickTimer.stop()
    if (opened) close()
    openInBrave(!showBarDetails, showBarDetails)
  }

  function handleBarClick(mouseButton) {
    if (mouseButton === Qt.LeftButton) {
      rightClickTimer.stop()
      toggle()
      return
    }
    if (mouseButton === Qt.RightButton) {
      if (rightClickTimer.running) {
        focusBraveWorkspace()
      } else {
        rightClickTimer.restart()
      }
    } else if (mouseButton === Qt.MiddleButton) {
      rightClickTimer.stop()
      if (player) togglePlayback()
      else openInBrave(false, false)
    }
  }

  function handleBarWheel(delta) {
    if (!player) return
    if (delta > 0) previousTrack()
    else if (delta < 0) nextTrack()
  }

  Timer {
    id: rightClickTimer
    interval: 280
    onTriggered: root.toggleMini()
  }

  Timer {
    id: graceExpiryTimer
    interval: Model.BACKGROUND_GRACE_MS + 50
    onTriggered: root.refreshSelection()
  }

  Timer {
    id: windowRefreshDebounce
    interval: 80
    onTriggered: Hyprland.refreshToplevels()
  }

  Timer {
    id: focusAfterLaunchTimer
    interval: 180
    onTriggered: {
      if (root.pendingFocusAddress !== "") {
        var addr = root.pendingFocusAddress
        root.pendingFocusAddress = ""
        Quickshell.execDetached([
          "hyprctl",
          "dispatch",
          "hl.dsp.focus({ window = \"address:" + addr + "\" })"
        ])
      }
    }
  }

  Timer {
    id: miniUnloadTimer
    interval: 220
    onTriggered: if (!root.miniOpen) root.miniKeepAlive = false
  }

  Timer {
    id: lyricsFetchDebounce
    interval: 220
    onTriggered: root.requestLyrics()
  }

  // Tick playback position only while the popup or mini-player is open and playing.
  Timer {
    interval: root.lyricsSynced ? 400 : 1000
    running: root.lyricsSurfaceOpen && root.playerPlaying && root.player !== null
    repeat: true
    onTriggered: if (root.player) root.player.positionChanged()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? event.name : ""
      if (name === "openwindow" || name === "closewindow" || name === "windowtitle" || name === "windowtitlev2") {
        windowRefreshDebounce.restart()
      }
    }
  }

  Instantiator {
    model: root.toplevels
    onObjectAdded: root.updateWindows()
    onObjectRemoved: root.updateWindows()
    delegate: Connections {
      required property var modelData
      target: modelData
      function onLastIpcObjectChanged() { root.updateWindows() }
    }
  }

  Instantiator {
    model: root.players
    onObjectAdded: root.refreshSelection()
    onObjectRemoved: root.refreshSelection()
    delegate: Connections {
      required property var modelData
      target: modelData
      function onReady() { root.refreshSelection() }
      function onMetadataChanged() { root.refreshSelection() }
      function onIdentityChanged() { root.refreshSelection() }
      function onDesktopEntryChanged() { root.refreshSelection() }
      function onIsPlayingChanged() { root.refreshSelection() }
      function onPlaybackStateChanged() { root.refreshSelection() }
      function onTrackTitleChanged() { root.refreshSelection() }
      function onTrackArtistChanged() { root.refreshSelection() }
      function onTrackAlbumChanged() { root.refreshSelection() }
      function onTrackArtUrlChanged() { root.refreshSelection() }
    }
  }

  Process {
    id: launcherProc
    stdout: StdioCollector { id: launcherStdout }
    stderr: StdioCollector { id: launcherStderr }
    onExited: function(exitCode, exitStatus) {
      if (exitCode !== 0 || exitStatus !== 0) {
        root.launchError = Model.safeText(launcherStderr.text, false) || strings.t("error.launch")
        root.open()
        return
      }
      try {
        var payload = JSON.parse(launcherStdout.text)
        if (payload.action === "launch" && Array.isArray(payload.command) && payload.command.length > 0) {
          var valid = payload.command.every(function(arg) { return typeof arg === "string" })
          if (!valid) throw new Error("Invalid command payload")
          Quickshell.execDetached(payload.command)
          if (typeof payload.focusAddress === "string" && /^0x[0-9a-fA-F]+$/.test(payload.focusAddress)) {
            root.pendingFocusAddress = payload.focusAddress
            focusAfterLaunchTimer.restart()
          }
        }
      } catch (err) {
        root.launchError = strings.t("error.launch")
        root.open()
      }
    }
  }

  Process {
    id: lyricsProc
    property string activeKey: ""
    stdout: StdioCollector { id: lyricsStdout }
    stderr: StdioCollector { id: lyricsStderr }
    onRunningChanged: {
      if (running) activeKey = root.lyricsInFlightKey
    }
    onExited: function(exitCode, exitStatus) {
      var finishedKey = activeKey
      if (root.lyricsInFlightKey === finishedKey) root.lyricsInFlightKey = ""
      var entry = { found: false, synced: [], plain: [] }
      if (exitCode === 0 && exitStatus === 0) {
        try {
          var payload = JSON.parse(lyricsStdout.text)
          if (payload && payload.found === true && payload.instrumental !== true) {
            var synced = Model.parseSyncedLyrics(payload.synced || "")
            var plain = synced.length === 0 ? Model.parsePlainLyrics(payload.plain || "") : []
            if (synced.length > 0 || plain.length > 0) {
              entry = { found: true, synced: synced, plain: plain }
            }
          }
        } catch (err) {
          entry = { found: false, synced: [], plain: [] }
        }
      }
      root.storeLyricsCache(finishedKey, entry)
      var currentKey = root.currentLyricsKey()
      if (currentKey && currentKey === finishedKey) {
        root.applyLyricsEntry(finishedKey, entry)
      } else if (root.lyricsSurfaceOpen && root.showLyrics && currentKey && currentKey !== root.lyricsLoadedKey) {
        root.scheduleLyricsFetch()
      }
    }
  }

  IpcHandler {
    enabled: root.manageIpc
    target: root.ipcTarget + ".controls"

    function status(): string {
      var evalResult = Model.selectBraveYtMusicPlayer(root.players, root.braveWindows, root.sessionLatch, Date.now())
      return JSON.stringify({
        selected: root.player ? root.player.dbusName : "",
        playing: root.playerPlaying,
        showBarDetails: root.barDetailsVisible,
        reason: root.matchReason,
        title: root.trackTitle,
        artist: root.artistName,
        ytMusicWindowOpen: root.hasYtMusicWindowOpen,
        braveWindowCount: root.braveWindows.filter(Model.isBraveWindow).length,
        lyricsAvailable: root.hasLyrics,
        lyricsSynced: root.lyricsSynced,
        lyricsLineCount: root.lyricsLines.length,
        miniOpen: root.miniOpen,
        evaluations: evalResult.evaluations
      })
    }

    function open(): void { root.openInBrave(true) }
    function playPause(): void { root.togglePlayback() }
    function previous(): void { root.previousTrack() }
    function next(): void { root.nextTrack() }
    function toggleMini(): void { root.toggleMini() }
    function openMini(): void { root.openMini() }
    function closeMini(): void { root.closeMini() }
  }

  Component.onCompleted: {
    updateWindows()
    refreshSelection()
    if (Hyprland) windowRefreshDebounce.start()
  }

  onPlayersChanged: refreshSelection()
  onOpenedChanged: {
    if (opened) {
      if (player) player.positionChanged()
      requestLyrics()
    }
  }
  onRawTrackTitleChanged: {
    if (!hasSession) clearLyricsDisplay()
    else scheduleLyricsFetch()
  }
  onRawArtistNameChanged: {
    if (hasSession) scheduleLyricsFetch()
  }
  onHasSessionChanged: {
    if (!hasSession) {
      clearLyricsDisplay()
    } else {
      scheduleLyricsFetch()
    }
  }
  onShowLyricsChanged: {
    if (!showLyrics) clearLyricsDisplay()
    else if (lyricsSurfaceOpen) requestLyrics()
  }
  onToplevelsChanged: {
    updateWindows()
    windowRefreshDebounce.restart()
  }
  onBraveWindowsChanged: refreshSelection()

  Row {
    id: barRow
    anchors.centerIn: parent
    spacing: 0

    Ui.BarIconButton {
      id: iconButton
      bar: root.bar
      text: "󰗃"
      tooltipText: root.barTooltipText
      active: root.opened
      pressFeedbackButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
      onPressed: function(buttonCode) { root.handleBarClick(buttonCode) }
      onWheelMoved: function(delta) { root.handleBarWheel(delta) }
    }

    Item {
      id: labelSlot
      property var bar: root.bar
      property var registeredBar: null
      readonly property bool shown: root.showBarDetails && !root.vertical && root.barTrackLabel !== ""
      readonly property real targetWidth: shown
        ? Math.round(Math.min(root.maxTitleWidth, trackLabelText.implicitWidth) + Style.space(4))
        : 0
      readonly property bool tooltipHovered: visible && labelMouse.containsMouse

      function triggerPress(button) {
        if (root.bar) root.bar.hideTooltip(labelSlot)
        root.handleBarClick(button)
      }

      function syncClickRegistration() {
        if (registeredBar && registeredBar.unregisterClickTarget) registeredBar.unregisterClickTarget(labelSlot)
        registeredBar = bar
        if (registeredBar && registeredBar.registerClickTarget) registeredBar.registerClickTarget(labelSlot)
      }

      visible: width > 0
      width: targetWidth
      height: root.barSize
      clip: true

      onBarChanged: syncClickRegistration()
      onVisibleChanged: if (!visible && root.bar) root.bar.hideTooltip(labelSlot)
      Component.onCompleted: syncClickRegistration()
      Component.onDestruction: {
        if (registeredBar && registeredBar.unregisterClickTarget) registeredBar.unregisterClickTarget(labelSlot)
      }

      Behavior on width {
        NumberAnimation {
          duration: Style.duration(180)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      Item {
        id: scrollViewport
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.rightMargin: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        height: trackLabelText.implicitHeight
        clip: true

        Text {
          id: trackLabelText
          textFormat: Text.PlainText
          text: root.barTrackLabel
          color: root.barColor
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.bodySmall
          renderType: Text.NativeRendering
          anchors.verticalCenter: parent.verticalCenter
          width: marqueeAnim.running || !needsScroll ? implicitWidth : scrollViewport.width
          elide: marqueeAnim.running || !needsScroll ? Text.ElideNone : Text.ElideRight

          readonly property real overflowPx: Math.max(0, implicitWidth - scrollViewport.width)
          readonly property bool needsScroll: overflowPx > 2 && scrollViewport.width > 0

          onTextChanged: x = 0

          SequentialAnimation {
            id: marqueeAnim
            running: root.scrollLongTitles
              && trackLabelText.needsScroll
              && root.playing
              && labelSlot.shown
              && root.visible
              && (!root.bar || (!root.bar.barHidden && !root.bar.sessionLocked))
              && !root.underFullscreen
              && !root.opened
              && !root.vertical
              && !Style.reduceMotion
            loops: Animation.Infinite
            onRunningChanged: if (!running) trackLabelText.x = 0

            PauseAnimation { duration: Style.duration(1800) }
            NumberAnimation {
              target: trackLabelText
              property: "x"
              to: -trackLabelText.overflowPx
              duration: Style.duration(Math.max(2400, trackLabelText.overflowPx * 32))
              easing.type: Easing.Linear
            }
            PauseAnimation { duration: Style.duration(1400) }
            NumberAnimation {
              target: trackLabelText
              property: "x"
              to: 0
              duration: Style.duration(Math.max(1200, trackLabelText.overflowPx * 18))
              easing.type: Easing.OutCubic
            }
          }
        }
      }

      MouseArea {
        id: labelMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onEntered: if (root.bar) root.bar.showTooltip(labelSlot, root.barTooltipText)
        onExited: if (root.bar) root.bar.hideTooltip(labelSlot)
        onClicked: function(mouse) { labelSlot.triggerPress(mouse.button) }
        onWheel: function(wheel) { root.handleBarWheel(wheel.angleDelta.y) }
      }
    }

    Row {
      id: quickControls
      visible: root.showBarDetails && !root.vertical
      spacing: 0
      // Keep previous, play/pause, next in transport order in every language.
      LayoutMirroring.enabled: false
      LayoutMirroring.childrenInherit: true

      Ui.BarIconButton {
        bar: root.bar
        slotSize: Style.space(22)
        text: "󰒮"
        tooltipText: strings.t("action.previous")
        pressFeedbackButtons: Qt.LeftButton
        interactive: root.previewPlaying || (root.player !== null && root.player.canGoPrevious)
        dimmed: !interactive
        onPressed: function(buttonCode) {
          if (buttonCode === Qt.LeftButton) root.previousTrack()
        }
      }

      Ui.BarIconButton {
        bar: root.bar
        slotSize: Style.space(22)
        text: root.playing ? "󰏤" : "󰐊"
        tooltipText: root.playing ? strings.t("action.pause") : strings.t("action.play")
        pressFeedbackButtons: Qt.LeftButton
        interactive: root.previewPlaying || root.player !== null
        dimmed: !interactive
        onPressed: function(buttonCode) {
          if (buttonCode === Qt.LeftButton) root.togglePlayback()
        }
      }

      Ui.BarIconButton {
        bar: root.bar
        slotSize: Style.space(22)
        text: "󰒭"
        tooltipText: strings.t("action.next")
        pressFeedbackButtons: Qt.LeftButton
        interactive: root.previewPlaying || (root.player !== null && root.player.canGoNext)
        dimmed: !interactive
        onPressed: function(buttonCode) {
          if (buttonCode === Qt.LeftButton) root.nextTrack()
        }
      }
    }
  }

  Ui.KeyboardPanel {
    id: popup
    anchorItem: iconButton
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(popupColumn.implicitHeight)

    Ui.PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent

      onMoveRequested: function(dx, dy) {
        if (dx > 0) root.nextTrack()
        else if (dx < 0) root.previousTrack()
      }
      onActivateRequested: root.player ? root.togglePlayback() : root.openInBrave(true)
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(text) {
        if (text === " ") root.togglePlayback()
        else if (text === "n") root.nextTrack()
        else if (text === "p") root.previousTrack()
        else if (text === "l" && root.hasLyrics) root.lyricsCollapsed = !root.lyricsCollapsed
        else if (text === "m") root.toggleMini()
        else if (text === "o") root.openInBrave(true)
      }

      Column {
        id: popupColumn
        width: parent.width
        spacing: Style.space(10)

        RowLayout {
          width: parent.width
          spacing: Style.space(10)

          Column {
            Layout.fillWidth: true
            spacing: Style.space(2)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: strings.t("title")
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.subtitle
              font.bold: true
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.playing
                ? strings.t("status.playing")
                : (root.player ? strings.t("status.paused") : strings.t("status.idle"))
              color: root.playing ? Commons.Color.accent : root.dimForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          Ui.PanelActionButton {
            iconText: "󰐃"
            tooltipText: root.miniOpen ? strings.t("mini.unpin") : strings.t("mini.popout")
            foreground: root.miniOpen ? Commons.Color.accent : root.contentForeground
            hoverColor: Commons.Color.accent
            bordered: true
            outlined: root.miniOpen
            fontFamily: root.contentFontFamily
            size: Style.space(28)
            onClicked: root.toggleMini()
          }

          Ui.Button {
            text: root.hasYtMusicWindowOpen ? strings.t("button.focus") : strings.t("button.open")
            foreground: root.contentForeground
            onClicked: {
              root.close()
              root.openInBrave(false)
            }
          }
        }

        Ui.PanelSeparator {
          width: parent.width
          foreground: root.contentForeground
        }

        Text {
          visible: root.launchError !== ""
          width: parent.width
          textFormat: Text.PlainText
          text: root.launchError
          color: Commons.Color.urgent
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }

        Row {
          visible: root.hasSession
          width: parent.width
          spacing: Style.space(12)

          Ui.BorderSurface {
            id: coverBox
            width: Style.space(76)
            height: width
            radius: Style.cornerRadius
            color: Style.normalFillFor(root.contentForeground, Commons.Color.accent)
            borderSpec: Border.controlSpec("normal", root.contentForeground, Commons.Color.accent)

            Ui.SizedImage {
              id: albumArt
              anchors.fill: parent
              anchors.margins: Style.space(2)
              crop: true
              cache: false
              url: popup.visible && root.artUrl !== "" ? root.artUrl : ""
              visible: String(url) !== ""
            }

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              visible: albumArt.status !== Image.Ready
              text: "󰝚"
              color: root.dimForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.displayLarge
            }
          }

          Column {
            width: parent.width - coverBox.width - parent.spacing
            anchors.verticalCenter: coverBox.verticalCenter
            spacing: Style.space(3)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.trackTitle || strings.t("title")
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.subtitle
              font.bold: true
              wrapMode: Text.Wrap
              elide: Text.ElideRight
              maximumLineCount: 2
            }

            Text {
              visible: root.artistName !== ""
              width: parent.width
              textFormat: Text.PlainText
              text: root.artistName
              color: root.contentForeground
              opacity: 0.82
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
              maximumLineCount: 1
            }

            Text {
              visible: root.albumName !== ""
              width: parent.width
              textFormat: Text.PlainText
              text: root.albumName
              color: root.dimForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
              maximumLineCount: 1
            }
          }
        }

        Column {
          visible: root.player !== null
          width: parent.width
          spacing: Style.space(2)

          Ui.PanelSlider {
            id: progressSlider
            width: parent.width
            bar: root.bar
            minimum: 0
            maximum: root.player && root.player.length > 0 ? root.player.length : 1
            value: root.player ? root.player.position : 0
            step: 5
            enabled: root.player !== null && root.player.canSeek && root.player.length > 0
            opacity: enabled ? 1 : 0.45
            trackHeight: Math.max(3, Style.space(3))
            knobSize: Style.space(10)
            onReleased: function(nextPosition) {
              if (root.player && root.player.canSeek && root.player.length > 0) {
                root.player.position = nextPosition
              }
            }
          }

          RowLayout {
            width: parent.width

            Text {
              textFormat: Text.PlainText
              text: Model.formatTime(progressSlider.dragging ? progressSlider.liveValue : (root.player ? root.player.position : 0))
              color: root.dimForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }

            Item { Layout.fillWidth: true }

            Text {
              textFormat: Text.PlainText
              text: Model.formatTime(root.player ? root.player.length : 0)
              color: root.dimForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }

        Item {
          visible: root.hasSession
          width: parent.width
          height: Style.space(36)

          Row {
            anchors.centerIn: parent
            spacing: Style.space(14)
            // Transport controls keep previous, play/pause, next order in every language.
            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: true

            Ui.PanelActionButton {
              iconText: "󰒮"
              tooltipText: strings.t("action.previous")
              foreground: root.contentForeground
              hoverColor: Commons.Color.accent
              fontFamily: root.contentFontFamily
              size: Style.space(30)
              enabled: root.player !== null && root.player.canGoPrevious
              onClicked: root.previousTrack()
            }

            Ui.PanelActionButton {
              iconText: root.playing ? "󰏤" : "󰐊"
              tooltipText: root.playing ? strings.t("action.pause") : strings.t("action.play")
              foreground: Commons.Color.accent
              hoverColor: Commons.Color.accent
              fontFamily: root.contentFontFamily
              fontSize: Style.font.iconLarge
              size: Style.space(36)
              enabled: root.player !== null
              onClicked: root.togglePlayback()
            }

            Ui.PanelActionButton {
              iconText: "󰒭"
              tooltipText: strings.t("action.next")
              foreground: root.contentForeground
              hoverColor: Commons.Color.accent
              fontFamily: root.contentFontFamily
              size: Style.space(30)
              enabled: root.player !== null && root.player.canGoNext
              onClicked: root.nextTrack()
            }
          }
        }

        Column {
          visible: root.hasLyrics
          width: parent.width
          spacing: Style.space(6)

          Ui.PanelSeparator {
            width: parent.width
            foreground: root.contentForeground
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(6)

            Text {
              textFormat: Text.PlainText
              text: strings.t("lyrics.title")
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            Text {
              visible: root.lyricsSynced
              textFormat: Text.PlainText
              text: "· " + strings.t("lyrics.synced")
              color: Commons.Color.accent
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }

            Item { Layout.fillWidth: true }

            Text {
              textFormat: Text.PlainText
              text: root.lyricsCollapsed ? strings.t("lyrics.show") : strings.t("lyrics.hide")
              color: lyricsToggleMouse.containsMouse ? Commons.Color.accent : root.dimForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption

              MouseArea {
                id: lyricsToggleMouse
                anchors.fill: parent
                anchors.margins: -Style.space(4)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.lyricsCollapsed = !root.lyricsCollapsed
              }
            }
          }

          Ui.BorderSurface {
            id: lyricsBox
            visible: !root.lyricsCollapsed
            width: parent.width
            height: visible ? Math.min(Style.space(184), Math.max(Style.space(52), lyricsList.contentHeight + Style.space(16))) : 0
            radius: Style.cornerRadius
            color: Style.normalFillFor(root.contentForeground, Commons.Color.accent)
            borderSpec: Border.controlSpec("normal", root.contentForeground, Commons.Color.accent)
            clip: true

            Timer {
              id: resumeAutoScrollTimer
              interval: 4000
              onTriggered: lyricsList.userScrolled = false
            }

            ListView {
              id: lyricsList
              anchors.fill: parent
              anchors.margins: Style.space(8)
              clip: true
              spacing: Style.space(5)
              boundsBehavior: Flickable.StopAtBounds
              model: root.lyricsLines
              currentIndex: root.currentLyricIndex
              highlightMoveDuration: Style.duration(220)
              preferredHighlightBegin: height * 0.35
              preferredHighlightEnd: height * 0.55
              highlightRangeMode: (root.lyricsSynced && !userScrolled && root.currentLyricIndex >= 0)
                ? ListView.ApplyRange
                : ListView.NoHighlightRange

              property bool userScrolled: false

              onModelChanged: {
                userScrolled = false
                contentY = 0
              }
              onMovementStarted: {
                userScrolled = true
                resumeAutoScrollTimer.restart()
              }

              WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                target: null
                onWheel: function(event) {
                  var delta = event.pixelDelta.y * Style.touchpadScrollFactor
                    || event.angleDelta.y / 120 * Style.space(22) * 3
                  if (delta === 0) { event.accepted = false; return }
                  var bottom = lyricsList.originY + Math.max(0, lyricsList.contentHeight - lyricsList.height)
                  var nextY = Math.max(lyricsList.originY, Math.min(bottom, lyricsList.contentY - delta))
                  if (nextY !== lyricsList.contentY) {
                    lyricsList.userScrolled = true
                    resumeAutoScrollTimer.restart()
                    lyricsList.contentY = nextY
                  }
                  event.accepted = true
                }
              }

              delegate: Item {
                id: lyricRow
                required property var modelData
                required property int index

                readonly property bool isSpacer: String(modelData.text || "") === ""
                readonly property bool isActive: root.lyricsSynced && index === root.currentLyricIndex
                readonly property bool isPast: root.lyricsSynced && root.currentLyricIndex >= 0 && index < root.currentLyricIndex
                readonly property bool canJump: root.lyricsSynced && !isSpacer && root.player !== null && root.player.canSeek && Number(modelData.timeSec) >= 0

                width: lyricsList.width
                height: isSpacer ? Style.space(8) : lyricText.implicitHeight + Style.space(2)

                Text {
                  id: lyricText
                  visible: !lyricRow.isSpacer
                  width: parent.width
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: String(lyricRow.modelData.text || "")
                  color: lyricRow.isActive ? Commons.Color.accent : root.contentForeground
                  opacity: lyricRow.isActive ? 1.0
                    : (lyricMouse.containsMouse && lyricRow.canJump ? 0.95
                    : (lyricRow.isPast ? 0.42 : (root.lyricsSynced ? 0.72 : 0.88)))
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: lyricRow.isActive
                  wrapMode: Text.WordWrap

                  Behavior on opacity {
                    NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
                  }
                }

                MouseArea {
                  id: lyricMouse
                  anchors.fill: parent
                  enabled: lyricRow.canJump
                  hoverEnabled: lyricRow.canJump
                  cursorShape: lyricRow.canJump ? Qt.PointingHandCursor : Qt.ArrowCursor
                  onClicked: {
                    if (lyricRow.canJump) {
                      lyricsList.userScrolled = false
                      root.player.position = Number(lyricRow.modelData.timeSec)
                      root.player.positionChanged()
                    }
                  }
                }
              }
            }
          }
        }

        Text {
          visible: !root.hasSession
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("empty.message")
          color: root.dimForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.bodySmall
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.WordWrap
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.hasSession ? strings.t("hint.playing") : strings.t("hint.idle")
          color: root.dimForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.caption
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.WordWrap
        }
      }
    }
  }

  Loader {
    id: miniLoader
    active: (root.miniOpen || root.miniKeepAlive) && root.bar !== null
    sourceComponent: Component {
      MiniPlayer {
        host: root
        anchorItem: iconButton
        i18n: strings
      }
    }
  }
}
