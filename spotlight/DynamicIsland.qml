import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire

Item {
    id: root

    property bool enabled: true
    property bool expanded: false
    property var targetScreen: null
    property var activeTimers: []
    property bool recording: false
    property bool recordingPaused: false
    property int recordingElapsed: 0
    property int brightness: -1

    signal requestTimersRefresh()
    signal cancelTimerRequested(int pid)
    signal stopRecordRequested()
    signal pauseRecordRequested()
    signal focusMedia(string identity, string title)

    property var audibleApps: null
    property int localRecSeconds: 0

    function formatRecTime(secs): string {
        const s = Math.max(0, secs);
        const mins = Math.floor(s / 60);
        const rem = s % 60;
        const hrs = Math.floor(mins / 60);
        const mm = String(mins % 60).padStart(2, "0");
        const ss = String(rem).padStart(2, "0");
        return hrs > 0 ? (hrs + ":" + mm + ":" + ss) : (mm + ":" + ss);
    }

    onRecordingChanged: {
        localRecSeconds = recording ? Math.max(0, recordingElapsed) : 0;
    }

    onRecordingPausedChanged: {
        if (recording)
            localRecSeconds = Math.max(0, recordingElapsed);
    }

    onRecordingElapsedChanged: {
        if (recording && (recordingPaused || Math.abs(recordingElapsed - localRecSeconds) >= 2))
            localRecSeconds = Math.max(0, recordingElapsed);
    }

    Timer {
        id: recTick
        interval: 1000
        repeat: true
        running: root.recording && !root.recordingPaused
        onTriggered: root.localRecSeconds += 1
    }

    function isAudible(candidate): bool {
        if (audibleApps === null || audibleApps === undefined)
            return true;
        const names = [candidate.identity, candidate.desktopEntry].map(n => (n || "").toLowerCase()).filter(n => n.length >= 3);
        if (names.length === 0)
            return true;
        return audibleApps.some(app => {
            const stream = app.toLowerCase();
            return names.some(name => stream.includes(name) || (stream.length >= 3 && name.includes(stream)));
        });
    }

    property MprisPlayer lastPlayingPlayer: null
    property MprisPlayer latestPlayer: null

    Repeater {
        model: Mpris.players

        delegate: Item {
            required property var modelData

            Connections {
                target: modelData

                function onPlaybackStateChanged(): void {
                    if (modelData.playbackState === MprisPlaybackState.Playing)
                        root.latestPlayer = modelData;
                }
            }
        }
    }

    readonly property MprisPlayer playingPlayer: {
        const players = Mpris.players.values;
        if (!players)
            return null;
        if (latestPlayer && latestPlayer.playbackState === MprisPlaybackState.Playing && isAudible(latestPlayer) && players.some(p => p === latestPlayer))
            return latestPlayer;
        for (let i = 0; i < players.length; i++) {
            if (players[i].playbackState === MprisPlaybackState.Playing && isAudible(players[i]))
                return players[i];
        }
        return null;
    }

    onPlayingPlayerChanged: {
        if (playingPlayer)
            lastPlayingPlayer = playingPlayer;
    }

    readonly property MprisPlayer player: {
        const players = Mpris.players.values;
        if (!players || players.length === 0)
            return null;
        if (playingPlayer)
            return playingPlayer;
        for (let i = 0; i < players.length; i++) {
            if (players[i] === lastPlayingPlayer)
                return lastPlayingPlayer;
        }
        return players[0];
    }

    readonly property bool hasMedia: !!(player && (player.trackTitle || player.identity))
    readonly property bool isPlaying: !!(player && player.playbackState === MprisPlaybackState.Playing && isAudible(player))
    readonly property bool hasTimer: activeTimers && activeTimers.length > 0
    readonly property bool hasActivity: root.recording || root.hasTimer || root.hasMedia || root.osdActive

    readonly property PwNode audioSink: Pipewire.defaultAudioSink
    readonly property PwNode audioSource: Pipewire.defaultAudioSource
    readonly property real volume: audioSink?.audio?.volume ?? 0.0
    readonly property bool muted: !!audioSink?.audio?.muted
    readonly property bool micMuted: !!audioSource?.audio?.muted

    property bool osdActive: false
    property string osdKind: "volume"
    property bool _firstVolEvent: true
    property bool _firstMicEvent: true
    property bool _firstBrightEvent: true
    property real eqPhase: 0.0

    function openExpanded(): void {
        requestTimersRefresh();
        expanded = !expanded;
    }

    onVolumeChanged: {
        if (_firstVolEvent) {
            _firstVolEvent = false;
            return;
        }
        osdKind = "volume";
        osdActive = true;
        osdHideTimer.restart();
    }

    onMutedChanged: {
        if (!_firstVolEvent) {
            osdKind = "volume";
            osdActive = true;
            osdHideTimer.restart();
        }
    }

    onMicMutedChanged: {
        if (_firstMicEvent) {
            _firstMicEvent = false;
            return;
        }
        osdKind = "mic";
        osdActive = true;
        osdHideTimer.restart();
    }

    onBrightnessChanged: {
        if (brightness < 0)
            return;
        if (_firstBrightEvent) {
            _firstBrightEvent = false;
            return;
        }
        osdKind = "brightness";
        osdActive = true;
        osdHideTimer.restart();
    }

    PwObjectTracker {
        objects: [root.audioSink, root.audioSource].filter(n => !!n)
    }

    Timer {
        id: osdHideTimer
        interval: 1650
        onTriggered: root.osdActive = false
    }

    Timer {
        id: eqTick
        interval: 120
        repeat: true
        running: root.enabled && (root.isPlaying || root.hasTimer)
        onTriggered: {
            root.eqPhase = (root.eqPhase + 0.55) % 6.283;
            if (root.hasTimer && Math.round(root.eqPhase * 10) % 8 === 0)
                root.requestTimersRefresh();
        }
    }

    PanelWindow {
        id: islandWin
        screen: root.targetScreen || Quickshell.screens[0]
        visible: root.enabled && (root.hasActivity || root.expanded)
        color: "transparent"

        WlrLayershell.namespace: "island"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: root.expanded ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        anchors.top: true
        margins.top: 4
        implicitWidth: 440
        implicitHeight: 280

        mask: Region {
            item: pill
        }

        HyprlandFocusGrab {
            active: root.expanded
            windows: [islandWin]
            onCleared: root.expanded = false
        }

        Item {
            anchors.fill: parent
            focus: true

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape && root.expanded) {
                    root.expanded = false;
                    event.accepted = true;
                }
            }

            Rectangle {
                id: pill
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.expanded
                    ? 416
                    : (root.osdActive ? 260 : (root.recording ? 256 : (root.hasTimer || root.hasMedia ? 290 : 210)))
                height: root.expanded ? Math.max(76, expandedCol.implicitHeight + 28) : 28
                radius: root.expanded ? 22 : 14
                clip: true
                color: "#D8121216"
                border.width: 1
                border.color: root.recording
                    ? (root.recordingPaused ? "#66FF9F0A" : "#66FF453A")
                    : (root.expanded ? "#42FFFFFF" : "#2EFFFFFF")

                Behavior on width {
                    NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
                }
                Behavior on height {
                    NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
                }
                Behavior on radius {
                    NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
                }

                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.topMargin: 1
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    height: 1
                    color: "#22FFFFFF"
                }

                MouseArea {
                    anchors.fill: parent
                    z: 0
                    enabled: !root.expanded
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.requestTimersRefresh();
                        root.expanded = true;
                    }
                }

                // COMPACT MODE (28px pill)
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 8
                    visible: !root.expanded
                    z: 2

                    // Left icon / art / REC dot
                    Rectangle {
                        Layout.preferredWidth: 20
                        Layout.preferredHeight: 20
                        radius: 6
                        clip: true
                        color: root.osdActive
                            ? (root.osdKind === "brightness"
                                ? "#26FF9F0A"
                                : (root.osdKind === "mic" ? (root.micMuted ? "#26FF453A" : "#2630D158") : "#260A84FF"))
                            : (root.recording ? (root.recordingPaused ? "#30FF9F0A" : "#30FF453A") : "#22FFFFFF")

                        Image {
                            anchors.fill: parent
                            visible: !root.osdActive && !root.recording && !root.hasTimer && root.hasMedia && !!(root.player && root.player.trackArtUrl)
                            source: (!root.osdActive && !root.recording && !root.hasTimer && root.hasMedia && root.player && root.player.trackArtUrl) ? root.player.trackArtUrl : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            visible: !root.osdActive && root.recording
                            width: 8
                            height: 8
                            radius: 4
                            color: root.recordingPaused ? "#FF9F0A" : "#FF453A"
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: root.osdActive || (!root.recording && (root.hasTimer || !(root.hasMedia && root.player && root.player.trackArtUrl)))
                            text: root.osdActive
                                ? (root.osdKind === "brightness"
                                    ? "☀️"
                                    : (root.osdKind === "mic" ? (root.micMuted ? "🔇" : "🎤") : (root.muted ? "🔇" : "🔊")))
                                : (root.hasTimer ? "⏱" : "🎵")
                            font.pixelSize: 11
                        }
                    }

                    // Center label OR OSD bar
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        RowLayout {
                            anchors.fill: parent
                            spacing: 8
                            visible: root.osdActive

                            Text {
                                text: root.osdKind === "brightness"
                                    ? (Math.max(0, root.brightness) + "%")
                                    : (root.osdKind === "mic"
                                        ? (root.micMuted ? "Mic Off" : "Mic On")
                                        : (root.muted ? "Muted" : Math.round(root.volume * 100) + "%"))
                                font.family: "Inter"
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: "#F5F5F7"
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 5
                                radius: 3
                                color: "#28FFFFFF"

                                Rectangle {
                                    width: parent.width * (
                                        root.osdKind === "brightness"
                                            ? Math.min(1.0, Math.max(0, root.brightness) / 100.0)
                                            : (root.osdKind === "mic"
                                                ? (root.micMuted ? 0 : 1.0)
                                                : (root.muted ? 0 : Math.min(1.0, root.volume)))
                                    )
                                    height: parent.height
                                    radius: 3
                                    color: root.osdKind === "brightness"
                                        ? "#FFFF9F0A"
                                        : (root.osdKind === "mic"
                                            ? (root.micMuted ? "#FF6961" : "#FF30D158")
                                            : (root.muted ? "#FF6961" : "#FF0A84FF"))
                                }
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            visible: !root.osdActive
                            text: {
                                if (root.recording)
                                    return (root.recordingPaused ? "PAUSED " : "REC ") + root.formatRecTime(root.localRecSeconds);
                                if (root.hasTimer)
                                    return root.activeTimers[0].formatted + " • " + root.activeTimers[0].label;
                                if (root.hasMedia)
                                    return root.player.trackTitle || root.player.identity;
                                return "";
                            }
                            font.family: "Inter"
                            font.pixelSize: 12
                            font.weight: root.recording ? Font.DemiBold : Font.Medium
                            color: root.recording ? (root.recordingPaused ? "#FFFF9F0A" : "#FFFF6961") : "#F5F5F7"
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }

                    // Compact Recording Pause & Stop buttons
                    Row {
                        spacing: 4
                        visible: !root.osdActive && root.recording
                        Layout.alignment: Qt.AlignVCenter

                        Rectangle {
                            width: 22
                            height: 22
                            radius: 11
                            color: cmpPauseHov.containsMouse ? "#38FFFFFF" : "#22FFFFFF"
                            Text {
                                anchors.centerIn: parent
                                text: root.recordingPaused ? "󰐊" : "󰏤"
                                font { family: "JetBrainsMono Nerd Font"; pixelSize: 12 }
                                color: "#F5F5F7"
                            }
                            MouseArea {
                                id: cmpPauseHov
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.pauseRecordRequested()
                            }
                            ToolTip.visible: cmpPauseHov.containsMouse
                            ToolTip.text: root.recordingPaused ? "Resume Recording" : "Pause Recording"
                        }

                        Rectangle {
                            width: 22
                            height: 22
                            radius: 11
                            color: cmpStopHov.containsMouse ? "#FFFF453A" : "#CCFF453A"
                            Text {
                                anchors.centerIn: parent
                                text: "󰓛"
                                font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
                                color: "#FFFFFF"
                            }
                            MouseArea {
                                id: cmpStopHov
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.stopRecordRequested()
                            }
                            ToolTip.visible: cmpStopHov.containsMouse
                            ToolTip.text: "Stop Recording"
                        }
                    }

                    // Compact Timer Cancel button
                    Rectangle {
                        visible: !root.osdActive && !root.recording && root.hasTimer
                        width: 22
                        height: 22
                        radius: 11
                        color: cmpTmrCancel.containsMouse ? "#45FF453A" : "#22FFFFFF"
                        Layout.alignment: Qt.AlignVCenter

                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            font.pixelSize: 10
                            color: "#F5F5F7"
                        }

                        MouseArea {
                            id: cmpTmrCancel
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.cancelTimerRequested(root.activeTimers[0].pid)
                        }
                        ToolTip.visible: cmpTmrCancel.containsMouse
                        ToolTip.text: "Cancel Timer"
                    }

                    // Right animated equalizer for Media
                    Row {
                        spacing: 2
                        Layout.alignment: Qt.AlignVCenter
                        visible: !root.osdActive && !root.recording && !root.hasTimer && root.hasMedia

                        Repeater {
                            model: 4
                            delegate: Rectangle {
                                required property int index
                                width: 2
                                height: root.isPlaying
                                    ? Math.round(5 + 9 * Math.abs(Math.sin(root.eqPhase + index * 1.1)))
                                    : 4
                                radius: 1
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                color: root.isPlaying ? "#FF30D158" : "#7AEBEBF5"
                            }
                        }
                    }
                }

                // EXPANDED MODE
                ColumnLayout {
                    id: expandedCol
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 14
                    spacing: 10
                    visible: root.expanded

                    // Recording Live Card
                    Rectangle {
                        visible: root.recording
                        Layout.fillWidth: true
                        Layout.preferredHeight: 42
                        radius: 12
                        color: "#22FF453A"
                        border.width: 1
                        border.color: "#44FF453A"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 10

                            Rectangle {
                                width: 10
                                height: 10
                                radius: 5
                                color: root.recordingPaused ? "#FF9F0A" : "#FF453A"
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    text: root.recordingPaused ? "Recording Paused" : "Screen Recording"
                                    font.family: "Inter"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: "#FFFFFFFF"
                                }
                                Text {
                                    text: root.formatRecTime(root.localRecSeconds) + (root.recordingPaused ? " (paused)" : " elapsed")
                                    font.family: "Inter"
                                    font.pixelSize: 11
                                    color: "#B3EBEBF5"
                                }
                            }

                            Rectangle {
                                id: expPauseBtn
                                width: 68
                                height: 26
                                radius: 13
                                activeFocusOnTab: true
                                border.width: activeFocus ? 2 : 0
                                border.color: "#FFFFFF"
                                color: expPauseHov.containsMouse ? "#38FFFFFF" : "#24FFFFFF"
                                Keys.onReturnPressed: root.pauseRecordRequested()
                                Keys.onSpacePressed: root.pauseRecordRequested()

                                Text {
                                    anchors.centerIn: parent
                                    text: root.recordingPaused ? "Resume" : "Pause"
                                    font.family: "Inter"
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: "#FFFFFF"
                                }
                                MouseArea {
                                    id: expPauseHov
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.pauseRecordRequested()
                                }
                            }

                            Rectangle {
                                id: expStopBtn
                                width: 58
                                height: 26
                                radius: 13
                                activeFocusOnTab: true
                                border.width: activeFocus ? 2 : 0
                                border.color: "#FFFFFF"
                                color: expStopHov.containsMouse ? "#FFFF5C52" : "#E5FF453A"
                                Keys.onReturnPressed: root.stopRecordRequested()
                                Keys.onSpacePressed: root.stopRecordRequested()

                                Text {
                                    anchors.centerIn: parent
                                    text: "Stop"
                                    font.family: "Inter"
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: "#FFFFFF"
                                }
                                MouseArea {
                                    id: expStopHov
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.stopRecordRequested()
                                }
                            }
                        }
                    }

                    // Active Timers List
                    Repeater {
                        model: root.hasTimer ? root.activeTimers.slice(0, 3) : []

                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: 36
                            radius: 10
                            color: "#1EFF9F0A"
                            border.width: 1
                            border.color: "#38FF9F0A"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 8
                                spacing: 8

                                Text { text: "⏱"; font.pixelSize: 13 }

                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.formatted + " • " + modelData.label
                                    font.family: "Inter"
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    color: "#FFFFFFFF"
                                    elide: Text.ElideRight
                                }

                                Rectangle {
                                    width: 56
                                    height: 24
                                    radius: 12
                                    activeFocusOnTab: true
                                    border.width: activeFocus ? 2 : 0
                                    border.color: "#FFFFFF"
                                    color: tmrCancelHov.containsMouse ? "#45FF453A" : "#26FFFFFF"
                                    Keys.onReturnPressed: root.cancelTimerRequested(modelData.pid)
                                    Keys.onSpacePressed: root.cancelTimerRequested(modelData.pid)

                                    Text {
                                        anchors.centerIn: parent
                                        text: "Cancel"
                                        font.family: "Inter"
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                        color: "#FFFFFF"
                                    }

                                    MouseArea {
                                        id: tmrCancelHov
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.cancelTimerRequested(modelData.pid)
                                    }
                                }
                            }
                        }
                    }

                    // Media Hero Row (shown when media exists, OR as fallback if user expanded manually while idle)
                    RowLayout {
                        visible: root.hasMedia || (!root.recording && !root.hasTimer)
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 54
                            Layout.preferredHeight: 54
                            radius: 12
                            clip: true
                            color: "#22FFFFFF"

                            Image {
                                anchors.fill: parent
                                visible: !!(root.player && root.player.trackArtUrl)
                                source: (root.player && root.player.trackArtUrl) ? root.player.trackArtUrl : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: !(root.player && root.player.trackArtUrl)
                                text: "🎵"
                                font.pixelSize: 24
                            }

                            MouseArea {
                                id: artHov
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: root.hasMedia
                                cursorShape: root.hasMedia ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    if (root.player) {
                                        root.expanded = false;
                                        root.focusMedia(root.player.identity || "", root.player.trackTitle || "");
                                    }
                                }
                            }
                            ToolTip.visible: root.hasMedia && artHov.containsMouse
                            ToolTip.text: "Focus " + (root.player?.identity || "player")
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                text: root.hasMedia
                                    ? (root.player.trackTitle || root.player.identity)
                                    : "Nothing Playing"
                                font.family: "Inter Display"
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                color: "#FFFFFFFF"
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: root.hasMedia
                                    ? (root.player.trackArtist || root.player.identity || "Playing")
                                    : "Play media, start a timer, or record to see live controls"
                                font.family: "Inter"
                                font.pixelSize: 12
                                color: "#99EBEBF5"
                                wrapMode: Text.WordWrap
                                elide: Text.ElideRight
                            }
                        }

                        Row {
                            spacing: 6
                            visible: root.hasMedia
                            Layout.alignment: Qt.AlignVCenter

                            Rectangle {
                                width: 30; height: 30; radius: 15
                                activeFocusOnTab: true
                                border.width: activeFocus ? 2 : 0
                                border.color: "#FFFFFF"
                                anchors.verticalCenter: parent.verticalCenter
                                color: prevHov.containsMouse ? "#30FFFFFF" : "#18FFFFFF"
                                Keys.onReturnPressed: { if (root.player?.canGoPrevious) root.player.previous(); }
                                Keys.onSpacePressed: { if (root.player?.canGoPrevious) root.player.previous(); }
                                Text {
                                    anchors.centerIn: parent
                                    text: "󰒮"
                                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 15 }
                                    color: "#F5F5F7"
                                }
                                MouseArea {
                                    id: prevHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { if (root.player?.canGoPrevious) root.player.previous(); }
                                }
                                ToolTip.visible: prevHov.containsMouse
                                ToolTip.text: "Previous Track"
                            }
                            Rectangle {
                                width: 34; height: 34; radius: 17
                                activeFocusOnTab: true
                                border.width: activeFocus ? 2 : 0
                                border.color: "#FFFFFF"
                                anchors.verticalCenter: parent.verticalCenter
                                color: ppHov.containsMouse ? "#FF1F91FF" : "#D90A84FF"
                                Keys.onReturnPressed: { if (root.player?.canTogglePlaying) root.player.togglePlaying(); }
                                Keys.onSpacePressed: { if (root.player?.canTogglePlaying) root.player.togglePlaying(); }
                                Text {
                                    anchors.centerIn: parent
                                    text: root.isPlaying ? "󰏤" : "󰐊"
                                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 16 }
                                    color: "#FFFFFF"
                                }
                                MouseArea {
                                    id: ppHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { if (root.player?.canTogglePlaying) root.player.togglePlaying(); }
                                }
                                ToolTip.visible: ppHov.containsMouse
                                ToolTip.text: root.isPlaying ? "Pause" : "Play"
                            }
                            Rectangle {
                                width: 30; height: 30; radius: 15
                                activeFocusOnTab: true
                                border.width: activeFocus ? 2 : 0
                                border.color: "#FFFFFF"
                                anchors.verticalCenter: parent.verticalCenter
                                color: nextHov.containsMouse ? "#30FFFFFF" : "#18FFFFFF"
                                Keys.onReturnPressed: { if (root.player?.canGoNext) root.player.next(); }
                                Keys.onSpacePressed: { if (root.player?.canGoNext) root.player.next(); }
                                Text {
                                    anchors.centerIn: parent
                                    text: "󰒭"
                                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 15 }
                                    color: "#F5F5F7"
                                }
                                MouseArea {
                                    id: nextHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { if (root.player?.canGoNext) root.player.next(); }
                                }
                                ToolTip.visible: nextHov.containsMouse
                                ToolTip.text: "Next Track"
                            }
                        }
                    }
                }
            }
        }
    }
}
