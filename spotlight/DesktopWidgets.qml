import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Item {
    id: root

    property bool enabled: true
    property var targetScreen: null
    property var data: ({})

    signal requestRefresh()
    signal noteAction(string op, string id, string text)
    signal closeRequested()

    readonly property var weather: data.weather || ({})
    readonly property var clocks: data.clocks || []
    readonly property var notes: data.notes || []

    onEnabledChanged: {
        if (enabled)
            requestRefresh();
    }

    Timer {
        id: statsTick
        interval: 4000
        repeat: true
        running: root.enabled
        triggeredOnStart: true
        onTriggered: root.requestRefresh()
    }

    PanelWindow {
        id: deskWin
        screen: root.targetScreen || Quickshell.screens[0]
        visible: root.enabled
        color: "transparent"

        WlrLayershell.namespace: "widgets"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: root.enabled ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        anchors.top: true
        anchors.right: true
        margins.top: 42
        margins.right: 12

        implicitWidth: 304
        implicitHeight: cardsCol.implicitHeight + 8

        mask: Region {
            item: cardsCol
        }

        HyprlandFocusGrab {
            active: root.enabled
            windows: [deskWin]
            onCleared: root.closeRequested()
        }

        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape && root.enabled) {
                    root.closeRequested();
                    event.accepted = true;
                }
            }

            ColumnLayout {
                id: cardsCol
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 12

            // Card 1: Weather Glass Card
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: weatherCol.implicitHeight + 24
                radius: 18
                color: "#9E16161A"
                border.width: 1
                border.color: "#36FFFFFF"

                // Top glass specular line
                Rectangle {
                    anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                    anchors.topMargin: 1; anchors.leftMargin: 14; anchors.rightMargin: 14; height: 1; color: "#22FFFFFF"
                }

                ColumnLayout {
                    id: weatherCol
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 13
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 1
                            Text {
                                text: root.weather.city || "Weather"
                                font.family: "Inter"; font.pixelSize: 12; font.weight: Font.Medium; color: "#A8EBEBF5"
                            }
                            Text {
                                text: (root.weather.temp ?? "--") + "°"
                                font.family: "Inter Display"; font.pixelSize: 30; font.weight: Font.Bold; color: "#FFFFFFFF"
                            }
                            Text {
                                text: (root.weather.condition || "Syncing...") + " • Wind " + (root.weather.wind ?? 0) + " km/h"
                                font.family: "Inter"; font.pixelSize: 11; color: "#8CEBEBF5"
                                elide: Text.ElideRight
                            }
                        }

                        Text {
                            text: root.weather.icon || "🌤️"
                            font.pixelSize: 38
                        }
                    }

                    RowLayout {
                        visible: !!(root.weather.hourly && root.weather.hourly.length > 0)
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: root.weather.hourly || []
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 50
                                radius: 10
                                color: "#14FFFFFF"

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 1
                                    Text { Layout.alignment: Qt.AlignHCenter; text: modelData.time || ""; font.family: "Inter"; font.pixelSize: 10; color: "#80EBEBF5" }
                                    Text { Layout.alignment: Qt.AlignHCenter; text: modelData.icon || "🌤️"; font.pixelSize: 13 }
                                    Text { Layout.alignment: Qt.AlignHCenter; text: (modelData.temp ?? "--") + "°"; font.family: "Inter"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "#F5F5F7" }
                                }
                            }
                        }
                    }
                }
            }

            // Card 2: System Stats & World Clocks
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: sysCol.implicitHeight + 24
                radius: 18
                color: "#9E16161A"
                border.width: 1
                border.color: "#36FFFFFF"

                Rectangle {
                    anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                    anchors.topMargin: 1; anchors.leftMargin: 14; anchors.rightMargin: 14; height: 1; color: "#22FFFFFF"
                }

                ColumnLayout {
                    id: sysCol
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 13
                    spacing: 9

                    Text {
                        text: "System & World Clocks"
                        font.family: "Inter"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "#90EBEBF5"
                    }

                    // Vitals Row (CPU, RAM, Disk, Battery)
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        rowSpacing: 7
                        columnSpacing: 10

                        // CPU
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "CPU"; font.family: "Inter"; font.pixelSize: 11; color: "#9AEBEBF5" }
                                Item { Layout.fillWidth: true }
                                Text { text: (root.data.cpu ?? 0) + "%"; font.family: "Inter"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "#F5F5F7" }
                            }
                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 5; radius: 3; color: "#22FFFFFF"
                                Rectangle { width: parent.width * Math.min(1, (root.data.cpu ?? 0) / 100); height: parent.height; radius: 3; color: "#FF0A84FF" }
                            }
                        }

                        // RAM
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "RAM"; font.family: "Inter"; font.pixelSize: 11; color: "#9AEBEBF5" }
                                Item { Layout.fillWidth: true }
                                Text { text: (root.data.ramUsed ?? 0) + "/" + (root.data.ramTotal ?? 0) + "G"; font.family: "Inter"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "#F5F5F7" }
                            }
                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 5; radius: 3; color: "#22FFFFFF"
                                Rectangle { width: parent.width * Math.min(1, (root.data.ramPct ?? 0) / 100); height: parent.height; radius: 3; color: "#FF30D158" }
                            }
                        }

                        // Disk
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Disk"; font.family: "Inter"; font.pixelSize: 11; color: "#9AEBEBF5" }
                                Item { Layout.fillWidth: true }
                                Text { text: (root.data.diskFreeGb ?? 0) + "G free"; font.family: "Inter"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "#F5F5F7" }
                            }
                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 5; radius: 3; color: "#22FFFFFF"
                                Rectangle { width: parent.width * Math.min(1, (root.data.diskPct ?? 0) / 100); height: parent.height; radius: 3; color: "#FFBF5AF2" }
                            }
                        }

                        // Battery
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Battery"; font.family: "Inter"; font.pixelSize: 11; color: "#9AEBEBF5" }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: (root.data.batteryPct ?? -1) >= 0 ? (root.data.batteryPct + "%") : "AC"
                                    font.family: "Inter"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "#F5F5F7"
                                }
                            }
                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 5; radius: 3; color: "#22FFFFFF"
                                Rectangle {
                                    width: parent.width * Math.min(1, Math.max(0, (root.data.batteryPct ?? 100) / 100))
                                    height: parent.height; radius: 3; color: "#FFFF9F0A"
                                }
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: "#1CFFFFFF" }

                    // World Clocks Row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: root.clocks
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 42
                                radius: 10
                                color: "#14FFFFFF"

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 1
                                    Text { Layout.alignment: Qt.AlignHCenter; text: modelData.city; font.family: "Inter"; font.pixelSize: 10; color: "#80EBEBF5" }
                                    Text { Layout.alignment: Qt.AlignHCenter; text: modelData.time; font.family: "Inter Display"; font.pixelSize: 13; font.weight: Font.Bold; color: "#F5F5F7" }
                                }
                            }
                        }
                    }
                }
            }

            // Card 3: Interactive Quick To-Do Glass Card
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: todoCol.implicitHeight + 24
                radius: 18
                color: "#9E16161A"
                border.width: 1
                border.color: "#36FFFFFF"

                Rectangle {
                    anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                    anchors.topMargin: 1; anchors.leftMargin: 14; anchors.rightMargin: 14; height: 1; color: "#22FFFFFF"
                }

                ColumnLayout {
                    id: todoCol
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 13
                    spacing: 7

                    Text {
                        text: "Quick Notes & To-Do"
                        font.family: "Inter"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "#90EBEBF5"
                    }

                    // Inline add input
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 8
                        color: "#1AFFFFFF"
                        border.width: 1
                        border.color: noteInput.activeFocus ? "#660A84FF" : "#1EFFFFFF"

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 9
                            text: "Add task & press Enter..."
                            font.family: "Inter"; font.pixelSize: 11; color: "#58EBEBF5"
                            visible: noteInput.text.length === 0
                        }

                        TextInput {
                            id: noteInput
                            anchors.fill: parent
                            anchors.leftMargin: 9
                            anchors.rightMargin: 9
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: "Inter"; font.pixelSize: 11; color: "#F5F5F7"
                            clip: true

                            onAccepted: {
                                const txt = text.trim();
                                if (txt.length > 0) {
                                    root.noteAction("add", "", txt);
                                    text = "";
                                }
                            }
                        }
                    }

                    Repeater {
                        model: root.notes
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 7

                            Rectangle {
                                width: 15; height: 15; radius: 5
                                color: modelData.done ? "#FF0A84FF" : "transparent"
                                border.width: 1
                                border.color: modelData.done ? "#FF0A84FF" : "#66EBEBF5"
                                Text { anchors.centerIn: parent; visible: !!modelData.done; text: "✓"; font.pixelSize: 10; color: "#FFFFFF" }
                                MouseArea {
                                    anchors.fill: parent; anchors.margins: -3; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.noteAction("toggle", modelData.id, "")
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: modelData.text || ""
                                font.family: "Inter"; font.pixelSize: 12
                                font.strikeout: !!modelData.done
                                color: modelData.done ? "#66EBEBF5" : "#EAEAEF"
                                elide: Text.ElideRight
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.noteAction("toggle", modelData.id, "")
                                }
                            }

                            Text {
                                text: "×"
                                font.pixelSize: 14
                                color: delNoteHov.containsMouse ? "#FFFF6961" : "#55EBEBF5"
                                MouseArea {
                                    id: delNoteHov; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.noteAction("delete", modelData.id, "")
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
