import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// macOS-style Notification Center — top-right glass drawer.
PanelWindow {
    id: root

    property bool ncOpen: false
    property var  ncItems: []
    property bool dndOn: false
    property var  targetScreen: null
    property int  calMonthOffset: 0

    readonly property var calData: {
        const now = new Date();
        const target = new Date(now.getFullYear(), now.getMonth() + calMonthOffset, 1);
        const yr = target.getFullYear();
        const mo = target.getMonth();
        const firstDow = target.getDay();
        const daysInMonth = new Date(yr, mo + 1, 0).getDate();
        const cells = [];
        for (let i = 0; i < firstDow; i++) cells.push({ day: 0, today: false });
        for (let d = 1; d <= daysInMonth; d++) {
            const isToday = (yr === now.getFullYear() && mo === now.getMonth() && d === now.getDate());
            cells.push({ day: d, today: isToday });
        }
        return {
            title: Qt.formatDate(target, "MMMM yyyy"),
            cells: cells
        };
    }

    signal dismissAll()
    signal dismissOne(int index)
    signal toggleDnd()
    signal requestRefresh()
    signal closeRequested()

    screen: root.targetScreen || Quickshell.screens[0]
    visible: ncOpen
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "notifcenter"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: ncOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors {
        top:   true
        right: true
    }
    margins.top: 42
    margins.right: 10

    implicitWidth: 360
    implicitHeight: Math.min(640, screen.height - 56)

    HyprlandFocusGrab {
        active: root.ncOpen
        windows: [root]
        onCleared: root.closeRequested()
    }

    Rectangle {
        id: panel
        anchors.fill: parent
        radius: 18
        clip: true
        color: "#B416161A"
        border.width: 1
        border.color: "#38FFFFFF"
        focus: true

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                root.closeRequested();
                event.accepted = true;
            }
        }

        // Top specular hairline
        Rectangle {
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
                topMargin: 1
                leftMargin: 18
                rightMargin: 18
            }
            height: 1
            color: "#22FFFFFF"
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // ── Header ────────────────────────────────────────────────
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 52

                Text {
                    anchors {
                        left: parent.left
                        verticalCenter: parent.verticalCenter
                        leftMargin: 18
                    }
                    text: "Notification Centre"
                    color: "#ffffff"
                    font { family: "Inter"; pixelSize: 15; weight: Font.DemiBold }
                }

                // DND moon button
                Rectangle {
                    id: dndBtn
                    anchors {
                        right: clearBtn.left
                        verticalCenter: parent.verticalCenter
                        rightMargin: 8
                    }
                    width: 28
                    height: 28
                    radius: 14
                    color: root.dndOn ? "#febc2e" : Qt.rgba(1, 1, 1, 0.12)

                    Text {
                        anchors.centerIn: parent
                        text: root.dndOn ? "󰂛" : "󰂚"
                        color: root.dndOn ? "#1c1c1e" : "#EBEBF5"
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 14 }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.toggleDnd()
                    }
                }

                // Clear all button
                Rectangle {
                    id: clearBtn
                    anchors {
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        rightMargin: 14
                    }
                    width: 56
                    height: 26
                    radius: 13
                    color: Qt.rgba(1, 1, 1, 0.12)

                    Text {
                        anchors.centerIn: parent
                        text: "Clear"
                        color: "#d0d0dc"
                        font { family: "Inter"; pixelSize: 12; weight: Font.Medium }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.dismissAll()
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Qt.rgba(1, 1, 1, 0.08)
            }

            // ── Notification list ─────────────────────────────────────
            ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                ScrollBar.vertical.policy: ScrollBar.AsNeeded
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                Column {
                    width: panel.width - 24
                    x: 12
                    spacing: 8

                    Item { width: 1; height: 4 }

                    Item {
                        width: panel.width - 24
                        height: 110
                        visible: root.ncItems.length === 0

                        Column {
                            anchors.centerIn: parent
                            spacing: 6

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "󰂚"
                                color: Qt.rgba(1, 1, 1, 0.35)
                                font { family: "JetBrainsMono Nerd Font"; pixelSize: 28 }
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "No Notifications"
                                color: "#888898"
                                font { family: "Inter"; pixelSize: 13; weight: Font.Medium }
                            }
                        }
                    }

                    Repeater {
                        model: root.ncItems
                        delegate: NotifCard {
                            required property var modelData
                            required property int index
                            width: panel.width - 24
                            notif: modelData
                            onDismiss: root.dismissOne(index)
                        }
                    }

                    // macOS Month Calendar Card (below notifications, like macOS Notification Centre)
                    Rectangle {
                        width: panel.width - 24
                        height: calCol.implicitHeight + 20
                        radius: 15
                        color: Qt.rgba(1, 1, 1, 0.075)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.12)

                        ColumnLayout {
                            id: calCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    text: root.calData.title
                                    color: "#F5F5F7"
                                    font { family: "Inter"; pixelSize: 13; weight: Font.DemiBold }
                                }
                                Rectangle {
                                    width: 22; height: 22; radius: 11; color: Qt.rgba(1, 1, 1, 0.10)
                                    Text { anchors.centerIn: parent; text: "‹"; color: "#EBEBF5"; font.pixelSize: 14 }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.calMonthOffset-- }
                                }
                                Rectangle {
                                    width: 22; height: 22; radius: 11; color: Qt.rgba(1, 1, 1, 0.10)
                                    Text { anchors.centerIn: parent; text: "›"; color: "#EBEBF5"; font.pixelSize: 14 }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.calMonthOffset++ }
                                }
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 7
                                rowSpacing: 2
                                columnSpacing: 2

                                Repeater {
                                    model: ["S", "M", "T", "W", "T", "F", "S"]
                                    delegate: Item {
                                        required property string modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 16
                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData
                                            color: Qt.rgba(1, 1, 1, 0.45)
                                            font { family: "Inter"; pixelSize: 10; weight: Font.DemiBold }
                                        }
                                    }
                                }

                                Repeater {
                                    model: root.calData.cells
                                    delegate: Item {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 24
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 22; height: 22; radius: 11
                                            color: modelData.today ? "#FF0A84FF" : "transparent"
                                            Text {
                                                anchors.centerIn: parent
                                                visible: modelData.day > 0
                                                text: modelData.day
                                                color: modelData.today ? "#FFFFFF" : "#EBEBF5"
                                                font { family: "Inter"; pixelSize: 11; weight: modelData.today ? Font.Bold : Font.Normal }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Item { width: 1; height: 10 }
                }
            }
        }
    }
}
