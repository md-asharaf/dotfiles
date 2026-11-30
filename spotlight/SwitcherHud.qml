import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

Item {
    id: root

    property bool open: false
    property var windows: []
    property int currentIndex: 0
    property var targetScreen: null

    signal focusRequested(string address, string workspace)
    signal closeWindowRequested(string address)
    signal dismissRequested()

    readonly property var selectedWindow: (currentIndex >= 0 && currentIndex < windows.length) ? windows[currentIndex] : null
    readonly property int tileWidth: 108
    readonly property int tileHeight: 110
    readonly property int tileSpacing: 8
    readonly property int dockPad: 14
    readonly property int shadowPad: 26

    readonly property int visibleCount: Math.max(1, Math.min(windows.length, 9))
    readonly property int cardWidth: Math.max(360, visibleCount * tileWidth + Math.max(0, visibleCount - 1) * tileSpacing + dockPad * 2)
    readonly property int cardHeight: tileHeight + dockPad * 2 + 44

    function step(delta): void {
        if (windows.length <= 0)
            return;
        currentIndex = (currentIndex + delta + windows.length) % windows.length;
        dockList.positionViewAtIndex(currentIndex, ListView.Contain);
    }

    function iconFor(iconName): string {
        if (!iconName)
            return Quickshell.iconPath("application-x-executable");
        if (iconName.startsWith("/"))
            return Qt.resolvedUrl("file://" + iconName);
        return Quickshell.iconPath(iconName, "application-x-executable");
    }

    onOpenChanged: {
        if (open)
            Qt.callLater(() => dockKeyItem.forceActiveFocus());
    }

    onCurrentIndexChanged: {
        if (currentIndex >= 0 && currentIndex < windows.length)
            dockList.positionViewAtIndex(currentIndex, ListView.Contain);
    }

    PanelWindow {
        id: win
        screen: root.targetScreen || Quickshell.screens[0]
        visible: root.open && root.windows.length > 0
        color: "transparent"

        WlrLayershell.namespace: "switcher"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        implicitWidth: root.cardWidth + root.shadowPad * 2
        implicitHeight: root.cardHeight + root.shadowPad * 2

        mask: Region {
            item: dockCard
        }

        Item {
            id: dockKeyItem
            anchors.fill: parent
            focus: true

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    root.dismissRequested();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
                    root.step(1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
                    root.step(-1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (root.selectedWindow)
                        root.focusRequested(root.selectedWindow.address, root.selectedWindow.workspace || "");
                    event.accepted = true;
                } else if (event.key === Qt.Key_Q || event.key === Qt.Key_W) {
                    if (root.selectedWindow)
                        root.closeWindowRequested(root.selectedWindow.address);
                    event.accepted = true;
                }
            }

            Rectangle {
                id: shadowSrc
                anchors.fill: dockCard
                radius: dockCard.radius
                color: "#FF1D1D21"
                visible: false
            }

            MultiEffect {
                source: shadowSrc
                anchors.fill: shadowSrc
                shadowEnabled: true
                shadowBlur: 0.78
                shadowVerticalOffset: 10
                shadowHorizontalOffset: 0
                shadowColor: "#6E000000"
            }

            Rectangle {
                id: dockCard
                x: root.shadowPad
                y: root.shadowPad
                width: root.cardWidth
                height: root.cardHeight
                radius: 22
                clip: true
                color: "#BA1C1C20"
                border.width: 1
                border.color: "#42FFFFFF"

                // Top specular rim
                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.topMargin: 1
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    height: 1
                    color: "#22FFFFFF"
                    z: 10
                }

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.tileHeight + root.dockPad * 2

                        ListView {
                            id: dockList
                            anchors.fill: parent
                            anchors.margins: root.dockPad
                            orientation: ListView.Horizontal
                            spacing: root.tileSpacing
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: root.windows

                            delegate: Item {
                                id: appTile
                                required property var modelData
                                required property int index

                                readonly property bool selected: index === root.currentIndex
                                width: root.tileWidth
                                height: root.tileHeight

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 14
                                    color: appTile.selected
                                        ? "#38EBEBF5"
                                        : (tileHover.containsMouse ? "#18FFFFFF" : "transparent")
                                    border.width: appTile.selected ? 1 : 0
                                    border.color: appTile.selected ? "#52FFFFFF" : "transparent"

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 5

                                        Item {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 54

                                            IconImage {
                                                anchors.centerIn: parent
                                                implicitSize: 50
                                                asynchronous: true
                                                source: root.iconFor(appTile.modelData.icon)
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: appTile.modelData.appName || ""
                                            font.family: "Inter"
                                            font.pixelSize: 12
                                            font.weight: appTile.selected ? Font.DemiBold : Font.Normal
                                            color: appTile.selected ? "#FFFFFFFF" : "#DCEBEBF5"
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: appTile.modelData.wsLabel || ""
                                            font.family: "Inter"
                                            font.pixelSize: 10
                                            color: appTile.selected ? "#DDEBEBF5" : "#6EEBEBF5"
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: tileHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                        onEntered: root.currentIndex = appTile.index
                                        onClicked: mouse => {
                                            if (mouse.button === Qt.MiddleButton)
                                                root.closeWindowRequested(appTile.modelData.address);
                                            else
                                                root.focusRequested(appTile.modelData.address, appTile.modelData.workspace || "");
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Bottom Active Window Title & Hints Bar
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: "#1EFFFFFF"
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 43

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 18
                            spacing: 12

                            Text {
                                Layout.fillWidth: true
                                text: root.selectedWindow ? (root.selectedWindow.title || root.selectedWindow.appName || "") : ""
                                font.family: "Inter"
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: "#EEF5F5F7"
                                elide: Text.ElideRight
                            }

                            Text {
                                text: "Q Close  •  Esc Cancel"
                                font.family: "Inter"
                                font.pixelSize: 11
                                color: "#75EBEBF5"
                            }
                        }
                    }
                }
            }
        }
    }
}
