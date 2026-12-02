import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam

Scope {
    id: root

    property int batteryPct: -1
    property bool batteryCharging: false

    signal sleepRequested()

    readonly property alias locked: sessionLock.locked

    property string lockWallpaperOverride: ""
    property string activeWallpaper: ""
    property string pendingSecret: ""
    property bool authPending: false
    property string errorText: ""

    readonly property string homeDir: Quickshell.env("HOME") || "/home/md-asharaf"
    readonly property string currentUser: Quickshell.env("USER") || "User"
    readonly property string effectiveWallpaper: {
        const chosen = lockWallpaperOverride || activeWallpaper;
        if (chosen) {
            if (chosen.startsWith("file://"))
                return chosen;
            if (chosen.startsWith("/"))
                return "file://" + chosen;
        }
        return Qt.resolvedUrl("sddm-macos-spotlight/wall.jpg");
    }
    readonly property string avatarSource: "file://" + root.homeDir + "/.face"

    function lockNow(): void {
        errorText = "";
        authPending = false;
        pendingSecret = "";
        lockWallFile.reload();
        desktopWallFile.reload();
        sessionLock.locked = true;
    }

    function unlockNow(): void {
        pendingSecret = "";
        authPending = false;
        errorText = "";
        if (passwd.active)
            passwd.abort();
        sessionLock.locked = false;
    }

    function submitPassword(raw): void {
        if (authPending || passwd.active)
            return;
        pendingSecret = raw;
        errorText = "";
        authPending = true;
        passwd.start();
    }

    FileView {
        id: lockWallFile
        path: root.homeDir + "/.local/state/spotlight/lock_wallpaper.txt"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.lockWallpaperOverride = text().trim()
        onLoadFailed: root.lockWallpaperOverride = ""
    }

    FileView {
        id: desktopWallFile
        path: root.homeDir + "/.local/state/caelestia/wallpaper/path.txt"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.activeWallpaper = text().trim()
        onLoadFailed: root.activeWallpaper = ""
    }

    PamContext {
        id: passwd
        config: "passwd"
        configDirectory: Quickshell.shellDir + "/pam.d"

        onMessageChanged: {
            if (message && (message.includes("locked") || message.includes("tries")))
                root.errorText = message;
        }

        onResponseRequiredChanged: {
            if (!responseRequired)
                return;
            respond(root.pendingSecret);
            root.pendingSecret = "";
        }

        onCompleted: res => {
            root.pendingSecret = "";
            root.authPending = false;
            if (res === PamResult.Success) {
                root.errorText = "";
                sessionLock.locked = false;
                return;
            }
            if (res === PamResult.MaxTries)
                root.errorText = root.errorText || "Too many failed attempts";
            else if (res === PamResult.Error)
                root.errorText = root.errorText || "Authentication error";
            else
                root.errorText = root.errorText || "Incorrect Password";
            root.unlockFailed();
            clearErrTimer.restart();
        }
    }

    signal unlockFailed()

    Timer {
        id: clearErrTimer
        interval: 3500
        onTriggered: root.errorText = ""
    }

    Timer {
        id: clockTick
        property date now: new Date()
        interval: 1000
        running: sessionLock.locked
        repeat: true
        onTriggered: now = new Date()
    }

    WlSessionLock {
        id: sessionLock

        onLockedChanged: {
            if (locked)
                clockTick.now = new Date();
        }

        WlSessionLockSurface {
            id: surface
            color: "#0e0e14"

            Image {
                id: bgImg
                anchors.fill: parent
                source: root.effectiveWallpaper
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: false
            }

            MultiEffect {
                anchors.fill: bgImg
                source: bgImg
                visible: bgImg.status === Image.Ready
                blurEnabled: true
                blur: 0.42
                blurMax: 44
                saturation: 0.08
            }

            // Fallback solid wallpaper if file is slow to decode
            Rectangle {
                anchors.fill: parent
                color: "#0e0e14"
                visible: bgImg.status !== Image.Ready
                z: -1
            }

            // Subtle macOS scrim for contrast
            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0.04, 0.04, 0.07, 0.36)
            }

            // Top-right Battery Pill
            Rectangle {
                anchors {
                    top: parent.top
                    right: parent.right
                    topMargin: 20
                    rightMargin: 24
                }
                visible: root.batteryPct >= 0
                height: 28
                width: batRow.implicitWidth + 20
                radius: 14
                color: Qt.rgba(1, 1, 1, 0.14)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.22)

                Row {
                    id: batRow
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        text: root.batteryCharging ? "⚡" : "🔋"
                        font.pixelSize: 12
                    }
                    Text {
                        text: root.batteryPct + "%"
                        color: "#F5F5F7"
                        font { family: "Inter"; pixelSize: 12; weight: Font.Medium }
                    }
                }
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
                    font { family: "Inter"; pixelSize: 22; weight: Font.Medium }
                    text: Qt.formatDate(clockTick.now, "dddd, d MMMM")
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: "#ffffff"
                    font { family: "Inter Display"; pixelSize: 96; weight: Font.Bold; letterSpacing: -2 }
                    text: Qt.formatTime(clockTick.now, "hh:mm")
                }
            }

            // Bottom-center Full-Rounded Avatar + Username + Password Pill
            Column {
                anchors {
                    bottom: parent.bottom
                    bottomMargin: Math.round(parent.height * 0.12)
                    horizontalCenter: parent.horizontalCenter
                }
                spacing: 14

                Rectangle {
                    width: 88
                    height: 88
                    radius: 44
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: Qt.rgba(1, 1, 1, 0.14)
                    border.color: Qt.rgba(1, 1, 1, 0.42)
                    border.width: 2

                    Item {
                        anchors.fill: parent
                        anchors.margins: 2
                        visible: avatarImg.status === Image.Ready

                        Image {
                            id: avatarImg
                            anchors.fill: parent
                            source: root.avatarSource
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
                        text: root.currentUser.charAt(0).toUpperCase()
                        color: "#ffffff"
                        font { family: "Inter"; pixelSize: 32; weight: Font.DemiBold }
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.currentUser
                    color: "#ffffff"
                    font { family: "Inter"; pixelSize: 16; weight: Font.DemiBold }
                }

                Rectangle {
                    id: pwdPill
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 248
                    height: 38
                    radius: 19
                    color: Qt.rgba(1, 1, 1, 0.18)
                    border.color: root.errorText !== "" ? "#FFFF5F57" : Qt.rgba(1, 1, 1, 0.30)
                    border.width: 1

                    property real shakeX: 0
                    transform: Translate { x: pwdPill.shakeX }

                    SequentialAnimation {
                        id: shakeAnim
                        NumberAnimation { target: pwdPill; property: "shakeX"; to: -10; duration: 45 }
                        NumberAnimation { target: pwdPill; property: "shakeX"; to: 10; duration: 45 }
                        NumberAnimation { target: pwdPill; property: "shakeX"; to: -7; duration: 45 }
                        NumberAnimation { target: pwdPill; property: "shakeX"; to: 7; duration: 45 }
                        NumberAnimation { target: pwdPill; property: "shakeX"; to: 0; duration: 45 }
                    }

                    Connections {
                        target: root
                        function onUnlockFailed(): void {
                            shakeAnim.restart();
                            passwordInput.text = "";
                            passwordInput.forceActiveFocus();
                        }
                    }

                    TextInput {
                        id: passwordInput
                        anchors {
                            left: parent.left
                            right: unlockBtn.left
                            verticalCenter: parent.verticalCenter
                            leftMargin: 16
                            rightMargin: 8
                        }
                        color: "#ffffff"
                        echoMode: TextInput.Password
                        passwordCharacter: "•"
                        font { family: "Inter"; pixelSize: 14 }
                        enabled: !root.authPending
                        focus: sessionLock.locked
                        clip: true

                        Component.onCompleted: {
                            if (sessionLock.locked)
                                forceActiveFocus();
                        }

                        Connections {
                            target: sessionLock
                            function onLockedChanged(): void {
                                if (sessionLock.locked) {
                                    passwordInput.text = "";
                                    Qt.callLater(() => passwordInput.forceActiveFocus());
                                }
                            }
                        }

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: root.authPending ? "Verifying..." : "Enter Password"
                            color: Qt.rgba(1, 1, 1, 0.58)
                            font { family: "Inter"; pixelSize: 13 }
                            visible: passwordInput.text.length === 0
                        }

                        Keys.onReturnPressed: root.submitPassword(passwordInput.text)
                        Keys.onEnterPressed: root.submitPassword(passwordInput.text)
                        Keys.onEscapePressed: passwordInput.text = ""
                    }

                    Rectangle {
                        id: unlockBtn
                        anchors {
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            rightMargin: 5
                        }
                        width: 28
                        height: 28
                        radius: 14
                        visible: passwordInput.text.length > 0 && !root.authPending
                        color: unlockHov.containsMouse ? Qt.rgba(1, 1, 1, 0.38) : Qt.rgba(1, 1, 1, 0.25)

                        Text {
                            anchors.centerIn: parent
                            text: "→"
                            color: "#ffffff"
                            font { family: "Inter"; pixelSize: 14; weight: Font.Bold }
                        }

                        MouseArea {
                            id: unlockHov
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.submitPassword(passwordInput.text)
                        }
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.errorText !== "" ? root.errorText : "Press Enter to Unlock"
                    color: root.errorText !== "" ? "#FFFF8A80" : Qt.rgba(1, 1, 1, 0.62)
                    font { family: "Inter"; pixelSize: 11 }
                }
            }

            // Bottom-right Sleep action pill
            Rectangle {
                anchors {
                    bottom: parent.bottom
                    right: parent.right
                    margins: 24
                }
                width: 32
                height: 32
                radius: 16
                color: sleepHov.containsMouse ? Qt.rgba(1, 1, 1, 0.28) : Qt.rgba(1, 1, 1, 0.14)

                Text {
                    anchors.centerIn: parent
                    text: "☾"
                    color: "#ffffff"
                    font.pixelSize: 14
                }

                MouseArea {
                    id: sleepHov
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.sleepRequested()
                }
            }
        }
    }
}
