import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Item {
    id: root

    property bool open: false
    property var targetScreen: null
    property bool recording: false
    property bool recordingPaused: false

    signal captureRequested(string mode)
    signal stopRecordRequested()
    signal pauseRecordRequested()
    signal closeRequested()

    function trigger(mode): void {
        closeRequested();
        if (mode === "stop_record") {
            stopRecordRequested();
        } else if (mode === "pause_record") {
            pauseRecordRequested();
        } else {
            captureRequested(mode);
        }
    }

    PanelWindow {
        id: capWin
        screen: root.targetScreen || Quickshell.screens[0]
        visible: root.open
        color: "transparent"

        WlrLayershell.namespace: "capturebar"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        anchors.bottom: true
        margins.bottom: 64

        implicitWidth: capCard.width + 44
        implicitHeight: capCard.height + 44

        mask: Region {
            item: capCard
        }

        HyprlandFocusGrab {
            active: root.open
            windows: [capWin]
            onCleared: root.closeRequested()
        }

        Item {
            anchors.fill: parent
            focus: true

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    root.closeRequested();
                    event.accepted = true;
                } else if (event.key === Qt.Key_R) {
                    root.trigger("region");
                    event.accepted = true;
                } else if (event.key === Qt.Key_F) {
                    root.trigger("fullscreen");
                    event.accepted = true;
                } else if (event.key === Qt.Key_W) {
                    root.trigger("window");
                    event.accepted = true;
                } else if (event.key === Qt.Key_A) {
                    root.trigger("annotate");
                    event.accepted = true;
                } else if (event.key === Qt.Key_O || event.key === Qt.Key_T) {
                    root.trigger("ocr");
                    event.accepted = true;
                } else if (event.key === Qt.Key_C) {
                    root.trigger("color");
                    event.accepted = true;
                } else if (event.key === Qt.Key_V) {
                    root.trigger(root.recording ? "stop_record" : "record_screen");
                    event.accepted = true;
                } else if (event.key === Qt.Key_G) {
                    if (!root.recording)
                        root.trigger("record_region");
                    event.accepted = true;
                } else if (event.key === Qt.Key_P && root.recording) {
                    root.trigger("pause_record");
                    event.accepted = true;
                }
            }

            Rectangle {
                id: shadowSrc
                anchors.fill: capCard
                radius: capCard.radius
                color: "#FF1D1D21"
                visible: false
            }

            MultiEffect {
                source: shadowSrc
                anchors.fill: shadowSrc
                shadowEnabled: true
                shadowBlur: 0.78
                shadowVerticalOffset: 8
                shadowHorizontalOffset: 0
                shadowColor: "#70000000"
            }

            Rectangle {
                id: capCard
                anchors.centerIn: parent
                width: capRow.implicitWidth + 24
                height: 60
                radius: 18
                color: "#CA1A1A1F"
                border.width: 1
                border.color: "#44FFFFFF"

                // Top specular glass rim
                Rectangle {
                    anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                    anchors.topMargin: 1; anchors.leftMargin: 14; anchors.rightMargin: 14; height: 1; color: "#26FFFFFF"
                }

                RowLayout {
                    id: capRow
                    anchors.centerIn: parent
                    spacing: 6

                    Repeater {
                        model: root.recording
                            ? [
                                { mode: "region", icon: "󰆞", label: "Region", hint: "R" },
                                { mode: "fullscreen", icon: "󰍹", label: "Screen", hint: "F" },
                                { mode: "window", icon: "󰖯", label: "Window", hint: "W" },
                                { mode: "annotate", icon: "󰏫", label: "Edit", hint: "A" },
                                { mode: "ocr", icon: "󰦨", label: "OCR Text", hint: "O" },
                                { mode: "color", icon: "󰌁", label: "Color", hint: "C" },
                                { mode: "pause_record", icon: root.recordingPaused ? "󰐊" : "󰏤", label: root.recordingPaused ? "Resume" : "Pause", hint: "P" },
                                { mode: "stop_record", icon: "󰓛", label: "Stop Rec", hint: "V" }
                            ]
                            : [
                                { mode: "region", icon: "󰆞", label: "Region", hint: "R" },
                                { mode: "fullscreen", icon: "󰍹", label: "Screen", hint: "F" },
                                { mode: "window", icon: "󰖯", label: "Window", hint: "W" },
                                { mode: "annotate", icon: "󰏫", label: "Edit", hint: "A" },
                                { mode: "ocr", icon: "󰦨", label: "OCR Text", hint: "O" },
                                { mode: "color", icon: "󰌁", label: "Color", hint: "C" },
                                { mode: "record_screen", icon: "󰑊", label: "Record", hint: "V" },
                                { mode: "record_region", icon: "󰻃", label: "Rec Area", hint: "G" }
                            ]

                        delegate: Rectangle {
                            required property var modelData
                            Layout.preferredWidth: 74
                            Layout.preferredHeight: 46
                            radius: 11
                            color: modelData.mode === "stop_record"
                                ? (btnHov.containsMouse ? "#55FF453A" : "#35FF453A")
                                : (btnHov.containsMouse ? "#32FFFFFF" : "#18FFFFFF")

                            Text {
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.topMargin: 3
                                anchors.rightMargin: 5
                                text: modelData.hint
                                font { family: "JetBrainsMono Nerd Font"; pixelSize: 9; weight: Font.Bold }
                                color: "#78EBEBF5"
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 2
                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: modelData.icon
                                    color: (modelData.mode === "record_screen" || modelData.mode === "stop_record")
                                        ? "#FF5F57"
                                        : (modelData.mode === "pause_record" ? "#FF9F0A" : "#F5F5F7")
                                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 16 }
                                }
                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: modelData.label
                                    font.family: "Inter"; font.pixelSize: 11; font.weight: Font.Medium; color: "#F5F5F7"
                                }
                            }

                            MouseArea {
                                id: btnHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.trigger(modelData.mode)
                            }
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 30
                        color: "#2CFFFFFF"
                    }

                    Rectangle {
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 44
                        radius: 11
                        color: clsHov.containsMouse ? "#38FF453A" : "transparent"
                        Text { anchors.centerIn: parent; text: "✕"; font.pixelSize: 13; color: "#C8EBEBF5" }
                        MouseArea {
                            id: clsHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.closeRequested()
                        }
                    }
                }
            }
        }
    }
}
