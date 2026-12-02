import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import SddmComponents 2.0

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: "#0e0e14"

    property int sessionIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
    property int userIndex: userModel.lastIndex >= 0 ? userModel.lastIndex : 0
    property string errorText: ""

    // Background wallpaper
    Image {
        anchors.fill: parent
        source: config.Background || "wall.jpg"
        fillMode: Image.PreserveAspectCrop
        cache: true
    }

    // Subtle dark scrim
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0.05, 0.05, 0.08, 0.40)
    }

    // Top-center macOS Clock & Date
    Column {
        anchors {
            top: parent.top
            topMargin: Math.round(parent.height * 0.11)
            horizontalCenter: parent.horizontalCenter
        }
        spacing: 2

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            color: Qt.rgba(1, 1, 1, 0.88)
            font { family: config.Font || "Inter"; pixelSize: 22; weight: Font.Medium }
            text: Qt.formatDate(clockTick.now, "dddd, d MMMM")
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            color: "#ffffff"
            font { family: config.Font || "Inter"; pixelSize: 96; weight: Font.Bold; letterSpacing: -2 }
            text: Qt.formatTime(clockTick.now, "hh:mm")
        }
    }

    Timer {
        id: clockTick
        property date now: new Date()
        interval: 1000
        running: true
        repeat: true
        onTriggered: now = new Date()
    }

    // Bottom-center Avatar + Username + Password Pill
    Column {
        anchors {
            bottom: parent.bottom
            bottomMargin: Math.round(parent.height * 0.12)
            horizontalCenter: parent.horizontalCenter
        }
        spacing: 14

        // Circular Avatar
        Rectangle {
            width: 84
            height: 84
            radius: 42
            anchors.horizontalCenter: parent.horizontalCenter
            color: Qt.rgba(1, 1, 1, 0.14)
            border.color: Qt.rgba(1, 1, 1, 0.35)
            border.width: 2

            Item {
                anchors.fill: parent
                anchors.margins: 2
                visible: avatarImg.status === Image.Ready

                Image {
                    id: avatarImg
                    anchors.fill: parent
                    source: config.Avatar || "face.jpg"
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    visible: false
                }

                Rectangle {
                    id: avatarMask
                    anchors.fill: parent
                    radius: width / 2
                    visible: false
                    layer.enabled: true
                }

                MultiEffect {
                    anchors.fill: avatarImg
                    source: avatarImg
                    maskEnabled: true
                    maskSource: avatarMask
                }
            }

            Text {
                anchors.centerIn: parent
                visible: avatarImg.status !== Image.Ready
                text: (userNameLabel.text || "U").charAt(0).toUpperCase()
                color: "#ffffff"
                font { family: config.Font || "Inter"; pixelSize: 32; weight: Font.DemiBold }
            }
        }

        // Username (click to cycle users if multiple)
        Text {
            id: userNameLabel
            anchors.horizontalCenter: parent.horizontalCenter
            text: userModel.data(userModel.index(root.userIndex, 0), Qt.UserRole + 1) || userModel.lastUser || "User"
            color: "#ffffff"
            font { family: config.Font || "Inter"; pixelSize: 16; weight: Font.DemiBold }

            MouseArea {
                anchors.fill: parent
                cursorShape: userModel.rowCount() > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                    if (userModel.rowCount() > 1)
                        root.userIndex = (root.userIndex + 1) % userModel.rowCount();
                }
            }
        }

        // Frosted Password Pill
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 236
            height: 36
            radius: 18
            color: Qt.rgba(1, 1, 1, 0.18)
            border.color: root.errorText !== "" ? "#ff5f57" : Qt.rgba(1, 1, 1, 0.28)
            border.width: 1

            TextInput {
                id: passwordInput
                anchors {
                    left: parent.left
                    right: loginBtn.left
                    verticalCenter: parent.verticalCenter
                    leftMargin: 16
                    rightMargin: 8
                }
                color: "#ffffff"
                echoMode: TextInput.Password
                passwordCharacter: "•"
                font { family: config.Font || "Inter"; pixelSize: 14 }
                focus: true
                clip: true

                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    text: "Enter Password"
                    color: Qt.rgba(1, 1, 1, 0.58)
                    font { family: config.Font || "Inter"; pixelSize: 13 }
                    visible: passwordInput.text.length === 0
                }

                Keys.onReturnPressed: sddm.login(userNameLabel.text, passwordInput.text, root.sessionIndex)
                Keys.onEnterPressed:  sddm.login(userNameLabel.text, passwordInput.text, root.sessionIndex)
            }

            Rectangle {
                id: loginBtn
                anchors {
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    rightMargin: 5
                }
                width: 26
                height: 26
                radius: 13
                visible: passwordInput.text.length > 0
                color: Qt.rgba(1, 1, 1, 0.28)

                Text {
                    anchors.centerIn: parent
                    text: "→"
                    color: "#ffffff"
                    font { family: config.Font || "Inter"; pixelSize: 14; weight: Font.Bold }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: sddm.login(userNameLabel.text, passwordInput.text, root.sessionIndex)
                }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.errorText !== "" ? root.errorText : "Press Enter to Unlock"
            color: root.errorText !== "" ? "#ff8a80" : Qt.rgba(1, 1, 1, 0.6)
            font { family: config.Font || "Inter"; pixelSize: 11 }
        }
    }

    // Bottom-right Power & Session Controls
    Row {
        anchors {
            bottom: parent.bottom
            right: parent.right
            margins: 28
        }
        spacing: 14

        // Session pill
        Rectangle {
            height: 28
            width: sessionText.implicitWidth + 24
            radius: 14
            color: Qt.rgba(1, 1, 1, 0.14)

            Text {
                id: sessionText
                anchors.centerIn: parent
                color: "#ffffff"
                font { family: config.Font || "Inter"; pixelSize: 12 }
                text: sessionModel.data(sessionModel.index(root.sessionIndex, 0), Qt.UserRole + 1) || "Hyprland"
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (sessionModel.rowCount() > 0)
                        root.sessionIndex = (root.sessionIndex + 1) % sessionModel.rowCount();
                }
            }
        }

        // Sleep
        Rectangle {
            width: 28; height: 28; radius: 14
            color: Qt.rgba(1, 1, 1, 0.14)
            visible: sddm.canSuspend
            Text { anchors.centerIn: parent; text: "☾"; color: "#ffffff"; font.pixelSize: 13 }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sddm.suspend() }
        }

        // Restart
        Rectangle {
            width: 28; height: 28; radius: 14
            color: Qt.rgba(1, 1, 1, 0.14)
            visible: sddm.canReboot
            Text { anchors.centerIn: parent; text: "↻"; color: "#ffffff"; font.pixelSize: 14 }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sddm.reboot() }
        }

        // Shut Down
        Rectangle {
            width: 28; height: 28; radius: 14
            color: Qt.rgba(1, 1, 1, 0.14)
            visible: sddm.canPowerOff
            Text { anchors.centerIn: parent; text: "⏻"; color: "#ffffff"; font.pixelSize: 13 }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sddm.powerOff() }
        }
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            root.errorText = "Incorrect password";
            passwordInput.text = "";
            passwordInput.forceActiveFocus();
        }
    }

    Component.onCompleted: passwordInput.forceActiveFocus()
}
