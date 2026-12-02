import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

Item {
    id: root

    property var targetScreen: null
    property bool pinnedOpen: false

    signal refreshRequested()
    signal launchRequested(string desktopFile, string address, string workspace)
    signal closeWindowRequested(string address)
    signal pinToggled(string desktopFile, bool pin)

    property bool dockShown: false
    property bool menuOpen: false
    property var menuItem: null
    property real menuX: 0

    property bool pointerActive: false
    property real pointerX: -1000
    property int hoveredIndex: -1
    property real hoverGain: (pointerActive && dockShown && !menuOpen) ? 1.0 : 0.0

    Behavior on hoverGain {
        NumberAnimation {
            duration: root.pointerActive ? 95 : 130
            easing.type: Easing.OutCubic
        }
    }

    readonly property int slotW: 54
    readonly property int sepW: 16
    readonly property int pillPadX: 16
    readonly property int barH: 62
    readonly property int dockBottomGap: 10
    readonly property real baseScale: 0.65625 // 42 / 64px crisp pre-rendered icon
    readonly property real maxScale: 0.96875  // 62 / 64px peak zoom

    ListModel {
        id: dockModel
    }

    // Track cumulative X centers statically so hover math never triggers relayouts
    property var slotMeta: []
    property real staticRowWidth: 432

    function syncItems(list): void {
        const arr = Array.isArray(list) ? list : [];
        let needsRebuild = arr.length !== dockModel.count;
        if (!needsRebuild) {
            for (let i = 0; i < arr.length; i++) {
                if ((arr[i].id || "") !== dockModel.get(i).itemId) {
                    needsRebuild = true;
                    break;
                }
            }
        }

        if (needsRebuild) {
            dockModel.clear();
            for (let i = 0; i < arr.length; i++) {
                const it = arr[i];
                dockModel.append({
                    itemId: it.id || "",
                    desktopFile: it.desktopFile || "",
                    appName: it.name || "",
                    iconName: it.icon || "",
                    isPinned: !!it.isPinned,
                    isRunning: !!it.isRunning,
                    isActive: !!it.isActive,
                    address: it.address || "",
                    workspace: it.workspace || "",
                    isSeparator: !!it.isSeparator,
                });
            }
            _recomputeSlotGeometry();
            return;
        }

        for (let i = 0; i < arr.length; i++) {
            const it = arr[i];
            dockModel.set(i, {
                itemId: it.id || "",
                desktopFile: it.desktopFile || "",
                appName: it.name || "",
                iconName: it.icon || "",
                isPinned: !!it.isPinned,
                isRunning: !!it.isRunning,
                isActive: !!it.isActive,
                address: it.address || "",
                workspace: it.workspace || "",
                isSeparator: !!it.isSeparator,
            });
        }
    }

    function _recomputeSlotGeometry(): void {
        let curX = 0;
        const meta = [];
        for (let i = 0; i < dockModel.count; i++) {
            const w = dockModel.get(i).isSeparator ? sepW : slotW;
            meta.push({ x: curX, w: w, cx: curX + w * 0.5 });
            curX += w;
        }
        slotMeta = meta;
        staticRowWidth = Math.max(220, curX);
    }

    function _indexAtX(x): int {
        for (let i = 0; i < slotMeta.length; i++) {
            const m = slotMeta[i];
            if (x >= m.x && x <= m.x + m.w) {
                if (i < dockModel.count && dockModel.get(i).isSeparator)
                    return -1;
                return i;
            }
        }
        return -1;
    }

    function iconFor(iconName): string {
        if (!iconName)
            return Quickshell.iconPath("application-x-executable");
        if (iconName.startsWith("/"))
            return Qt.resolvedUrl("file://" + iconName);
        return Quickshell.iconPath(iconName, "application-x-executable");
    }

    function smoothStep(x): real {
        const t = Math.max(0.0, Math.min(1.0, x));
        return t * t * (3.0 - 2.0 * t);
    }

    function showNow(pinMode): void {
        hideTimer.stop();
        if (pinMode)
            pinnedOpen = !pinnedOpen;
        dockShown = true;
        refreshRequested();
    }

    function hideNow(): void {
        pinnedOpen = false;
        menuOpen = false;
        pointerActive = false;
        pointerX = -1000;
        hoveredIndex = -1;
        dockShown = false;
    }

    Timer {
        id: showTimer
        interval: 40
        onTriggered: {
            root.dockShown = true;
            root.refreshRequested();
            graceHideTimer.restart();
        }
    }

    Timer {
        id: graceHideTimer
        interval: 650
        onTriggered: {
            if (!root.pinnedOpen && !root.menuOpen && !zoneHover.hovered)
                root.hideNow();
        }
    }

    Timer {
        id: hideTimer
        interval: 280
        onTriggered: {
            if (!root.pinnedOpen && !root.menuOpen && !zoneHover.hovered) {
                root.pointerActive = false;
                root.hoveredIndex = -1;
                root.dockShown = false;
            }
        }
    }

    // Persistent pre-warmed Wayland surface: zero EGL re-creation lag on hover!
    PanelWindow {
        id: dockWin
        screen: root.targetScreen || Quickshell.screens[0]
        visible: true
        color: "transparent"

        WlrLayershell.namespace: "dock"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors.bottom: true
        margins.bottom: 0

        implicitWidth: Math.min(screen ? screen.width - 24 : 1860, Math.max(480, root.staticRowWidth + root.pillPadX * 2 + 88))
        implicitHeight: 156

        mask: Region {
            item: dockInteractiveZone
        }

        Item {
            id: dockStage
            anchors.fill: parent

            Item {
                id: dockInteractiveZone
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: (root.dockShown || root.menuOpen)
                    ? Math.min(dockWin.implicitWidth, dockCard.width + 44)
                    : Math.max(420, root.staticRowWidth)
                height: root.menuOpen ? 156 : (root.dockShown ? 114 : 6)

                HoverHandler {
                    id: zoneHover
                    onHoveredChanged: {
                        if (hovered) {
                            hideTimer.stop();
                            graceHideTimer.stop();
                            if (!root.dockShown && !root.menuOpen)
                                showTimer.restart();
                        } else {
                            showTimer.stop();
                            if (!root.pinnedOpen && !root.menuOpen && root.dockShown) {
                                root.pointerActive = false;
                                root.hoveredIndex = -1;
                                hideTimer.restart();
                            }
                        }
                    }
                }
            }

            // Static lightweight depth halo behind dockCard
            Rectangle {
                visible: dockCard.visible
                anchors.fill: dockCard
                anchors.margins: -3
                radius: dockCard.radius + 3
                color: "#22000000"
                opacity: dockCard.slideAlpha
            }

            Rectangle {
                id: dockCard
                property real slideOffset: (root.dockShown || root.menuOpen) ? 0 : (root.barH + root.dockBottomGap + 18)
                readonly property real slideAlpha: (root.dockShown || root.menuOpen) ? 1.0 : 0.0

                Behavior on slideOffset {
                    NumberAnimation {
                        duration: (root.dockShown || root.menuOpen) ? 165 : 190
                        easing.type: (root.dockShown || root.menuOpen) ? Easing.OutCubic : Easing.InCubic
                    }
                }

                visible: root.dockShown || root.menuOpen || slideOffset < (root.barH + root.dockBottomGap + 16)
                anchors.horizontalCenter: parent.horizontalCenter
                y: (dockStage.height - height - root.dockBottomGap) + slideOffset
                width: root.staticRowWidth + root.pillPadX * 2
                height: root.barH
                radius: 20
                color: "#BC1A1A1E"
                border.width: 1
                border.color: "#42FFFFFF"

                // Top specular glass highlight
                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.topMargin: 1
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    height: 1
                    color: "#2CFFFFFF"
                }

                Item {
                    id: iconsArea
                    anchors.centerIn: parent
                    width: root.staticRowWidth
                    height: root.barH

                    Row {
                        id: iconsRow
                        anchors.fill: parent
                        spacing: 0

                        Repeater {
                            model: dockModel

                            delegate: Item {
                                id: slotItem
                                required property int index
                                required property string itemId
                                required property string desktopFile
                                required property string appName
                                required property string iconName
                                required property bool isPinned
                                required property bool isRunning
                                required property bool isActive
                                required property string address
                                required property string workspace
                                required property bool isSeparator

                                readonly property real slotCx: (index < root.slotMeta.length && root.slotMeta[index]) ? root.slotMeta[index].cx : (index * root.slotW + root.slotW * 0.5)
                                readonly property real dx: (!isSeparator && root.pointerX > -500 && !root.menuOpen)
                                    ? Math.abs(root.pointerX - slotCx)
                                    : 999.0
                                readonly property real mag: ((dx < 105) ? root.smoothStep(1.0 - dx / 105.0) : 0.0) * root.hoverGain

                                // Smooth horizontal neighbor spread without touching layout width
                                readonly property real spreadX: {
                                    if (isSeparator || root.pointerX < -500 || root.menuOpen || root.hoverGain <= 0.001)
                                        return 0.0;
                                    const diff = slotCx - root.pointerX;
                                    const absD = Math.abs(diff);
                                    if (absD < 4 || absD > 125)
                                        return 0.0;
                                    const bell = root.smoothStep(1.0 - absD / 125.0);
                                    return (diff > 0 ? 1 : -1) * 7.5 * bell * Math.min(1.0, absD / 28.0) * root.hoverGain;
                                }

                                width: isSeparator ? root.sepW : root.slotW
                                height: root.barH

                                // Vertical Divider
                                Rectangle {
                                    visible: slotItem.isSeparator
                                    anchors.centerIn: parent
                                    width: 1
                                    height: 34
                                    radius: 1
                                    color: "#36FFFFFF"
                                }

                                // Floating App Name Tooltip Pill
                                Rectangle {
                                    visible: !slotItem.isSeparator && slotItem.index === root.hoveredIndex && root.dockShown && !root.menuOpen
                                    anchors.bottom: parent.top
                                    anchors.bottomMargin: Math.round(14 + 12 * slotItem.mag)
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.horizontalCenterOffset: slotItem.spreadX
                                    radius: 7
                                    color: "#DE1F1F24"
                                    border.width: 1
                                    border.color: "#3CFFFFFF"
                                    implicitWidth: tipLbl.implicitWidth + 16
                                    implicitHeight: 24
                                    z: 30

                                    Text {
                                        id: tipLbl
                                        anchors.centerIn: parent
                                        text: slotItem.appName
                                        font.family: "Inter"
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        color: "#F5F5F7"
                                    }
                                }

                                // Pure GPU-scaled 64x64 Icon (never reallocates texture during hover)
                                Item {
                                    id: iconWrap
                                    visible: !slotItem.isSeparator
                                    width: 64
                                    height: 64
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 9

                                    transform: [
                                        Scale {
                                            origin.x: 32
                                            origin.y: 64
                                            xScale: root.baseScale + (root.maxScale - root.baseScale) * slotItem.mag
                                            yScale: root.baseScale + (root.maxScale - root.baseScale) * slotItem.mag
                                        },
                                        Translate {
                                            x: slotItem.spreadX
                                            y: Math.round(-7 * slotItem.mag)
                                        }
                                    ]

                                    IconImage {
                                        anchors.fill: parent
                                        asynchronous: true
                                        implicitSize: 64
                                        source: root.iconFor(slotItem.iconName)
                                    }
                                }

                                // Running / Focused Indicator Dot
                                Rectangle {
                                    visible: !slotItem.isSeparator && slotItem.isRunning
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 3
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.horizontalCenterOffset: slotItem.spreadX
                                    width: slotItem.isActive ? 12 : 5
                                    height: 4
                                    radius: 2
                                    color: slotItem.isActive ? "#FFFFFFFF" : "#C4EBEBF5"

                                    Behavior on width {
                                        NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                                    }
                                }
                            }
                        }
                    }

                    // Single Unified MouseArea across all slots: zero MouseArea enter/leave battles
                    MouseArea {
                        id: dockPointer
                        anchors.fill: parent
                        anchors.topMargin: -22
                        anchors.bottomMargin: -root.dockBottomGap
                        anchors.leftMargin: -12
                        anchors.rightMargin: -12
                        hoverEnabled: true
                        cursorShape: root.hoveredIndex >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton

                        onPositionChanged: mouse => {
                            hideTimer.stop();
                            graceHideTimer.stop();
                            const lx = mouse.x - 12;
                            root.pointerActive = true;
                            root.pointerX = lx;
                            root.hoveredIndex = root._indexAtX(lx);
                        }

                        onEntered: {
                            hideTimer.stop();
                            graceHideTimer.stop();
                            root.pointerActive = true;
                        }

                        onExited: {
                            root.pointerActive = false;
                            root.hoveredIndex = -1;
                            if (!root.pinnedOpen && !root.menuOpen && !zoneHover.hovered)
                                hideTimer.restart();
                        }

                        onClicked: mouse => {
                            const lx = mouse.x - 12;
                            const idx = root._indexAtX(lx);
                            if (idx < 0 || idx >= dockModel.count) {
                                root.menuOpen = false;
                                return;
                            }
                            const it = dockModel.get(idx);
                            if (mouse.button === Qt.RightButton) {
                                const cx = (idx < root.slotMeta.length) ? root.slotMeta[idx].cx : (idx * root.slotW + 27);
                                const mappedX = dockCard.x + root.pillPadX + cx - ctxMenu.width * 0.5;
                                root.menuItem = {
                                    desktopFile: it.desktopFile,
                                    appName: it.appName,
                                    isPinned: it.isPinned,
                                    isRunning: it.isRunning,
                                    address: it.address,
                                };
                                root.menuX = Math.max(8, Math.min(dockStage.width - ctxMenu.width - 8, mappedX));
                                root.menuOpen = true;
                                return;
                            }
                            root.menuOpen = false;
                            root.launchRequested(it.desktopFile, it.address, it.workspace);
                        }
                    }
                }
            }

            // Frosted Context Menu (Pin / Unpin / Close Window)
            Rectangle {
                id: ctxMenu
                visible: root.menuOpen && !!root.menuItem
                x: root.menuX
                y: Math.max(4, dockCard.y - height - 8)
                width: 168
                height: ctxCol.implicitHeight + 12
                radius: 11
                color: "#EB202026"
                border.width: 1
                border.color: "#44FFFFFF"
                z: 50

                ColumnLayout {
                    id: ctxCol
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 2

                    Rectangle {
                        visible: !!(root.menuItem && root.menuItem.desktopFile)
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 6
                        color: pinHover.containsMouse ? "#D90A84FF" : "transparent"

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            text: (root.menuItem && root.menuItem.isPinned) ? "Unpin from Dock" : "Keep in Dock"
                            font.family: "Inter"
                            font.pixelSize: 12
                            color: "#F5F5F7"
                        }

                        MouseArea {
                            id: pinHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.menuItem && root.menuItem.desktopFile)
                                    root.pinToggled(root.menuItem.desktopFile, !root.menuItem.isPinned);
                                root.menuOpen = false;
                            }
                        }
                    }

                    Rectangle {
                        visible: !!(root.menuItem && root.menuItem.isRunning && root.menuItem.address)
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 6
                        color: quitHover.containsMouse ? "#CCFF453A" : "transparent"

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            text: "Close Window"
                            font.family: "Inter"
                            font.pixelSize: 12
                            color: quitHover.containsMouse ? "#FFFFFFFF" : "#FFFF8A80"
                        }

                        MouseArea {
                            id: quitHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.menuItem && root.menuItem.address)
                                    root.closeWindowRequested(root.menuItem.address);
                                root.menuOpen = false;
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 26
                        radius: 6
                        color: cancelHover.containsMouse ? "#24FFFFFF" : "transparent"

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            text: "Dismiss"
                            font.family: "Inter"
                            font.pixelSize: 12
                            color: "#99EBEBF5"
                        }

                        MouseArea {
                            id: cancelHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.menuOpen = false
                        }
                    }
                }
            }
        }
    }
}
