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

    signal captureRequested(string mode)
    signal closeRequested()

    function trigger(mode): void {
        closeRequested();
        captureRequested(mode);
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
                    root.trigger("record_screen");
                    event.accepted = true;
                } else if (event.key === Qt.Key_G) {
                    root.trigger("record_region");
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
                        model: [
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
                            Layout.preferredHeight: 44
                            radius: 11
                            color: btnHov.containsMouse ? "#32FFFFFF" : "#18FFFFFF"

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 2
                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: modelData.icon
                                    color: modelData.mode === "record_screen" ? "#FF5F57" : "#F5F5F7"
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
