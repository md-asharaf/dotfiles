import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.SystemTray

// macOS Sequoia-style Top Menu Bar.
PanelWindow {
    id: root

    property var  targetScreen: null
    property var  menuData:     ({})
    property var  controlState: ({})

    signal requestRefresh()
    signal switchWorkspace(int wsId)
    signal toggleSpotlight()
    signal toggleControlCenter()
    signal toggleNotifCenter()
    signal toggleCaptureBar()
    signal toggleWidgets()
    signal systemAction(string act)

    property bool widgetsActive: false

    property bool appleMenuOpen: false
    property var  activeTrayMenu: null
    property int  trayMenuRightMargin: 180

    readonly property string appName:   menuData.appName || "Finder"
    readonly property int    activeWs:  menuData.activeWs || 1
    readonly property var    wsList:    menuData.workspaces || [{ id: 1, apps: [] }, { id: 2, apps: [] }, { id: 3, apps: [] }, { id: 4, apps: [] }, { id: 5, apps: [] }]
    readonly property var    battery:   menuData.battery || ({ percent: -1, charging: false })
    readonly property bool   wifiOn:    controlState.wifi !== false
    readonly property bool   recording: !!menuData.recording

    function iconFor(iconName): string {
        if (!iconName)
            return Quickshell.iconPath("application-x-executable");
        if (iconName.startsWith("/"))
            return Qt.resolvedUrl("file://" + iconName);
        return Quickshell.iconPath(iconName, "application-x-executable");
    }

    screen: root.targetScreen || Quickshell.screens[0]
    visible: true
    color: "transparent"

    WlrLayershell.namespace: "menubar"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.exclusiveZone: 36

    anchors {
        top:   true
        left:  true
        right: true
    }

    implicitHeight: 36

    // Invisible exclusive-zone spacer so tiled windows keep a clean margin below MenuBar
    PanelWindow {
        screen: root.screen
        visible: true
        color: "transparent"
        WlrLayershell.namespace: "menubar-spacer"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.exclusiveZone: 30
        anchors { top: true; left: true; right: true }
        implicitHeight: 1
        mask: Region {}
    }

    Timer {
        interval: root.recording ? 500 : 1200
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.requestRefresh()
    }

    Timer {
        id: clockTick
        property date now: new Date()
        interval: 1000
        repeat: true
        running: true
        onTriggered: now = new Date()
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0.08, 0.08, 0.11, 0.78)

        Rectangle {
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
            }
            height: 1
            color: Qt.rgba(1, 1, 1, 0.08)
        }

        // ── Left: Logo + Active App + Workspaces ──────────────────────
        RowLayout {
            anchors {
                left: parent.left
                verticalCenter: parent.verticalCenter
                leftMargin: 18
            }
            spacing: 12

            // Arch/Apple-style system menu button
            Rectangle {
                width: 24
                height: 20
                radius: 5
                color: (root.appleMenuOpen || logoHov.hovered) ? Qt.rgba(1, 1, 1, 0.18) : "transparent"

                Image {
                    anchors.centerIn: parent
                    width: 14
                    height: 14
                    source: Qt.resolvedUrl("assets/archlinux.svg")
                    sourceSize: Qt.size(28, 28)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    mipmap: true
                }

                HoverHandler { id: logoHov }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.appleMenuOpen = !root.appleMenuOpen
                }
            }

            // Active App Name (bold like macOS menu bar)
            Text {
                text: root.appName
                color: "#ffffff"
                font { family: "Inter"; pixelSize: 13; weight: Font.Bold }
                Layout.maximumWidth: 165
                elide: Text.ElideRight
            }

            // Subtle separator
            Rectangle {
                width: 1
                height: 12
                color: Qt.rgba(1, 1, 1, 0.14)
            }

            // Compact Workspace Pills (App Icons Only)
            Row {
                spacing: 5
                Repeater {
                    model: root.wsList
                    delegate: Rectangle {
                        required property var modelData
                        readonly property int wsId: typeof modelData === "number" ? modelData : (modelData.id || 1)
                        readonly property var wsApps: (typeof modelData === "object" && modelData.apps) ? modelData.apps : []
                        readonly property bool isCurrent: wsId === root.activeWs

                        visible: wsApps.length > 0 || isCurrent
                        width: wsApps.length > 0 ? (wsRow.implicitWidth + 12) : 20
                        height: 21
                        radius: 10
                        color: isCurrent
                            ? Qt.rgba(1, 1, 1, 0.22)
                            : (wsHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.06))

                        // Subtle dot when active workspace is empty
                        Rectangle {
                            anchors.centerIn: parent
                            width: 6
                            height: 6
                            radius: 3
                            color: "#ffffff"
                            visible: wsApps.length === 0
                        }

                        Row {
                            id: wsRow
                            anchors.centerIn: parent
                            spacing: 5
                            visible: wsApps.length > 0

                            Repeater {
                                model: wsApps
                                delegate: Item {
                                    required property var modelData
                                    width: 16
                                    height: 16
                                    anchors.verticalCenter: parent.verticalCenter

                                    Image {
                                        id: appImg
                                        anchors.fill: parent
                                        source: root.iconFor(modelData.icon || "")
                                        sourceSize: Qt.size(32, 32)
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                        mipmap: true
                                        asynchronous: true
                                        visible: false
                                    }

                                    Rectangle {
                                        id: iconMask
                                        anchors.fill: parent
                                        radius: 4
                                        visible: false
                                        layer.enabled: true
                                    }

                                    MultiEffect {
                                        anchors.fill: appImg
                                        source: appImg
                                        maskEnabled: true
                                        maskSource: iconMask
                                    }
                                }
                            }
                        }

                        HoverHandler { id: wsHov }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.switchWorkspace(wsId)
                        }
                    }
                }
            }
        }

        // ── Right: System Tray + Status Icons + Control Center + Spotlight + Clock ──
        RowLayout {
            anchors {
                right: parent.right
                verticalCenter: parent.verticalCenter
                rightMargin: 20
            }
            spacing: 10

            // System Tray Icons
            Row {
                id: trayRow
                spacing: 6
                visible: SystemTray.items.values.length > 0
                Repeater {
                    model: SystemTray.items
                    delegate: Item {
                        id: traySlot
                        required property SystemTrayItem modelData
                        width: 18
                        height: 18
                        anchors.verticalCenter: parent.verticalCenter

                        Image {
                            anchors.fill: parent
                            anchors.margins: 1
                            source: modelData.icon || ""
                            sourceSize: Qt.size(24, 24)
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: event => {
                                if (event.button === Qt.MiddleButton) {
                                    modelData.activate();
                                    return;
                                }
                                if (modelData.hasMenu && modelData.menu) {
                                    if (root.activeTrayMenu === modelData.menu) {
                                        root.activeTrayMenu = null;
                                    } else {
                                        const pt = traySlot.mapToItem(null, 0, 0);
                                        root.trayMenuRightMargin = Math.max(12, Math.round(root.width - pt.x - 110));
                                        root.appleMenuOpen = false;
                                        root.activeTrayMenu = modelData.menu;
                                    }
                                } else {
                                    modelData.activate();
                                }
                            }
                        }
                    }
                }
            }

            // Battery
            Row {
                visible: root.battery.percent >= 0
                spacing: 4
                Text {
                    text: root.battery.charging ? "⚡" : "🔋"
                    font.pixelSize: 11
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: root.battery.percent + "%"
                    color: Qt.rgba(1, 1, 1, 0.88)
                    font { family: "Inter"; pixelSize: 12; weight: Font.Medium }
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            // Wi-Fi button
            Rectangle {
                width: 28
                height: 24
                radius: 6
                color: wifiHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: root.wifiOn ? "󰖩" : "󰖪"
                    color: root.wifiOn ? "#ffffff" : Qt.rgba(1, 1, 1, 0.45)
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 14 }
                }

                HoverHandler { id: wifiHov }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleControlCenter()
                }
                ToolTip.visible: wifiHov.hovered
                ToolTip.text: "Network & Control Center"
            }

            // System Health / Widgets icon
            Rectangle {
                width: 28
                height: 24
                radius: 6
                color: root.widgetsActive ? Qt.rgba(0.04, 0.52, 1.0, 0.35) : (widBarHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : "transparent")

                Text {
                    anchors.centerIn: parent
                    text: "󰍛"
                    color: root.widgetsActive ? "#409CFF" : "#ffffff"
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 14 }
                }

                HoverHandler { id: widBarHov }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleWidgets()
                }
                ToolTip.visible: widBarHov.hovered
                ToolTip.text: "Desktop Widgets"
            }

            // Capture & Screen Record icon
            Rectangle {
                width: 28
                height: 24
                radius: 6
                color: capBarHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰄀"
                    color: "#ffffff"
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 14 }
                }

                HoverHandler { id: capBarHov }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleCaptureBar()
                }
                ToolTip.visible: capBarHov.hovered
                ToolTip.text: root.recording ? "Screenshot & Stop Recording" : "Screenshot & Screen Record"
            }

            // Control Center icon
            Rectangle {
                width: 28
                height: 24
                radius: 6
                color: ccHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰕮"
                    color: "#ffffff"
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 14 }
                }

                HoverHandler { id: ccHov }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleControlCenter()
                }
                ToolTip.visible: ccHov.hovered
                ToolTip.text: "Control Center"
            }

            // Date & Time (opens Notification Center)
            Rectangle {
                width: dateLabel.implicitWidth + 14
                height: 24
                radius: 6
                color: clkHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : "transparent"

                Text {
                    id: dateLabel
                    anchors.centerIn: parent
                    text: Qt.formatDateTime(clockTick.now, "ddd d MMM  h:mm AP")
                    color: "#ffffff"
                    font { family: "Inter"; pixelSize: 12; weight: Font.Medium }
                }

                HoverHandler { id: clkHov }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleNotifCenter()
                }
                ToolTip.visible: clkHov.hovered
                ToolTip.text: "Notifications & Calendar"
            }
        }
    }

    // ── macOS  System Dropdown Menu ──────────────────────────────────
    PanelWindow {
        id: applePopup
        screen: root.screen
        visible: root.appleMenuOpen
        color: "transparent"

        WlrLayershell.namespace: "applemenu"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: root.appleMenuOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        anchors { top: true; left: true }
        margins.top: 40
        margins.left: 10
        implicitWidth: 220
        implicitHeight: appleCol.implicitHeight + 14

        HyprlandFocusGrab {
            active: root.appleMenuOpen
            windows: [applePopup]
            onCleared: root.appleMenuOpen = false
        }

        Rectangle {
            anchors.fill: parent
            radius: 14
            color: "#EB1C1C22"
            border.width: 1
            border.color: "#38FFFFFF"
            focus: true

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    root.appleMenuOpen = false;
                    event.accepted = true;
                }
            }

            ColumnLayout {
                id: appleCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 7 }
                spacing: 2

                Repeater {
                    model: [
                        { label: "Spotlight Search", shortcut: "⌘ Space", act: "spotlight" },
                        { label: "Control Center",   shortcut: "⌃⌘C",     act: "control" },
                        { label: "---",              shortcut: "",        act: "" },
                        { label: "Sleep",            shortcut: "",        act: "sleep" },
                        { label: "Restart...",       shortcut: "",        act: "reboot" },
                        { label: "Shut Down...",     shortcut: "",        act: "poweroff" },
                        { label: "---",              shortcut: "",        act: "" },
                        { label: "Lock Screen",      shortcut: "⌘ L",     act: "lock" }
                    ]
                    delegate: Item {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: modelData.label === "---" ? 7 : 28

                        Rectangle {
                            visible: modelData.label === "---"
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: 8; anchors.rightMargin: 8
                            height: 1
                            color: Qt.rgba(1, 1, 1, 0.10)
                        }

                        Rectangle {
                            visible: modelData.label !== "---"
                            anchors.fill: parent
                            radius: 8
                            color: itemHov.hovered ? "#FF0A84FF" : "transparent"

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.label
                                    color: "#F5F5F7"
                                    font { family: "Inter"; pixelSize: 12; weight: Font.Medium }
                                }
                                Text {
                                    text: modelData.shortcut
                                    color: itemHov.hovered ? "#DDEBEBF5" : "#66EBEBF5"
                                    font { family: "Inter"; pixelSize: 11 }
                                }
                            }

                            HoverHandler { id: itemHov }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.appleMenuOpen = false;
                                    if (modelData.act === "spotlight") root.toggleSpotlight();
                                    else if (modelData.act === "control") root.toggleControlCenter();
                                    else root.systemAction(modelData.act);
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── System Tray App Options Popup (Spotify, Discord, Telegram, etc.) ──
    PanelWindow {
        id: trayPopup
        screen: root.screen
        visible: root.activeTrayMenu !== null
        color: "transparent"

        WlrLayershell.namespace: "traymenu"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: root.activeTrayMenu !== null ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        anchors { top: true; right: true }
        margins.top: 40
        margins.right: root.trayMenuRightMargin
        implicitWidth: 224
        implicitHeight: Math.min(420, trayMenuCol.implicitHeight + 14)

        HyprlandFocusGrab {
            active: root.activeTrayMenu !== null
            windows: [trayPopup]
            onCleared: root.activeTrayMenu = null
        }

        QsMenuOpener {
            id: trayOpener
            menu: root.activeTrayMenu
        }

        Rectangle {
            anchors.fill: parent
            radius: 14
            color: "#EB1C1C22"
            border.width: 1
            border.color: "#38FFFFFF"
            clip: true
            focus: true

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    root.activeTrayMenu = null;
                    event.accepted = true;
                }
            }

            ColumnLayout {
                id: trayMenuCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 7 }
                spacing: 2

                Repeater {
                    model: trayOpener.children
                    delegate: Item {
                        required property QsMenuEntry modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: modelData.isSeparator ? 7 : 28

                        Rectangle {
                            visible: modelData.isSeparator
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: 8; anchors.rightMargin: 8
                            height: 1
                            color: Qt.rgba(1, 1, 1, 0.10)
                        }

                        Rectangle {
                            visible: !modelData.isSeparator
                            anchors.fill: parent
                            radius: 8
                            color: (modelData.enabled && tItemHov.hovered) ? "#FF0A84FF" : "transparent"

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 6
                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.text || ""
                                    color: modelData.enabled ? "#F5F5F7" : "#55EBEBF5"
                                    font { family: "Inter"; pixelSize: 12; weight: Font.Medium }
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: modelData.hasChildren
                                    text: "▸"
                                    color: "#8AEBEBF5"
                                    font.pixelSize: 11
                                }
                            }

                            HoverHandler { id: tItemHov }
                            MouseArea {
                                anchors.fill: parent
                                enabled: modelData.enabled
                                cursorShape: modelData.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    if (modelData.hasChildren) {
                                        root.activeTrayMenu = modelData;
                                    } else {
                                        modelData.triggered();
                                        root.activeTrayMenu = null;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
