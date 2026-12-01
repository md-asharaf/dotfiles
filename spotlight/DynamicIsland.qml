import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower

Item {
    id: root

    property bool enabled: true
    property bool expanded: false
    property var targetScreen: null
    property var activeTimers: []
    property bool widgetsVisible: false

    signal requestTimersRefresh()
    signal cancelTimerRequested(int pid)
    signal openControlCenter()
    signal openCaptureBar()
    signal toggleWidgets()
    signal focusMedia(string identity, string title)

    property var audibleApps: null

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

    readonly property PwNode audioSink: Pipewire.defaultAudioSink
    readonly property real volume: audioSink?.audio?.volume ?? 0.0
    readonly property bool muted: !!audioSink?.audio?.muted

    property bool osdActive: false
    property bool _firstVolEvent: true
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
        osdActive = true;
        osdHideTimer.restart();
    }

    onMutedChanged: {
        if (!_firstVolEvent) {
            osdActive = true;
            osdHideTimer.restart();
        }
    }

    PwObjectTracker {
        objects: root.audioSink ? [root.audioSink] : []
    }

    Timer {
        id: osdHideTimer
        interval: 1650
        onTriggered: root.osdActive = false
    }

    // Only tick equalizer when media is actively playing or a timer is visible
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
        visible: root.enabled
        color: "transparent"

        WlrLayershell.namespace: "island"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: root.expanded ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        anchors.top: true
        margins.top: 4
        implicitWidth: 440
        implicitHeight: 168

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
                width: root.expanded ? 416 : (root.osdActive ? 260 : (root.hasMedia || root.hasTimer ? 280 : 210))
                height: root.expanded ? 96 : 28
                radius: root.expanded ? 24 : 14
                clip: true
                color: "#D8121216"
                border.width: 1
                border.color: root.expanded ? "#42FFFFFF" : "#2EFFFFFF"

                Behavior on width {
                    NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
                }
                Behavior on height {
                    NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
                }
                Behavior on radius {
                    NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
                }

                // Subtle top specular rim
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
                    enabled: !root.expanded
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.requestTimersRefresh();
                        root.expanded = true;
                    }
                }

                // COMPACT MODE (32px pill)
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 11
                    anchors.rightMargin: 11
                    spacing: 8
                    visible: !root.expanded

                    // Left icon / art / battery / volume badge
                    Rectangle {
                        Layout.preferredWidth: 20
                        Layout.preferredHeight: 20
                        radius: 6
                        clip: true
                        color: root.osdActive ? "#260A84FF" : "#22FFFFFF"

                        Image {
                            anchors.fill: parent
                            visible: !root.osdActive && root.hasMedia && !!(root.player && root.player.trackArtUrl)
                            source: (!root.osdActive && root.hasMedia && root.player && root.player.trackArtUrl) ? root.player.trackArtUrl : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: root.osdActive || !(root.hasMedia && root.player && root.player.trackArtUrl)
                            text: root.osdActive
                                ? (root.muted ? "🔇" : "🔊")
                                : (root.hasTimer ? "⏱" : (root.hasMedia ? "🎵" : "⚡"))
                            font.pixelSize: 11
                        }
                    }

                    // Center label OR Volume OSD bar
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        // Volume OSD progress bar
                        RowLayout {
                            anchors.fill: parent
                            spacing: 8
                            visible: root.osdActive

                            Text {
                                text: root.muted ? "Muted" : Math.round(root.volume * 100) + "%"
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
                                    width: parent.width * (root.muted ? 0 : Math.min(1.0, root.volume))
                                    height: parent.height
                                    radius: 3
                                    color: root.muted ? "#FF6961" : "#FF0A84FF"
                                }
                            }
                        }

                        // Active timer or track or time+battery
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            visible: !root.osdActive
                            text: {
                                if (root.hasTimer)
                                    return root.activeTimers[0].formatted + " • " + root.activeTimers[0].label;
                                if (root.hasMedia)
                                    return root.player.trackTitle || root.player.identity;
                                const bat = UPower.displayDevice.isLaptopBattery
                                    ? (" • " + Math.round(UPower.displayDevice.percentage * 100) + "%")
                                    : "";
                                return Qt.formatTime(new Date(), "hh:mm") + bat;
                            }
                            font.family: "Inter"
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: "#F5F5F7"
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }

                    // Right animated visualizer or dot
                    Row {
                        spacing: 2
                        Layout.alignment: Qt.AlignVCenter
                        visible: !root.osdActive && root.hasMedia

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

                    Rectangle {
                        visible: !root.osdActive && !root.hasMedia
                        width: 6
                        height: 6
                        radius: 3
                        color: root.hasTimer ? "#FFFF9F0A" : "#FF30D158"
                    }
                }

                // EXPANDED MODE (416x156 card)
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10
                    visible: root.expanded

                    // Media / Clock Hero Row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 58
                            Layout.preferredHeight: 58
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
                                text: root.hasTimer ? "⏱️" : "🎵"
                                font.pixelSize: 26
                            }

                            MouseArea {
                                anchors.fill: parent
                                enabled: root.hasMedia
                                cursorShape: root.hasMedia ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    if (root.player) {
                                        root.expanded = false;
                                        root.focusMedia(root.player.identity || "", root.player.trackTitle || "");
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                text: root.hasMedia
                                    ? (root.player.trackTitle || root.player.identity)
                                    : Qt.formatDateTime(new Date(), "ddd, d MMM • hh:mm")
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
                                    : (root.hasTimer ? ("Timer: " + root.activeTimers[0].formatted) : "No active media player")
                                font.family: "Inter"
                                font.pixelSize: 12
                                color: "#99EBEBF5"
                                elide: Text.ElideRight
                            }

                            Text {
                                visible: root.hasTimer
                                Layout.fillWidth: true
                                text: root.hasTimer
                                    ? ("⏱ " + root.activeTimers[0].formatted + " • " + root.activeTimers[0].label)
                                    : ""
                                font.family: "Inter"
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: "#FFFF9F0A"
                                elide: Text.ElideRight
                            }
                        }

                        // Native MPRIS Playback Buttons
                        Row {
                            spacing: 6
                            visible: root.hasMedia
                            Layout.alignment: Qt.AlignVCenter

                            Rectangle {
                                width: 30; height: 30; radius: 15
                                anchors.verticalCenter: parent.verticalCenter
                                color: prevHov.containsMouse ? "#30FFFFFF" : "#18FFFFFF"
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
                            }
                            Rectangle {
                                width: 34; height: 34; radius: 17
                                anchors.verticalCenter: parent.verticalCenter
                                color: ppHov.containsMouse ? "#FF1F91FF" : "#D90A84FF"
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
                            }
                            Rectangle {
                                width: 30; height: 30; radius: 15
                                anchors.verticalCenter: parent.verticalCenter
                                color: nextHov.containsMouse ? "#30FFFFFF" : "#18FFFFFF"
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
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }
            }
        }
    }
}
