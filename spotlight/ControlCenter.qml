import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire

Item {
    id: root

    property bool open: false
    property var targetScreen: null
    property var state: ({})
    property bool widgetsVisible: false
    property var wallpapers: []

    signal requestRefresh()
    signal requestWallpapers()
    signal controlAction(var payload)
    signal closeRequested()
    signal openCaptureBar()
    signal toggleWidgets()

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource
    readonly property real volume: sink?.audio?.volume ?? 0.0
    readonly property bool muted: !!sink?.audio?.muted
    readonly property bool micMuted: !!source?.audio?.muted

    readonly property var outputSinks: {
        const list = [];
        const nodes = Pipewire.nodes.values;
        if (!nodes) return list;
        for (let i = 0; i < nodes.length; i++) {
            const n = nodes[i];
            if (n && n.isSink && !n.isStream)
                list.push(n);
        }
        return list;
    }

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

    property bool showWifiList: false
    property bool showBtList: false
    property bool showAudioList: false
    property string promptWifiSsid: ""
    property string lastTriedWifiSsid: ""
    property string connectingWifi: ""
    property string connectingBt: ""
    property bool btScanning: false
    property bool wifiScanning: false

    onStateChanged: {
        connectingWifi = "";
        connectingBt = "";
        if (state && state.wifiError && state.wifiError !== "" && lastTriedWifiSsid !== "") {
            promptWifiSsid = lastTriedWifiSsid;
            lastTriedWifiSsid = "";
        }
    }

    function openSection(section): void {
        showWifiList  = (section === "wifi") ? !showWifiList : false;
        showBtList    = (section === "bt") ? !showBtList : false;
        showAudioList = (section === "audio") ? !showAudioList : false;
        if (!showWifiList) promptWifiSsid = "";
    }

    function toggleMicMute(): void {
        if (source?.ready && source?.audio)
            source.audio.muted = !source.audio.muted;
    }

    function setSinkVolume(val): void {
        if (sink?.ready && sink?.audio) {
            sink.audio.muted = false;
            sink.audio.volume = Math.max(0.0, Math.min(1.5, val));
        }
    }

    PwObjectTracker {
        objects: [root.sink, root.source].concat(root.outputSinks).filter(x => !!x)
    }

    Timer {
        id: brightDebounce
        interval: 30
        property int pendingPct: 75
        onTriggered: root.controlAction({ op: "set_brightness", value: pendingPct })
    }

    PanelWindow {
        id: ccWin
        screen: root.targetScreen || Quickshell.screens[0]
        visible: root.open
        color: "transparent"

        WlrLayershell.namespace: "controlcenter"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        anchors.top: true
        anchors.right: true
        margins.top: 42
        margins.right: 12

        implicitWidth: 344
        implicitHeight: ccCard.height

        mask: Region {
            item: ccCard
        }

        HyprlandFocusGrab {
            active: root.open
            windows: [ccWin]
            onCleared: root.closeRequested()
        }

        Item {
            anchors.fill: parent
            focus: true

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    root.closeRequested();
                    event.accepted = true;
                }
            }

            Rectangle {
                id: ccCard
                x: 0
                y: 0
                width: 344
                height: ccCol.implicitHeight + 28
                radius: 18
                clip: true
                color: "#A816161A"
                border.width: 1
                border.color: "#38FFFFFF"

                // Top specular glass rim
                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.topMargin: 1
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    height: 1
                    color: "#24FFFFFF"
                }

                ColumnLayout {
                    id: ccCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    // Row 1: Connectivity Grid + DND / Caffeine / Power
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        // Left Connectivity Module (Wi-Fi + Bluetooth)
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: 164
                            Layout.preferredHeight: 116
                            clip: true
                            radius: 15
                            color: "#1CFFFFFF"
                            border.width: 1
                            border.color: "#1EFFFFFF"

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                // Wi-Fi Row
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 9

                                    Rectangle {
                                        width: 32; height: 32; radius: 16
                                        color: root.state.wifiEnabled ? "#FF0A84FF" : "#26FFFFFF"
                                        Text { anchors.centerIn: parent; text: "📶"; font.pixelSize: 13 }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.controlAction({ op: "toggle_wifi" })
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        Layout.preferredHeight: 34

                                        ColumnLayout {
                                            anchors.fill: parent
                                            spacing: 0
                                            Text {
                                                text: "Wi-Fi"
                                                font.family: "Inter"; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#F5F5F7"
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: root.state.wifiEnabled ? (root.state.wifiSsid || "Disconnected") : "Off"
                                                font.family: "Inter"; font.pixelSize: 11; color: "#8AEBEBF5"; elide: Text.ElideRight
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.openSection("wifi")
                                        }
                                    }

                                    Text {
                                        text: root.showWifiList ? "▾" : "▸"
                                        font.pixelSize: 12; color: "#7AEBEBF5"
                                        MouseArea {
                                            anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.openSection("wifi")
                                        }
                                    }
                                }

                                // Bluetooth Row
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 9

                                    Rectangle {
                                        width: 32; height: 32; radius: 16
                                        color: root.state.btEnabled ? "#FF0A84FF" : "#26FFFFFF"
                                        Text { anchors.centerIn: parent; text: "ᛒ"; font.pixelSize: 14; font.weight: Font.Bold; color: "#FFFFFF" }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.controlAction({ op: "toggle_bt" })
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        Layout.preferredHeight: 34

                                        ColumnLayout {
                                            anchors.fill: parent
                                            spacing: 0
                                            Text {
                                                text: "Bluetooth"
                                                font.family: "Inter"; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#F5F5F7"
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: root.state.btEnabled
                                                    ? ((root.state.btDevices && root.state.btDevices.length > 0) ? root.state.btDevices.length + " devices" : "On")
                                                    : "Off"
                                                font.family: "Inter"; font.pixelSize: 11; color: "#8AEBEBF5"; elide: Text.ElideRight
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.openSection("bt")
                                        }
                                    }

                                    Text {
                                        text: root.showBtList ? "▾" : "▸"
                                        font.pixelSize: 12; color: "#7AEBEBF5"
                                        MouseArea {
                                            anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.openSection("bt")
                                        }
                                    }
                                }
                            }
                        }

                        // Right Toggles Stack (Focus/DND + Caffeine + Power Profile)
                        ColumnLayout {
                            Layout.preferredWidth: 142
                            spacing: 8

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 52
                                radius: 15
                                color: root.state.dndEnabled ? "#445E5CE6" : "#1CFFFFFF"
                                border.width: 1
                                border.color: root.state.dndEnabled ? "#885E5CE6" : "#1EFFFFFF"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8
                                    Rectangle {
                                        width: 28; height: 28; radius: 14
                                        color: root.state.dndEnabled ? "#FF5E5CE6" : "#24FFFFFF"
                                        Text { anchors.centerIn: parent; text: "🌙"; font.pixelSize: 13 }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 0
                                        Text { text: "Focus"; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#F5F5F7" }
                                        Text { text: root.state.dndEnabled ? "DND On" : "Off"; font.family: "Inter"; font.pixelSize: 10; color: "#8AEBEBF5" }
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.controlAction({ op: "toggle_dnd" })
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 52
                                    radius: 14
                                    color: root.state.caffeineEnabled ? "#44FF9F0A" : "#1CFFFFFF"
                                    border.width: 1
                                    border.color: root.state.caffeineEnabled ? "#88FF9F0A" : "#1EFFFFFF"

                                    ColumnLayout {
                                        anchors.centerIn: parent; spacing: 2
                                        Text { Layout.alignment: Qt.AlignHCenter; text: "☕"; font.pixelSize: 14 }
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: root.state.caffeineEnabled ? "Awake" : "Idle"
                                            font.family: "Inter"; font.pixelSize: 10; color: "#DDEBEBF5"
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.controlAction({ op: "toggle_caffeine" })
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 52
                                    radius: 14
                                    color: root.state.powerProfile === "performance" ? "#44FF453A"
                                        : (root.state.powerProfile === "power-saver" ? "#4430D158" : "#1CFFFFFF")
                                    border.width: 1
                                    border.color: "#1EFFFFFF"

                                    ColumnLayout {
                                        anchors.centerIn: parent; spacing: 2
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: root.state.powerProfile === "performance" ? "🚀" : (root.state.powerProfile === "power-saver" ? "🍃" : "⚖️")
                                            font.pixelSize: 14
                                        }
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: root.state.powerProfile === "power-saver" ? "Saver"
                                                : (root.state.powerProfile === "performance" ? "Perf" : "Balanced")
                                            font.family: "Inter"; font.pixelSize: 10; color: "#DDEBEBF5"
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.controlAction({ op: "cycle_power_profile" })
                                    }
                                }
                            }
                        }
                    }

                    // Optional Expandable Wi-Fi Quick List + Password Prompt
                    Rectangle {
                        visible: root.showWifiList
                        Layout.fillWidth: true
                        Layout.preferredHeight: wifiListCol.implicitHeight + 12
                        radius: 13
                        color: "#18FFFFFF"
                        border.width: 1
                        border.color: "#1EFFFFFF"

                        ColumnLayout {
                            id: wifiListCol
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 6
                                Layout.rightMargin: 4
                                Text {
                                    Layout.fillWidth: true
                                    text: "Wi-Fi Networks"
                                    font.family: "Inter"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "#8AEBEBF5"
                                }
                                Rectangle {
                                    width: 56; height: 20; radius: 6
                                    color: root.wifiScanning ? "#440A84FF" : (wRescanHov.containsMouse ? "#32FFFFFF" : "#1AFFFFFF")
                                    Text { anchors.centerIn: parent; text: root.wifiScanning ? "Scan..." : "Rescan"; font.family: "Inter"; font.pixelSize: 10; color: "#F5F5F7" }
                                    MouseArea {
                                        id: wRescanHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.wifiScanning = true;
                                            root.controlAction({ op: "rescan_wifi" });
                                            wifiScanRefresh.restart();
                                        }
                                    }
                                }
                            }

                            Text {
                                visible: !!(root.state.wifiError && root.state.wifiError !== "")
                                Layout.fillWidth: true
                                Layout.leftMargin: 6
                                Layout.rightMargin: 6
                                text: (root.state.wifiError || "").toLowerCase().includes("password") || (root.state.wifiError || "").toLowerCase().includes("secret")
                                    ? "Password required — enter below"
                                    : (root.state.wifiError || "")
                                font.family: "Inter"; font.pixelSize: 10; color: "#FF6961"
                                wrapMode: Text.WordWrap
                            }

                            Timer {
                                id: wifiScanRefresh
                                interval: 2200
                                onTriggered: {
                                    root.wifiScanning = false;
                                    root.requestRefresh();
                                }
                            }

                            Repeater {
                                model: root.state.wifiNetworks || []
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 28
                                    radius: 8
                                    color: wNetHov.containsMouse ? "#28FFFFFF" : "transparent"
                                    MouseArea {
                                        id: wNetHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (modelData.secured && !modelData.saved && !modelData.active) {
                                                root.promptWifiSsid = modelData.ssid;
                                                wifiPwdInput.text = "";
                                                wifiPwdInput.forceActiveFocus();
                                            } else {
                                                root.promptWifiSsid = "";
                                                root.lastTriedWifiSsid = modelData.ssid;
                                                root.connectingWifi = modelData.ssid;
                                                root.controlAction({ op: "connect_wifi", ssid: modelData.ssid });
                                            }
                                        }
                                    }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 6; spacing: 6
                                        Text {
                                            Layout.fillWidth: true
                                            text: (modelData.active ? "✓ " : "   ") + modelData.ssid
                                            font.family: "Inter"; font.pixelSize: 12; color: modelData.active ? "#FF409CFF" : "#F5F5F7"
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            visible: !!modelData.secured && !modelData.saved && !modelData.active
                                            text: "󰌾"
                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; color: "#8AEBEBF5"
                                        }
                                        Text {
                                            text: root.connectingWifi === modelData.ssid ? "Connecting..." : (modelData.signal + "%")
                                            font.family: "Inter"; font.pixelSize: 11
                                            color: root.connectingWifi === modelData.ssid ? "#FF409CFF" : "#8AEBEBF5"
                                        }
                                        Rectangle {
                                            visible: !!modelData.secured && !modelData.active
                                            width: 18; height: 18; radius: 9
                                            color: keyWifiHov.containsMouse ? "#380A84FF" : "#18FFFFFF"
                                            Text { anchors.centerIn: parent; text: "󰌋"; font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 } color: "#EBEBF5" }
                                            MouseArea {
                                                id: keyWifiHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    root.promptWifiSsid = modelData.ssid;
                                                    wifiPwdInput.text = "";
                                                    wifiPwdInput.forceActiveFocus();
                                                }
                                            }
                                        }
                                        Rectangle {
                                            visible: !!modelData.saved
                                            width: 18; height: 18; radius: 9
                                            color: fWifiHov.containsMouse ? "#38FF453A" : "#18FFFFFF"
                                            Text { anchors.centerIn: parent; text: "✕"; font.pixelSize: 9; color: "#EBEBF5" }
                                            MouseArea {
                                                id: fWifiHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: root.controlAction({ op: "forget_wifi", ssid: modelData.ssid })
                                            }
                                        }
                                    }
                                }
                            }

                            // Inline Wi-Fi Password Prompt
                            Rectangle {
                                visible: root.promptWifiSsid !== ""
                                Layout.fillWidth: true
                                Layout.preferredHeight: 32
                                radius: 8
                                color: "#26000000"
                                border.width: 1
                                border.color: "#440A84FF"

                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 6; spacing: 6
                                    TextInput {
                                        id: wifiPwdInput
                                        Layout.fillWidth: true
                                        color: "#FFFFFF"
                                        echoMode: TextInput.Password
                                        font.family: "Inter"; font.pixelSize: 12
                                        clip: true
                                        Text {
                                            anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                            text: "Password for " + root.promptWifiSsid
                                            color: "#66EBEBF5"; font.family: "Inter"; font.pixelSize: 11
                                            visible: wifiPwdInput.text.length === 0
                                        }
                                        Keys.onReturnPressed: {
                                            root.controlAction({ op: "connect_wifi", ssid: root.promptWifiSsid, password: wifiPwdInput.text });
                                            root.promptWifiSsid = "";
                                        }
                                        Keys.onEscapePressed: root.promptWifiSsid = ""
                                    }
                                    Rectangle {
                                        width: 44; height: 22; radius: 6; color: "#FF0A84FF"
                                        Text { anchors.centerIn: parent; text: "Join"; font.family: "Inter"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "#FFFFFF" }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.controlAction({ op: "connect_wifi", ssid: root.promptWifiSsid, password: wifiPwdInput.text });
                                                root.promptWifiSsid = "";
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Optional Expandable Bluetooth Devices List + Scan/Pair
                    Rectangle {
                        visible: root.showBtList
                        Layout.fillWidth: true
                        Layout.preferredHeight: btListCol.implicitHeight + 12
                        radius: 13
                        color: "#18FFFFFF"
                        border.width: 1
                        border.color: "#1EFFFFFF"

                        ColumnLayout {
                            id: btListCol
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 6
                                Layout.rightMargin: 4
                                Text {
                                    Layout.fillWidth: true
                                    text: "Bluetooth Devices"
                                    font.family: "Inter"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "#8AEBEBF5"
                                }
                                Rectangle {
                                    width: 52; height: 20; radius: 6
                                    color: root.btScanning ? "#440A84FF" : (btScanHov.containsMouse ? "#32FFFFFF" : "#1AFFFFFF")
                                    Text {
                                        anchors.centerIn: parent
                                        text: root.btScanning ? "Scan..." : "Scan"
                                        font.family: "Inter"; font.pixelSize: 10; color: "#F5F5F7"
                                    }
                                    MouseArea {
                                        id: btScanHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.btScanning = true;
                                            root.controlAction({ op: "scan_bt" });
                                            btScanRefresh.restart();
                                        }
                                    }
                                }
                            }

                            Timer {
                                id: btScanRefresh
                                interval: 3200
                                onTriggered: {
                                    root.btScanning = false;
                                    root.requestRefresh();
                                }
                            }

                            Text {
                                visible: !(root.state.btDevices && root.state.btDevices.length > 0)
                                Layout.leftMargin: 8; Layout.topMargin: 4; Layout.bottomMargin: 4
                                text: root.state.btEnabled ? "No devices found — tap Scan" : "Bluetooth is Off"
                                font.family: "Inter"; font.pixelSize: 11; color: "#7AEBEBF5"
                            }

                            Repeater {
                                model: root.state.btDevices || []
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 28
                                    radius: 8
                                    color: bDevHov.containsMouse ? "#28FFFFFF" : "transparent"
                                    MouseArea {
                                        id: bDevHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.connectingBt = modelData.mac;
                                            if (modelData.paired)
                                                root.controlAction({ op: "toggle_bt_device", mac: modelData.mac, connected: modelData.connected });
                                            else
                                                root.controlAction({ op: "pair_bt", mac: modelData.mac });
                                        }
                                    }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 6; spacing: 6
                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.name
                                            font.family: "Inter"; font.pixelSize: 12; color: "#F5F5F7"; elide: Text.ElideRight
                                        }
                                        Text {
                                            text: root.connectingBt === modelData.mac
                                                ? (modelData.paired ? (modelData.connected ? "Disconnecting..." : "Connecting...") : "Pairing...")
                                                : (modelData.connected ? "Connected" : (modelData.paired ? "Connect" : "Pair"))
                                            font.family: "Inter"; font.pixelSize: 11
                                            color: root.connectingBt === modelData.mac
                                                ? "#FF409CFF"
                                                : (modelData.connected ? "#FF30D158" : (modelData.paired ? "#8AEBEBF5" : "#FF409CFF"))
                                        }
                                        Rectangle {
                                            visible: !!modelData.paired
                                            width: 18; height: 18; radius: 9
                                            color: fBtHov.containsMouse ? "#38FF453A" : "#18FFFFFF"
                                            Text { anchors.centerIn: parent; text: "✕"; font.pixelSize: 9; color: "#EBEBF5" }
                                            MouseArea {
                                                id: fBtHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: root.controlAction({ op: "forget_bt", mac: modelData.mac })
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Display Brightness Slider Card
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 54
                        radius: 15
                        color: "#1CFFFFFF"
                        border.width: 1
                        border.color: "#1EFFFFFF"

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Display"; font.family: "Inter"; font.pixelSize: 11; font.weight: Font.Medium; color: "#DDEBEBF5" }
                                Item { Layout.fillWidth: true }
                                Text { text: (root.state.brightness ?? 75) + "%"; font.family: "Inter"; font.pixelSize: 11; color: "#8AEBEBF5" }
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 20

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 10
                                    color: "#22FFFFFF"
                                    clip: true

                                    Rectangle {
                                        width: Math.max(20, parent.width * Math.min(1.0, (root.state.brightness ?? 75) / 100.0))
                                        height: parent.height
                                        radius: 10
                                        color: "#FFFFFFFF"
                                    }

                                    Text {
                                        anchors.left: parent.left
                                        anchors.leftMargin: 7
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "☀"
                                        font.pixelSize: 11
                                        color: "#FF1D1D21"
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    function applyPos(mx): void {
                                        const pct = Math.max(5, Math.min(100, Math.round((mx / width) * 100)));
                                        brightDebounce.pendingPct = pct;
                                        brightDebounce.restart();
                                    }
                                    onPressed: mouse => applyPos(mouse.x)
                                    onPositionChanged: mouse => { if (pressed) applyPos(mouse.x); }
                                }
                            }
                        }
                    }

                    // Sound Volume Card (Native PipeWire 0ms slider)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 54
                        radius: 15
                        color: "#1CFFFFFF"
                        border.width: 1
                        border.color: "#1EFFFFFF"

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Sound"; font.family: "Inter"; font.pixelSize: 11; font.weight: Font.Medium; color: "#DDEBEBF5" }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: root.muted ? "Muted" : Math.round(root.volume * 100) + "%"
                                    font.family: "Inter"; font.pixelSize: 11; color: "#8AEBEBF5"
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Item {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 20

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 10
                                        color: "#22FFFFFF"
                                        clip: true

                                        Rectangle {
                                            width: root.muted ? 20 : Math.max(20, parent.width * Math.min(1.0, root.volume))
                                            height: parent.height
                                            radius: 10
                                            color: root.muted ? "#66EBEBF5" : "#FFFFFFFF"
                                        }

                                        Text {
                                            anchors.left: parent.left
                                            anchors.leftMargin: 7
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.muted ? "🔇" : "🔊"
                                            font.pixelSize: 11
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onPressed: mouse => root.setSinkVolume(mouse.x / width)
                                        onPositionChanged: mouse => { if (pressed) root.setSinkVolume(mouse.x / width); }
                                    }
                                }

                                // Mic Mute Toggle
                                Rectangle {
                                    width: 24; height: 20; radius: 7
                                    color: root.micMuted ? "#44FF453A" : (micHov.containsMouse ? "#32FFFFFF" : "#1EFFFFFF")
                                    Text {
                                        anchors.centerIn: parent
                                        text: root.micMuted ? "󰍭" : "󰍬"
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                                        color: root.micMuted ? "#FF6961" : "#F5F5F7"
                                    }
                                    MouseArea {
                                        id: micHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.toggleMicMute()
                                    }
                                }

                                // Audio Output Picker Toggle
                                Rectangle {
                                    width: 30; height: 20; radius: 7
                                    color: root.showAudioList ? "#440A84FF" : (muteHov.containsMouse ? "#32FFFFFF" : "#1EFFFFFF")
                                    Text { anchors.centerIn: parent; text: "🎧" + (root.showAudioList ? "▾" : "▸"); font.pixelSize: 10; color: "#F5F5F7" }
                                    MouseArea {
                                        id: muteHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.openSection("audio")
                                    }
                                }
                            }
                        }
                    }

                    // Expandable Audio Output Device List
                    Rectangle {
                        visible: root.showAudioList && root.outputSinks.length > 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: audioListCol.implicitHeight + 12
                        radius: 13
                        color: "#18FFFFFF"
                        border.width: 1
                        border.color: "#1EFFFFFF"

                        ColumnLayout {
                            id: audioListCol
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 2
                            Repeater {
                                model: root.outputSinks
                                delegate: Rectangle {
                                    required property PwNode modelData
                                    readonly property bool isCurrent: root.sink && modelData.id === root.sink.id
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 26
                                    radius: 8
                                    color: aOutHov.containsMouse ? "#28FFFFFF" : "transparent"
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                                        Text {
                                            Layout.fillWidth: true
                                            text: (isCurrent ? "✓ " : "   ") + (modelData.description || modelData.name || "Output")
                                            font.family: "Inter"; font.pixelSize: 11
                                            color: isCurrent ? "#FF409CFF" : "#F5F5F7"
                                            elide: Text.ElideRight
                                        }
                                    }
                                    MouseArea {
                                        id: aOutHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: Pipewire.preferredDefaultAudioSink = modelData
                                    }
                                }
                            }
                        }
                    }

                    // Now Playing Mini Card
                    Rectangle {
                        visible: !!(root.player && (root.player.trackTitle || root.player.identity))
                        Layout.fillWidth: true
                        Layout.preferredHeight: 58
                        radius: 15
                        color: "#1CFFFFFF"
                        border.width: 1
                        border.color: "#1EFFFFFF"

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 9
                            spacing: 10

                            Rectangle {
                                width: 40; height: 40; radius: 8; clip: true; color: "#22FFFFFF"
                                Image {
                                    anchors.fill: parent
                                    source: (root.player && root.player.trackArtUrl) ? root.player.trackArtUrl : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: root.player ? (root.player.trackTitle || root.player.identity) : ""
                                    font.family: "Inter"; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#F5F5F7"; elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: root.player ? (root.player.trackArtist || root.player.identity) : ""
                                    font.family: "Inter"; font.pixelSize: 11; color: "#8AEBEBF5"; elide: Text.ElideRight
                                }
                            }

                            Row {
                                spacing: 4
                                Layout.alignment: Qt.AlignVCenter
                                Rectangle {
                                    width: 26; height: 26; radius: 13
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: p1Hov.containsMouse ? "#28FFFFFF" : "transparent"
                                    Text { anchors.centerIn: parent; text: "󰒮"; font { family: "JetBrainsMono Nerd Font"; pixelSize: 14 } color: "#F5F5F7" }
                                    MouseArea { id: p1Hov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.player?.previous() }
                                }
                                Rectangle {
                                    width: 28; height: 28; radius: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: p2Hov.containsMouse ? "#32FFFFFF" : "#1EFFFFFF"
                                    Text {
                                        anchors.centerIn: parent
                                        text: (root.player?.playbackState === MprisPlaybackState.Playing && root.isAudible(root.player)) ? "󰏤" : "󰐊"
                                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 15 } color: "#F5F5F7"
                                    }
                                    MouseArea { id: p2Hov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.player?.togglePlaying() }
                                }
                                Rectangle {
                                    width: 26; height: 26; radius: 13
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: p3Hov.containsMouse ? "#28FFFFFF" : "transparent"
                                    Text { anchors.centerIn: parent; text: "󰒭"; font { family: "JetBrainsMono Nerd Font"; pixelSize: 14 } color: "#F5F5F7" }
                                    MouseArea { id: p3Hov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.player?.next() }
                                }
                            }
                        }
                    }

                }
            }
        }
    }
}
