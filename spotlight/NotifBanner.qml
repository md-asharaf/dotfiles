import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland

// macOS-style top-right floating notification banner toast with image & link support.
PanelWindow {
    id: root

    property var targetScreen: null
    property bool toastOpen: false
    property bool blockedByFullscreen: false
    property string appName: "System"
    property string title: ""
    property string body: ""
    property string appIcon: ""
    property string imagePath: ""

    function showToast(app, t, b, icon, img): void {
        appName = app || "System";
        title = t || "";
        body = b || "";
        appIcon = icon || "";
        imagePath = img || "";
        toastOpen = true;
        hideTimer.restart();
    }

    function toFileUrl(p): string {
        if (!p) return "";
        if (p.startsWith("file://") || p.startsWith("image://")) return p;
        if (p.startsWith("/")) return "file://" + p;
        return "";
    }

    function resolveIcon(name): string {
        if (!name) return "";
        if (name.startsWith("file://")) return name;
        if (name.startsWith("/")) return "file://" + name;
        return Quickshell.iconPath(name, "");
    }

    function linkifyBody(raw): string {
        if (!raw) return "";
        if (raw.indexOf("<a ") !== -1) return raw;
        const escaped = raw.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        return escaped.replace(/(https?:\/\/[^\s<]+)/g, '<a href="$1">$1</a>');
    }

    function openFileTarget(): bool {
        const thumb = toFileUrl(imagePath);
        if (thumb && thumb.startsWith("file://")) {
            Qt.openUrlExternally(thumb);
            return true;
        }
        const m = (body || "").match(/(\/[^\s'"]+\.(?:png|jpe?g|webp|mp4|mkv|webm))/i);
        if (m && m[1]) {
            Qt.openUrlExternally("file://" + m[1]);
            return true;
        }
        return false;
    }

    readonly property string resolvedThumb: toFileUrl(imagePath)
    readonly property string resolvedIcon: resolveIcon(appIcon)
    readonly property color badgeColor: {
        var a = root.appName.toLowerCase();
        if (a.includes("whatsapp")) return "#25D366";
        if (a.includes("telegram")) return "#2AABEE";
        if (a.includes("spotify"))  return "#1DB954";
        if (a.includes("battery"))  return "#FF9F0A";
        if (a.includes("bluetooth")) return "#0A84FF";
        if (a.includes("color"))    return "#AF52DE";
        if (a.includes("screen") || a.includes("ocr") || a.includes("caelestia")) return "#0A84FF";
        return "#5E5CE6";
    }

    screen: root.targetScreen || Quickshell.screens[0]
    visible: toastOpen && !blockedByFullscreen
    color: "transparent"

    WlrLayershell.namespace: "notifbanner"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        top: true
        right: true
    }
    margins.top: 42
    margins.right: 12

    implicitWidth: 360
    implicitHeight: bannerCard.implicitHeight + 4

    Timer {
        id: hideTimer
        interval: 4500
        onTriggered: root.toastOpen = false
    }

    Rectangle {
        id: bannerCard
        anchors.fill: parent
        implicitHeight: col.implicitHeight + 22
        radius: 16
        color: "#EB1C1C22"
        border.width: 1
        border.color: "#38FFFFFF"

        MouseArea {
            anchors.fill: parent
            z: 0
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.openFileTarget();
                root.toastOpen = false;
            }
        }

        ColumnLayout {
            id: col
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                topMargin: 11
                leftMargin: 12
                rightMargin: 10
            }
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 11

                // App icon (real XDG icon or colored Nerd Font badge)
                Rectangle {
                    width: 34
                    height: 34
                    radius: 9
                    color: root.resolvedIcon !== "" ? "transparent" : root.badgeColor
                    Layout.alignment: Qt.AlignTop

                    Image {
                        anchors.fill: parent
                        source: root.resolvedIcon
                        sourceSize: Qt.size(48, 48)
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        visible: root.resolvedIcon !== "" && status === Image.Ready
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: root.resolvedIcon === ""
                        text: {
                            var a = root.appName.toLowerCase();
                            if (a.includes("whatsapp")) return "󰖣";
                            if (a.includes("telegram")) return "󰔁";
                            if (a.includes("spotify"))  return "󰓇";
                            if (a.includes("battery"))  return "󰂃";
                            if (a.includes("bluetooth")) return "󰂯";
                            if (a.includes("color"))    return "󰌁";
                            if (a.includes("screen") || a.includes("ocr") || a.includes("caelestia")) return "󰄀";
                            return "󰂚";
                        }
                        color: "#ffffff"
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 17 }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            text: root.appName
                            color: Qt.rgba(1, 1, 1, 0.58)
                            font { family: "Inter"; pixelSize: 11; weight: Font.Medium }
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Text {
                            text: "now"
                            color: Qt.rgba(1, 1, 1, 0.42)
                            font { family: "Inter"; pixelSize: 11 }
                        }
                    }

                    Text {
                        text: root.title
                        color: "#F5F5F7"
                        font { family: "Inter"; pixelSize: 13; weight: Font.DemiBold }
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                        visible: text !== ""
                    }

                    Text {
                        text: root.linkifyBody(root.body)
                        textFormat: Text.StyledText
                        linkColor: "#409CFF"
                        color: Qt.rgba(1, 1, 1, 0.78)
                        font { family: "Inter"; pixelSize: 12 }
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                        visible: root.body !== ""
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        onLinkActivated: link => Qt.openUrlExternally(link)
                    }
                }

                // Compact side thumbnail when image exists
                Item {
                    width: 48
                    height: 48
                    visible: root.resolvedThumb !== "" && thumbImg.status === Image.Ready
                    Layout.alignment: Qt.AlignTop

                    Image {
                        id: thumbImg
                        anchors.fill: parent
                        source: root.resolvedThumb
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        visible: false
                    }

                    Rectangle {
                        id: thumbMask
                        anchors.fill: parent
                        radius: 10
                        visible: false
                        layer.enabled: true
                    }

                    MultiEffect {
                        anchors.fill: thumbImg
                        source: thumbImg
                        maskEnabled: true
                        maskSource: thumbMask
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Qt.openUrlExternally(root.resolvedThumb);
                            root.toastOpen = false;
                        }
                    }
                }

                Rectangle {
                    width: 20
                    height: 20
                    radius: 10
                    Layout.alignment: Qt.AlignTop
                    color: toastCloseHov.containsMouse ? "#45FF453A" : Qt.rgba(1, 1, 1, 0.08)

                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        font { family: "Inter"; pixelSize: 10; weight: Font.Bold }
                        color: "#EBEBF5"
                    }

                    MouseArea {
                        id: toastCloseHov
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.toastOpen = false
                    }
                }
            }
        }
    }
}
