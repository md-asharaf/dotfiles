import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam

// macOS Sequoia-style Lock Screen using WlSessionLock + PAM.
Scope {
    id: root

    property string buffer: ""
    property string errorMsg: ""
    property bool   checking: false
    property int    shakeTick: 0

    readonly property string userName: Quickshell.env("USER") || "User"
    readonly property string homeDir:  Quickshell.env("HOME") || ""

    Timer {
        id: clockTimer
        property date now: new Date()
        interval: 1000
        running: sessionLock.locked
        repeat: true
        onTriggered: now = new Date()
    }

    WlSessionLock {
        id: sessionLock

        WlSessionLockSurface {
            id: surface

            Item {
                anchors.fill: parent
                focus: true

                Keys.onPressed: event => {
                    if (root.checking) return;

                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (root.buffer.length > 0) {
                            root.checking = true;
                            root.errorMsg = "";
                            pam.start();
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Escape) {
                        root.buffer = "";
                        root.errorMsg = "";
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Backspace) {
                        if (event.modifiers & Qt.ControlModifier)
                            root.buffer = "";
                        else
                            root.buffer = root.buffer.slice(0, -1);
                        root.errorMsg = "";
                        event.accepted = true;
                    } else if (event.text && /^[^\x00-\x1F\x7F-\x9F]+$/.test(event.text)) {
                        root.buffer += event.text;
                        root.errorMsg = "";
                        event.accepted = true;
                    }
                }

                // Wallpaper background + macOS Gaussian blur
                Image {
                    id: bgImg
                    anchors.fill: parent
                    source: "file://" + root.homeDir + "/Pictures/Wallpapers/Ml4W/arch2.jpg"
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: false
                }

                MultiEffect {
                    anchors.fill: bgImg
                    source: bgImg
                    blurEnabled: true
                    blur: 0.72
                    blurMax: 48
                }

                // Subtle macOS dark scrim
                Rectangle {
                    anchors.fill: parent
                    color: Qt.rgba(0.05, 0.05, 0.08, 0.42)
                }

                // Top-center macOS Date & Clock
                Column {
                    anchors {
                        top: parent.top
                        topMargin: Math.round(parent.height * 0.11)
                        horizontalCenter: parent.horizontalCenter
                    }
                    spacing: 2

                    Text {
                        id: dateText
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: Qt.rgba(1, 1, 1, 0.88)
                        font { family: "Inter"; pixelSize: 22; weight: Font.Medium }
                        text: Qt.formatDate(clockTimer.now, "dddd, d MMMM")
                    }

                    Text {
                        id: timeText
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: "#ffffff"
                        font { family: "Inter"; pixelSize: 96; weight: Font.Bold; letterSpacing: -2 }
                        text: Qt.formatTime(clockTimer.now, "hh:mm")
                    }
                }

                Item { width: 1; height: 1 }

                // Bottom-center Avatar + Username + Password Pill
                Column {
                    anchors {
                        bottom: parent.bottom
                        bottomMargin: Math.round(parent.height * 0.11)
                        horizontalCenter: parent.horizontalCenter
                    }
                    spacing: 14

                    // Circular Avatar
                    Item {
                        width: 84
                        height: 84
                        anchors.horizontalCenter: parent.horizontalCenter

                        Rectangle {
                            anchors.fill: parent
                            radius: 42
                            color: Qt.rgba(1, 1, 1, 0.14)
                            border.color: Qt.rgba(1, 1, 1, 0.35)
                            border.width: 2
                            clip: true

                            Image {
                                anchors.fill: parent
                                anchors.margins: 2
                                source: "file://" + root.homeDir + "/.face"
                                fillMode: Image.PreserveAspectCrop
                                visible: status === Image.Ready
                                layer.enabled: true
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: parent.children[0].status !== Image.Ready
                                text: root.userName.charAt(0).toUpperCase()
                                color: "#ffffff"
                                font { family: "Inter"; pixelSize: 32; weight: Font.DemiBold }
                            }
                        }
                    }

                    // Username
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.userName
                        color: "#ffffff"
                        font { family: "Inter"; pixelSize: 16; weight: Font.DemiBold }
                    }

                    // Frosted Password Pill
                    Rectangle {
                        id: pwdPill
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 236
                        height: 36
                        radius: 18
                        color: Qt.rgba(1, 1, 1, 0.18)
                        border.color: root.errorMsg !== "" ? "#ff5f57" : Qt.rgba(1, 1, 1, 0.28)
                        border.width: 1

                        property real shakeOffset: 0
                        transform: Translate { x: pwdPill.shakeOffset }

                        SequentialAnimation {
                            id: shakeAnim
                            NumberAnimation { target: pwdPill; property: "shakeOffset"; to: -10; duration: 45 }
                            NumberAnimation { target: pwdPill; property: "shakeOffset"; to: 10;  duration: 55 }
                            NumberAnimation { target: pwdPill; property: "shakeOffset"; to: -7;  duration: 45 }
                            NumberAnimation { target: pwdPill; property: "shakeOffset"; to: 7;   duration: 45 }
                            NumberAnimation { target: pwdPill; property: "shakeOffset"; to: 0;   duration: 40 }
                        }

                        Connections {
                            target: root
                            function onShakeTickChanged() {
                                if (root.shakeTick > 0) shakeAnim.restart();
                            }
                        }

                        Text {
                            anchors {
                                left: parent.left
                                right: submitBtn.left
                                verticalCenter: parent.verticalCenter
                                leftMargin: 16
                                rightMargin: 8
                            }
                            elide: Text.ElideLeft
                            color: root.buffer.length > 0 ? "#ffffff" : Qt.rgba(1, 1, 1, 0.58)
                            font { family: "Inter"; pixelSize: 13; letterSpacing: root.buffer.length > 0 ? 3 : 0 }
                            text: root.buffer.length > 0 ? "•".repeat(root.buffer.length) : (root.checking ? "Unlocking..." : "Enter Password")
                        }

                        // Submit arrow button
                        Rectangle {
                            id: submitBtn
                            anchors {
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                                rightMargin: 5
                            }
                            width: 26
                            height: 26
                            radius: 13
                            visible: root.buffer.length > 0 && !root.checking
                            color: Qt.rgba(1, 1, 1, 0.28)

                            Text {
                                anchors.centerIn: parent
                                text: "→"
                                color: "#ffffff"
                                font { family: "Inter"; pixelSize: 14; weight: Font.Bold }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.buffer.length > 0 && !root.checking) {
                                        root.checking = true;
                                        root.errorMsg = "";
                                        pam.start();
                                    }
                                }
                            }
                        }
                    }

                    // Error / hint text
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.errorMsg !== "" ? root.errorMsg : "Type password and press Enter"
                        color: root.errorMsg !== "" ? "#ff8a80" : Qt.rgba(1, 1, 1, 0.6)
                        font { family: "Inter"; pixelSize: 11 }
                    }
                }
            }
        }
    }

    PamContext {
        id: pam
        config: "passwd"
        configDirectory: Quickshell.shellDir + "/pam.d"

        onResponseRequiredChanged: {
            if (!responseRequired) return;
            respond(root.buffer);
            root.buffer = "";
        }

        onCompleted: res => {
            root.checking = false;
            if (res === PamResult.Success) {
                root.errorMsg = "";
                sessionLock.locked = false;
            } else {
                root.errorMsg = (res === PamResult.MaxTries) ? "Too many attempts" : "Incorrect password";
                root.shakeTick++;
            }
        }
    }

    IpcHandler {
        target: "maclock"
        function lock(): void {
            root.buffer = "";
            root.errorMsg = "";
            root.checking = false;
            clockTimer.now = new Date();
            sessionLock.locked = true;
        }
        function unlock(): void {
            sessionLock.locked = false;
        }
        function isLocked(): bool {
            return sessionLock.locked;
        }
    }
}
