import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Model.js" as Model

// Floating, all-workspaces YouTube Music mini-player popout.
// Packed mode: compact album cover sleeve with a spinning vinyl disc that
// slides out while playing and tucks smoothly back inside when paused.
// Clicking the sleeve opens the full floating mini-player controls; clicking
// collapse (or the album art) packs it back into the sleeve.
PanelWindow {
  id: miniWindow

  property var host: null
  property Item anchorItem: null
  property var i18n: null

  readonly property var anchorWindow: anchorItem ? anchorItem.QsWindow.window : null
  readonly property var bar: host ? host.bar : null
  readonly property bool shown: !!host
    && host.miniOpen
    && !(host.miniHideOnFullscreen && host.underFullscreen)

  readonly property real screenW: width > 1 ? width : (screen ? screen.width : 1920)
  readonly property real screenH: height > 1 ? height : (screen ? screen.height : 1080)
  readonly property string barPos: bar ? String(bar.position || "top") : "top"
  readonly property real barThick: !bar ? 0
    : (typeof bar.barSizeFor === "function" && screen ? bar.barSizeFor(screen.name) : bar.barSize)
  readonly property int edgeMargin: Style.gapsOut

  // Start packed as the compact vinyl-in-sleeve widget; clicking opens the full card.
  property bool expanded: false
  property bool customPosition: false
  property real customX: 0
  property real customY: 0
  property bool miniLyricsExpanded: false
  property bool miniDraggingSeek: false
  property real miniLiveSeek: 0

  readonly property bool isPlaying: !!(host && host.playing)
  readonly property color fg: host ? host.contentForeground : Commons.Color.foreground
  readonly property color dimFg: host ? host.dimForeground : Qt.darker(fg, 1.45)
  readonly property string fontFam: host ? host.contentFontFamily : Style.font.family

  // Live PipeWire Brave audio stream for real per-app volume/mute control,
  // falling back cleanly to the default output sink when Brave has no active stream.
  readonly property var pwNodes: Pipewire.nodes ? Pipewire.nodes.values : []
  readonly property var braveAudioNode: Model.findBraveAudioNode(pwNodes)
  readonly property var defaultSink: Pipewire.defaultAudioSink
  readonly property var activeAudioNode: braveAudioNode || defaultSink
  readonly property bool hasVolumeControl: !!(activeAudioNode && activeAudioNode.audio)
  readonly property bool controllingBraveStream: braveAudioNode !== null
  readonly property real currentVolume: hasVolumeControl ? Math.max(0, Math.min(1, Number(activeAudioNode.audio.volume))) : 1
  readonly property bool currentMuted: hasVolumeControl ? !!activeAudioNode.audio.muted : false

  readonly property real currentPos: miniDraggingSeek
    ? miniLiveSeek
    : (host ? host.currentPosition : 0)
  readonly property int activeLyricIdx: (host && host.lyricsSynced)
    ? Model.activeLyricIndex(host.lyricsLines, currentPos)
    : -1
  readonly property string activeLyricText: {
    if (!host || !host.lyricsSynced || activeLyricIdx < 0 || activeLyricIdx >= host.lyricsLines.length) return ""
    return String(host.lyricsLines[activeLyricIdx].text || "")
  }

  // Collapsed sleeve + vinyl geometry (enlarges 1.5x immediately on hover; stays steady while dragging)
  property real hoverZoom: (shown && !expanded && (sleeveMouse.containsMouse || sleeveMouse.pressed)) ? 1.5 : 1.0
  Behavior on hoverZoom {
    NumberAnimation {
      duration: Style.duration(200)
      easing.type: Easing.Bezier
      easing.bezierCurve: Style.easeOut
    }
  }
  readonly property real sleeveSize: Math.round(Style.space(52) * hoverZoom)
  readonly property real discDiameter: Math.round(sleeveSize - Style.space(4))
  readonly property real maxDiscPeek: Math.round(discDiameter * 0.56)
  property real discOut: (shown && !expanded && isPlaying) ? 1 : 0
  Behavior on discOut {
    NumberAnimation {
      duration: Style.duration(260)
      easing.type: Easing.Bezier
      easing.bezierCurve: Style.easeOut
    }
  }
  readonly property real currentDiscPeek: Math.round(maxDiscPeek * discOut)

  readonly property real activeW: expanded ? miniCard.width : sleeveWidget.width
  readonly property real activeH: expanded ? miniCard.height : sleeveWidget.height

  readonly property var activeOrigin: {
    if (customPosition) {
      return Model.clampMiniOrigin(customX, customY, screenW, screenH, activeW, activeH, barPos, barThick, edgeMargin)
    }
    return Model.defaultMiniOrigin(host ? host.miniPosition : "bottom-right", screenW, screenH, activeW, activeH, barPos, barThick, edgeMargin)
  }

  readonly property Item activeMaskItem: expanded ? miniCard : sleeveWidget

  PwObjectTracker {
    objects: {
      var tracked = []
      if (miniWindow.braveAudioNode) tracked.push(miniWindow.braveAudioNode)
      if (miniWindow.defaultSink) tracked.push(miniWindow.defaultSink)
      return tracked
    }
  }

  function setVolumeLevel(nextVol) {
    if (!hasVolumeControl) return
    var clamped = Math.max(0, Math.min(1, Number(nextVol)))
    activeAudioNode.audio.muted = false
    activeAudioNode.audio.volume = clamped
  }

  function toggleMute() {
    if (!hasVolumeControl) return
    activeAudioNode.audio.muted = !activeAudioNode.audio.muted
  }

  screen: anchorWindow ? anchorWindow.screen : null
  visible: shown || miniCard.opacity > 0 || sleeveWidget.opacity > 0
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  WlrLayershell.namespace: "dxn-yt-music-mini"
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  mask: Region {
    item: miniWindow.shown ? miniWindow.activeMaskItem : null
  }

  // Crisp vector-style YouTube Music circular badge shown while loading / when no artwork exists.
  component YtMusicLogo: Item {
    id: logoRoot
    readonly property real badgeSize: Math.max(18, Math.round(Math.min(width, height) * 0.62))

    Rectangle {
      id: outerDisc
      anchors.centerIn: parent
      width: logoRoot.badgeSize
      height: width
      radius: width / 2
      color: "#FF0033"

      Rectangle {
        anchors.centerIn: parent
        width: Math.round(parent.width * 0.66)
        height: width
        radius: width / 2
        color: "transparent"
        border.width: Math.max(1, Math.round(parent.width * 0.055))
        border.color: "#FFFFFF"
      }

      Text {
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: Math.max(1, Math.round(parent.width * 0.03))
        textFormat: Text.PlainText
        text: "󰐊"
        color: "#FFFFFF"
        font.family: miniWindow.fontFam
        font.pixelSize: Math.max(10, Math.round(parent.width * 0.48))
      }
    }
  }

  // =========================================================================
  // 1. PACKED MODE: Album Cover Sleeve + Spinning Vinyl Disc
  // =========================================================================
  Item {
    id: sleeveWidget

    width: miniWindow.sleeveSize + miniWindow.currentDiscPeek
    height: miniWindow.sleeveSize
    x: miniWindow.activeOrigin.x
    y: miniWindow.activeOrigin.y

    property real showProgress: (miniWindow.shown && !miniWindow.expanded) ? 1 : 0
    Behavior on showProgress {
      id: sleeveShowAnim
      NumberAnimation {
        duration: Style.duration(sleeveShowAnim.targetValue > 0 ? 180 : 120)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    visible: showProgress > 0
    opacity: showProgress
    scale: 0.94 + 0.06 * showProgress
    transformOrigin: Item.Center

    // Vinyl disc tucked behind the sleeve; slides out and spins while playing.
    Rectangle {
      id: vinylDisc
      z: 1
      width: miniWindow.discDiameter
      height: miniWindow.discDiameter
      radius: width / 2
      x: Math.round((miniWindow.sleeveSize - width) / 2) + miniWindow.currentDiscPeek
      y: Math.round((miniWindow.sleeveSize - height) / 2)
      color: "#141418"
      border.width: 1
      border.color: Qt.rgba(1, 1, 1, 0.16)
      visible: miniWindow.discOut > 0.01

      // Subtle concentric vinyl grooves
      Rectangle {
        anchors.centerIn: parent
        width: Math.round(parent.width * 0.84)
        height: width
        radius: width / 2
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.09)
      }

      Rectangle {
        anchors.centerIn: parent
        width: Math.round(parent.width * 0.68)
        height: width
        radius: width / 2
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.08)
      }

      Rectangle {
        anchors.centerIn: parent
        width: Math.round(parent.width * 0.54)
        height: width
        radius: width / 2
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.07)
      }

      // Asymmetric vinyl specular sheen streaks so the rotation reads cleanly
      Rectangle {
        width: Math.max(2, Math.round(parent.width * 0.07))
        height: Math.round(parent.height * 0.24)
        radius: width / 2
        color: Qt.rgba(1, 1, 1, 0.22)
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(parent.height * 0.08)
      }

      Rectangle {
        width: Math.max(2, Math.round(parent.width * 0.05))
        height: Math.round(parent.height * 0.16)
        radius: width / 2
        color: Qt.rgba(1, 1, 1, 0.14)
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(parent.height * 0.76)
      }

      // Theme-accented vinyl center label
      Rectangle {
        anchors.centerIn: parent
        width: Math.max(14, Math.round(parent.width * 0.36))
        height: width
        radius: width / 2
        color: Commons.Color.accent
        border.width: 1
        border.color: Qt.rgba(0, 0, 0, 0.35)

        // Subtle marker dot on the label so spin is crisp even on slow glance
        Rectangle {
          width: Math.max(2, Math.round(parent.width * 0.18))
          height: width
          radius: width / 2
          color: Qt.rgba(1, 1, 1, 0.65)
          anchors.horizontalCenter: parent.horizontalCenter
          y: Math.max(2, Math.round(parent.height * 0.14))
        }

        // Spindle hole
        Rectangle {
          anchors.centerIn: parent
          width: Math.max(4, Math.round(parent.width * 0.28))
          height: width
          radius: width / 2
          color: "#101014"
        }
      }

      // Smooth 33-RPM-style continuous spin while playing; holds its exact angle
      // while slipping back inside the sleeve on pause (zero idle animation).
      NumberAnimation {
        id: discSpin
        target: vinylDisc
        property: "rotation"
        running: miniWindow.shown
          && !miniWindow.expanded
          && !Style.reduceMotion
          && miniWindow.isPlaying
        from: 0
        to: 360
        duration: 5200
        loops: Animation.Infinite
        easing.type: Easing.Linear
      }
    }

    // Front album cover sleeve (sits above the disc so the disc slides out from behind)
    Ui.BorderSurface {
      id: albumSleeve
      z: 2
      x: 0
      y: 0
      width: miniWindow.sleeveSize
      height: miniWindow.sleeveSize
      radius: Style.cornerRadius
      color: Commons.Color.popups.background
      borderSpec: Border.controlSpec(
        sleeveMouse.containsMouse ? "hover-cursor" : "normal",
        miniWindow.isPlaying ? Commons.Color.accent : miniWindow.fg,
        Commons.Color.accent
      )
      clip: true

      // Fixed decode bound (sized for 1.5x hover zoom) so zooming/dragging scales on GPU
      // without triggering async image re-decodes or flashing the placeholder logo.
      Item {
        anchors.fill: parent
        anchors.margins: Style.space(2)
        clip: true

        Image {
          id: sleeveArt
          anchors.fill: parent
          source: miniWindow.visible && miniWindow.host && miniWindow.host.artUrl !== ""
            ? miniWindow.host.artUrl
            : ""
          sourceSize.width: 180
          sourceSize.height: 180
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          cache: true
          smooth: true
          visible: String(source) !== "" && status === Image.Ready
        }
      }

      YtMusicLogo {
        anchors.fill: parent
        visible: !sleeveArt.visible
      }

      // Subtle right-edge sleeve crease highlight for tactile depth
      Rectangle {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.margins: Style.space(2)
        width: 1
        color: Qt.rgba(1, 1, 1, 0.14)
      }
    }

    MouseArea {
      id: sleeveMouse
      z: 3
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
      cursorShape: pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor

      property real startMouseX: 0
      property real startMouseY: 0
      property real startCardX: 0
      property real startCardY: 0
      property bool moved: false

      onPressed: function(mouse) {
        if (mouse.button !== Qt.LeftButton) return
        var pt = mapToItem(sleeveWidget.parent, mouse.x, mouse.y)
        startMouseX = pt.x
        startMouseY = pt.y
        startCardX = sleeveWidget.x
        startCardY = sleeveWidget.y
        moved = false
      }
      onPositionChanged: function(mouse) {
        if (!(mouse.buttons & Qt.LeftButton)) return
        var pt = mapToItem(sleeveWidget.parent, mouse.x, mouse.y)
        var dx = pt.x - startMouseX
        var dy = pt.y - startMouseY
        if (!moved && (Math.abs(dx) > 4 || Math.abs(dy) > 4)) moved = true
        if (moved) {
          miniWindow.customPosition = true
          miniWindow.customX = startCardX + dx
          miniWindow.customY = startCardY + dy
        }
      }
      onClicked: function(mouse) {
        if (mouse.button === Qt.MiddleButton) {
          if (miniWindow.host && miniWindow.host.player) miniWindow.host.togglePlayback()
        } else if (mouse.button === Qt.RightButton) {
          if (miniWindow.host) miniWindow.host.closeMini()
        } else if (mouse.button === Qt.LeftButton && !moved) {
          miniWindow.expanded = true
        }
      }
    }

    Ui.PanelToolTip {
      visible: sleeveMouse.containsMouse && !sleeveMouse.pressed
      text: {
        var head = miniWindow.host && miniWindow.host.hasSession
          ? Model.safeText(
              miniWindow.host.trackTitle + (miniWindow.host.artistName ? " — " + miniWindow.host.artistName : ""),
              false
            )
          : (miniWindow.i18n ? miniWindow.i18n.t("title") : "")
        var hint = miniWindow.i18n ? miniWindow.i18n.t("mini.expandHint") : ""
        return head && hint ? (head + "\n" + hint) : (head || hint)
      }
      fontFamily: miniWindow.fontFam
    }
  }

  // =========================================================================
  // 2. EXPANDED MODE: Full Floating Mini-Player Card
  // =========================================================================
  Ui.BorderSurface {
    id: miniCard

    width: Style.space(304)
    height: Math.round(cardContent.implicitHeight + contentTopInset + contentBottomInset)
    x: miniWindow.activeOrigin.x
    y: miniWindow.activeOrigin.y

    color: Commons.Color.popups.background
    borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
    padding: Style.space(12)
    radius: Style.cornerRadius

    property real showProgress: (miniWindow.shown && miniWindow.expanded) ? 1 : 0
    Behavior on showProgress {
      id: showAnim
      NumberAnimation {
        duration: Style.duration(showAnim.targetValue > 0 ? 180 : 120)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    visible: showProgress > 0
    opacity: showProgress
    scale: 0.96 + 0.04 * showProgress
    transformOrigin: (miniWindow.host && String(miniWindow.host.miniPosition).indexOf("top") !== -1)
      ? Item.Top
      : Item.Bottom

    Behavior on height {
      NumberAnimation {
        duration: Style.duration(180)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    Column {
      id: cardContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.leftMargin: miniCard.contentLeftInset
      anchors.rightMargin: miniCard.contentRightInset
      anchors.topMargin: miniCard.contentTopInset
      spacing: Style.space(8)
      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true

      // Compact draggable header bar
      RowLayout {
        id: headerRow
        width: parent.width
        spacing: Style.space(6)

        Item {
          Layout.fillWidth: true
          implicitHeight: Style.space(22)

          Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            Text {
              textFormat: Text.PlainText
              text: "󰗃"
              color: miniWindow.isPlaying ? Commons.Color.accent : miniWindow.dimFg
              font.family: miniWindow.fontFam
              font.pixelSize: Style.font.body
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              textFormat: Text.PlainText
              text: !miniWindow.host || !miniWindow.i18n ? ""
                : (miniWindow.isPlaying ? miniWindow.i18n.t("mini.playing")
                : (miniWindow.host.player ? miniWindow.i18n.t("mini.paused")
                : miniWindow.i18n.t("title")))
              color: miniWindow.isPlaying ? Commons.Color.accent : miniWindow.dimFg
              font.family: miniWindow.fontFam
              font.pixelSize: Style.font.caption
              font.bold: miniWindow.isPlaying
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          MouseArea {
            id: dragArea
            anchors.fill: parent
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property real startMouseX: 0
            property real startMouseY: 0
            property real startCardX: 0
            property real startCardY: 0

            onPressed: function(mouse) {
              var pt = mapToItem(miniCard.parent, mouse.x, mouse.y)
              startMouseX = pt.x
              startMouseY = pt.y
              startCardX = miniCard.x
              startCardY = miniCard.y
            }
            onPositionChanged: function(mouse) {
              if (!pressed) return
              var pt = mapToItem(miniCard.parent, mouse.x, mouse.y)
              miniWindow.customPosition = true
              miniWindow.customX = startCardX + (pt.x - startMouseX)
              miniWindow.customY = startCardY + (pt.y - startMouseY)
            }
            onDoubleClicked: {
              miniWindow.customPosition = false
            }
          }
        }

        Ui.PanelActionButton {
          visible: !!(miniWindow.host && miniWindow.host.hasLyrics)
          iconText: "󰝚"
          tooltipText: !miniWindow.i18n ? "" : (miniWindow.miniLyricsExpanded ? miniWindow.i18n.t("lyrics.hide") : miniWindow.i18n.t("lyrics.show"))
          foreground: miniWindow.miniLyricsExpanded ? Commons.Color.accent : miniWindow.dimFg
          hoverColor: Commons.Color.accent
          outlined: miniWindow.miniLyricsExpanded
          fontFamily: miniWindow.fontFam
          size: Style.space(22)
          onClicked: miniWindow.miniLyricsExpanded = !miniWindow.miniLyricsExpanded
        }

        Ui.PanelActionButton {
          iconText: "󰖟"
          tooltipText: !miniWindow.i18n ? ""
            : ((miniWindow.host && miniWindow.host.hasYtMusicWindowOpen)
              ? miniWindow.i18n.t("button.focus")
              : miniWindow.i18n.t("button.open"))
          foreground: miniWindow.dimFg
          hoverColor: Commons.Color.accent
          fontFamily: miniWindow.fontFam
          size: Style.space(22)
          onClicked: if (miniWindow.host) miniWindow.host.focusBraveWorkspace()
        }

        Ui.PanelActionButton {
          iconText: "󰅀"
          tooltipText: miniWindow.i18n ? miniWindow.i18n.t("mini.collapse") : ""
          foreground: miniWindow.dimFg
          hoverColor: Commons.Color.accent
          fontFamily: miniWindow.fontFam
          size: Style.space(22)
          onClicked: miniWindow.expanded = false
        }

        Ui.PanelActionButton {
          iconText: "󰅖"
          tooltipText: miniWindow.i18n ? miniWindow.i18n.t("mini.close") : ""
          foreground: miniWindow.dimFg
          hoverColor: Commons.Color.urgent
          fontFamily: miniWindow.fontFam
          size: Style.space(22)
          onClicked: if (miniWindow.host) miniWindow.host.closeMini()
        }
      }

      // Track artwork (click to pack back into vinyl sleeve) + metadata + live lyric teaser
      Row {
        visible: !!(miniWindow.host && miniWindow.host.hasSession)
        width: parent.width
        spacing: Style.space(10)

        Ui.BorderSurface {
          id: miniCover
          width: Style.space(52)
          height: width
          radius: Style.cornerRadius
          color: Style.normalFillFor(miniWindow.fg, Commons.Color.accent)
          borderSpec: Border.controlSpec("normal", miniWindow.fg, Commons.Color.accent)

          Item {
            anchors.fill: parent
            anchors.margins: Style.space(2)
            clip: true

            Image {
              id: miniArt
              anchors.fill: parent
              source: miniWindow.visible && miniWindow.host && miniWindow.host.artUrl !== ""
                ? miniWindow.host.artUrl
                : ""
              sourceSize.width: 180
              sourceSize.height: 180
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              cache: true
              smooth: true
              visible: String(source) !== "" && status === Image.Ready
            }
          }

          YtMusicLogo {
            anchors.fill: parent
            visible: !miniArt.visible
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: miniWindow.expanded = false
          }
        }

        Column {
          width: parent.width - miniCover.width - parent.spacing
          anchors.verticalCenter: miniCover.verticalCenter
          spacing: Style.space(2)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: miniWindow.host ? (miniWindow.host.trackTitle || (miniWindow.i18n ? miniWindow.i18n.t("title") : "")) : ""
            color: miniWindow.fg
            font.family: miniWindow.fontFam
            font.pixelSize: Style.font.bodySmall
            font.bold: true
            elide: Text.ElideRight
            maximumLineCount: 1
          }

          Text {
            visible: text !== ""
            width: parent.width
            textFormat: Text.PlainText
            text: miniWindow.host ? miniWindow.host.artistName : ""
            color: miniWindow.dimFg
            font.family: miniWindow.fontFam
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            maximumLineCount: 1
          }

          Text {
            visible: !miniWindow.miniLyricsExpanded && miniWindow.activeLyricText !== ""
            width: parent.width
            textFormat: Text.PlainText
            text: miniWindow.activeLyricText
            color: Commons.Color.accent
            opacity: 0.9
            font.family: miniWindow.fontFam
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            maximumLineCount: 1

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: miniWindow.miniLyricsExpanded = true
            }
          }
        }
      }

      // Progress seek bar + elapsed/total time
      Column {
        visible: !!(miniWindow.host && miniWindow.host.player !== null)
        width: parent.width
        spacing: Style.space(1)

        Ui.PanelSlider {
          id: miniSeek
          width: parent.width
          bar: miniWindow.bar
          minimum: 0
          maximum: (miniWindow.host && miniWindow.host.player && miniWindow.host.player.length > 0)
            ? miniWindow.host.player.length
            : 1
          value: (miniWindow.host && miniWindow.host.player) ? miniWindow.host.player.position : 0
          step: 5
          enabled: !!(miniWindow.host && miniWindow.host.player && miniWindow.host.player.canSeek && miniWindow.host.player.length > 0)
          opacity: enabled ? 1 : 0.45
          trackHeight: Math.max(3, Style.space(3))
          knobSize: Style.space(9)
          onDraggingChanged: miniWindow.miniDraggingSeek = dragging
          onLiveValueChanged: miniWindow.miniLiveSeek = liveValue
          onReleased: function(nextPosition) {
            if (miniWindow.host && miniWindow.host.player && miniWindow.host.player.canSeek && miniWindow.host.player.length > 0) {
              miniWindow.host.player.position = nextPosition
              miniWindow.host.player.positionChanged()
            }
          }
        }

        RowLayout {
          width: parent.width

          Text {
            textFormat: Text.PlainText
            text: Model.formatTime(miniWindow.currentPos)
            color: miniWindow.dimFg
            font.family: miniWindow.fontFam
            font.pixelSize: Style.font.caption
          }

          Item { Layout.fillWidth: true }

          Text {
            textFormat: Text.PlainText
            text: Model.formatTime(miniWindow.host && miniWindow.host.player ? miniWindow.host.player.length : 0)
            color: miniWindow.dimFg
            font.family: miniWindow.fontFam
            font.pixelSize: Style.font.caption
          }
        }
      }

      // Transport controls + Brave PipeWire volume slider
      RowLayout {
        visible: !!(miniWindow.host && miniWindow.host.hasSession)
        width: parent.width
        spacing: Style.space(6)
        LayoutMirroring.enabled: false
        LayoutMirroring.childrenInherit: true

        Row {
          spacing: Style.space(6)

          Ui.PanelActionButton {
            iconText: "󰒮"
            tooltipText: miniWindow.i18n ? miniWindow.i18n.t("action.previous") : ""
            foreground: miniWindow.fg
            hoverColor: Commons.Color.accent
            fontFamily: miniWindow.fontFam
            size: Style.space(28)
            enabled: !!(miniWindow.host && miniWindow.host.player && miniWindow.host.player.canGoPrevious)
            onClicked: if (miniWindow.host) miniWindow.host.previousTrack()
          }

          Ui.PanelActionButton {
            iconText: miniWindow.isPlaying ? "󰏤" : "󰐊"
            tooltipText: !miniWindow.i18n ? ""
              : (miniWindow.isPlaying
                ? miniWindow.i18n.t("action.pause")
                : miniWindow.i18n.t("action.play"))
            foreground: Commons.Color.accent
            hoverColor: Commons.Color.accent
            fontFamily: miniWindow.fontFam
            fontSize: Style.font.iconLarge
            size: Style.space(32)
            enabled: !!(miniWindow.host && miniWindow.host.player)
            onClicked: if (miniWindow.host) miniWindow.host.togglePlayback()
          }

          Ui.PanelActionButton {
            iconText: "󰒭"
            tooltipText: miniWindow.i18n ? miniWindow.i18n.t("action.next") : ""
            foreground: miniWindow.fg
            hoverColor: Commons.Color.accent
            fontFamily: miniWindow.fontFam
            size: Style.space(28)
            enabled: !!(miniWindow.host && miniWindow.host.player && miniWindow.host.player.canGoNext)
            onClicked: if (miniWindow.host) miniWindow.host.nextTrack()
          }
        }

        Item { Layout.fillWidth: true }

        Row {
          visible: miniWindow.hasVolumeControl
          spacing: Style.space(4)

          Ui.PanelActionButton {
            iconText: Model.volumeIcon(miniWindow.currentVolume, miniWindow.currentMuted)
            tooltipText: !miniWindow.i18n ? ""
              : ((miniWindow.controllingBraveStream
                ? miniWindow.i18n.t("mini.volumeBrave")
                : miniWindow.i18n.t("mini.volumeSystem"))
                + " (" + Math.round(miniWindow.currentVolume * 100) + "%)")
            foreground: miniWindow.currentMuted ? miniWindow.dimFg : miniWindow.fg
            hoverColor: Commons.Color.accent
            fontFamily: miniWindow.fontFam
            size: Style.space(24)
            onClicked: miniWindow.toggleMute()
          }

          Ui.PanelSlider {
            width: Style.space(76)
            anchors.verticalCenter: parent.verticalCenter
            bar: miniWindow.bar
            minimum: 0
            maximum: 1
            step: 0.05
            value: miniWindow.currentMuted ? 0 : miniWindow.currentVolume
            trackHeight: Math.max(3, Style.space(3))
            knobSize: Style.space(9)
            onMoved: function(nextVol) { miniWindow.setVolumeLevel(nextVol) }
            onReleased: function(nextVol) { miniWindow.setVolumeLevel(nextVol) }
            onRightClicked: miniWindow.toggleMute()
          }
        }
      }

      // Expandable synced / plain lyrics drawer inside mini-player
      Column {
        visible: !!(miniWindow.host && miniWindow.host.hasLyrics && miniWindow.miniLyricsExpanded)
        width: parent.width
        spacing: Style.space(6)

        Ui.PanelSeparator {
          width: parent.width
          foreground: miniWindow.fg
        }

        Ui.BorderSurface {
          width: parent.width
          height: Math.min(Style.space(132), Math.max(Style.space(44), miniLyricsList.contentHeight + Style.space(12)))
          radius: Style.cornerRadius
          color: Style.normalFillFor(miniWindow.fg, Commons.Color.accent)
          borderSpec: Border.controlSpec("normal", miniWindow.fg, Commons.Color.accent)
          clip: true

          Timer {
            id: miniResumeScrollTimer
            interval: 4000
            onTriggered: miniLyricsList.userScrolled = false
          }

          ListView {
            id: miniLyricsList
            anchors.fill: parent
            anchors.margins: Style.space(6)
            clip: true
            spacing: Style.space(4)
            boundsBehavior: Flickable.StopAtBounds
            model: miniWindow.host ? miniWindow.host.lyricsLines : []
            currentIndex: miniWindow.activeLyricIdx
            highlightMoveDuration: Style.duration(220)
            preferredHighlightBegin: height * 0.35
            preferredHighlightEnd: height * 0.55
            highlightRangeMode: (miniWindow.host && miniWindow.host.lyricsSynced && !userScrolled && miniWindow.activeLyricIdx >= 0)
              ? ListView.ApplyRange
              : ListView.NoHighlightRange

            property bool userScrolled: false

            onModelChanged: {
              userScrolled = false
              contentY = 0
            }
            onMovementStarted: {
              userScrolled = true
              miniResumeScrollTimer.restart()
            }

            WheelHandler {
              acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
              target: null
              onWheel: function(event) {
                var delta = event.pixelDelta.y * Style.touchpadScrollFactor
                  || event.angleDelta.y / 120 * Style.space(20) * 3
                if (delta === 0) { event.accepted = false; return }
                var bottom = miniLyricsList.originY + Math.max(0, miniLyricsList.contentHeight - miniLyricsList.height)
                var nextY = Math.max(miniLyricsList.originY, Math.min(bottom, miniLyricsList.contentY - delta))
                if (nextY !== miniLyricsList.contentY) {
                  miniLyricsList.userScrolled = true
                  miniResumeScrollTimer.restart()
                  miniLyricsList.contentY = nextY
                }
                event.accepted = true
              }
            }

            delegate: Item {
              id: miniLyricRow
              required property var modelData
              required property int index

              readonly property bool isSpacer: String(modelData.text || "") === ""
              readonly property bool isActive: !!(miniWindow.host && miniWindow.host.lyricsSynced && index === miniWindow.activeLyricIdx)
              readonly property bool isPast: !!(miniWindow.host && miniWindow.host.lyricsSynced && miniWindow.activeLyricIdx >= 0 && index < miniWindow.activeLyricIdx)
              readonly property bool canJump: !!(miniWindow.host && miniWindow.host.lyricsSynced && !isSpacer && miniWindow.host.player && miniWindow.host.player.canSeek && Number(modelData.timeSec) >= 0)

              width: miniLyricsList.width
              height: isSpacer ? Style.space(6) : miniLyricText.implicitHeight + Style.space(2)

              Text {
                id: miniLyricText
                visible: !miniLyricRow.isSpacer
                width: parent.width
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: String(miniLyricRow.modelData.text || "")
                color: miniLyricRow.isActive ? Commons.Color.accent : miniWindow.fg
                opacity: miniLyricRow.isActive ? 1.0
                  : (miniLyricMouse.containsMouse && miniLyricRow.canJump ? 0.95
                  : (miniLyricRow.isPast ? 0.42 : (miniWindow.host && miniWindow.host.lyricsSynced ? 0.72 : 0.88)))
                font.family: miniWindow.fontFam
                font.pixelSize: Style.font.caption
                font.bold: miniLyricRow.isActive
                wrapMode: Text.WordWrap

                Behavior on opacity {
                  NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
                }
              }

              MouseArea {
                id: miniLyricMouse
                anchors.fill: parent
                enabled: miniLyricRow.canJump
                hoverEnabled: miniLyricRow.canJump
                cursorShape: miniLyricRow.canJump ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                  if (miniLyricRow.canJump) {
                    miniLyricsList.userScrolled = false
                    miniWindow.host.player.position = Number(miniLyricRow.modelData.timeSec)
                    miniWindow.host.player.positionChanged()
                  }
                }
              }
            }
          }
        }
      }

      // Idle prompt if opened with no YouTube Music tab active yet
      RowLayout {
        visible: !(miniWindow.host && miniWindow.host.hasSession)
        width: parent.width
        spacing: Style.space(8)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: miniWindow.i18n ? miniWindow.i18n.t("mini.idle") : ""
          color: miniWindow.dimFg
          font.family: miniWindow.fontFam
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        Ui.Button {
          text: miniWindow.i18n ? miniWindow.i18n.t("button.open") : ""
          foreground: miniWindow.fg
          onClicked: if (miniWindow.host) miniWindow.host.openInBrave(true, false)
        }
      }
    }
  }
}
