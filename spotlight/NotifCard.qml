import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell

// macOS-style floating notification card with image & clickable link support.
Rectangle {
    id: card

    required property var notif
    signal dismiss()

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

    readonly property string resolvedThumb: toFileUrl(card.notif.image || "")
    readonly property string resolvedIcon: resolveIcon(card.notif.appIcon || "")

    height: cardLayout.implicitHeight + 22
    radius: 15
    color: swipeX < -20
        ? Qt.rgba(1, 0.37, 0.34, 0.18)
        : (hov.hovered ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.075))
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.12)

    property real swipeX: 0
    Behavior on swipeX { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    transform: Translate { x: card.swipeX }

    property real cardOpacity: 1.0
    opacity: cardOpacity
    Behavior on cardOpacity { NumberAnimation { duration: 200 } }

    HoverHandler { id: hov }

    DragHandler {
        xAxis.enabled: true
        yAxis.enabled: false
        onActiveChanged: {
            if (!active) {
                if (card.swipeX < -60) {
                    card.cardOpacity = 0;
                    dismissTimer.start();
                } else {
                    card.swipeX = 0;
                }
            }
        }
        onTranslationChanged: card.swipeX = Math.min(0, translation.x)
    }

    Timer {
        id: dismissTimer
        interval: 210
        onTriggered: card.dismiss()
    }

    readonly property string appLower: (card.notif.appName || "").toLowerCase()
    readonly property string appGlyph: {
        if (appLower.includes("spotify"))  return "󰓇";
        if (appLower.includes("telegram")) return "󰔁";
        if (appLower.includes("whatsapp")) return "󰖣";
        if (appLower.includes("battery"))  return "󰂃";
        if (appLower.includes("bluetooth")) return "󰂯";
        if (appLower.includes("zen") || appLower.includes("firefox")) return "󰈹";
        if (appLower.includes("color"))    return "󰌁";
        if (appLower.includes("ocr") || appLower.includes("screen") || appLower.includes("caelestia")) return "󰄀";
        if (appLower.includes("mail"))     return "󰇮";
        return "󰂚";
    }
    readonly property color badgeColor: {
        if (appLower.includes("spotify"))  return "#1DB954";
        if (appLower.includes("telegram")) return "#2AABEE";
        if (appLower.includes("whatsapp")) return "#25D366";
        if (appLower.includes("battery"))  return "#FF9F0A";
        if (appLower.includes("bluetooth")) return "#0A84FF";
        if (appLower.includes("zen") || appLower.includes("firefox")) return "#0A84FF";
        if (appLower.includes("color"))    return "#AF52DE";
        if (appLower.includes("ocr") || appLower.includes("screen") || appLower.includes("caelestia")) return "#0A84FF";
        return "#5E5CE6";
    }

    ColumnLayout {
        id: cardLayout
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

            // App icon
            Rectangle {
                width: 34
                height: 34
                radius: 9
                color: card.resolvedIcon !== "" ? "transparent" : card.badgeColor
                Layout.alignment: Qt.AlignTop

                Image {
                    anchors.fill: parent
                    source: card.resolvedIcon
                    sourceSize: Qt.size(48, 48)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    visible: card.resolvedIcon !== "" && status === Image.Ready
                }

                Text {
                    anchors.centerIn: parent
                    visible: card.resolvedIcon === ""
                    text: card.appGlyph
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
                        text: card.notif.appName || "System"
                        color: Qt.rgba(1, 1, 1, 0.58)
                        font { family: "Inter"; pixelSize: 11; weight: Font.Medium }
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: formatRelative(card.notif.time)
                        color: Qt.rgba(1, 1, 1, 0.42)
                        font { family: "Inter"; pixelSize: 11 }
                    }
                }

                Text {
                    text: card.notif.summary || ""
                    color: "#F5F5F7"
                    font { family: "Inter"; pixelSize: 13; weight: Font.DemiBold }
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                    visible: text !== ""
                }

                Text {
                    text: card.linkifyBody(card.notif.body || "")
                    textFormat: Text.StyledText
                    linkColor: "#409CFF"
                    color: Qt.rgba(1, 1, 1, 0.78)
                    font { family: "Inter"; pixelSize: 12 }
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                    visible: (card.notif.body || "") !== ""
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    onLinkActivated: link => Qt.openUrlExternally(link)
                }
            }

            // Close button
            Rectangle {
                width: 20
                height: 20
                radius: 10
                color: dismissHov.hovered ? Qt.rgba(1, 1, 1, 0.20) : Qt.rgba(1, 1, 1, 0.08)
                opacity: hov.hovered ? 1.0 : 0.45
                Layout.alignment: Qt.AlignTop

                Text {
                    anchors.centerIn: parent
                    text: "✕"
                    color: "#EBEBF5"
                    font { family: "Inter"; pixelSize: 10; weight: Font.Bold }
                }

                HoverHandler { id: dismissHov }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: card.dismiss()
                }
            }
        }

        // Rich image preview (screenshot / photo) inside Notification Center card
        Item {
            readonly property bool isSmallIcon: cardThumb.implicitWidth > 0 && cardThumb.implicitWidth <= 128 && cardThumb.implicitHeight <= 128
            Layout.fillWidth: !isSmallIcon
            Layout.preferredWidth: isSmallIcon ? 64 : -1
            Layout.preferredHeight: isSmallIcon ? 64 : 132
            visible: card.resolvedThumb !== "" && cardThumb.status === Image.Ready

            Image {
                id: cardThumb
                anchors.fill: parent
                source: card.resolvedThumb
                sourceSize: Qt.size(640, 264)
                fillMode: Image.PreserveAspectCrop
                smooth: true
                mipmap: true
                asynchronous: true
                visible: false
            }

            Rectangle {
                id: cardThumbMask
                anchors.fill: parent
                radius: 10
                visible: false
                layer.enabled: true
            }

            MultiEffect {
                anchors.fill: cardThumb
                source: cardThumb
                maskEnabled: true
                maskSource: cardThumbMask
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Qt.openUrlExternally(card.resolvedThumb)
            }
        }
    }

    function formatRelative(isoString) {
        if (!isoString) return "";
        var d = new Date(isoString);
        var sec = Math.floor((new Date() - d) / 1000);
        if (sec < 60)    return "now";
        if (sec < 3600)  return Math.floor(sec / 60) + "m";
        if (sec < 86400) return Math.floor(sec / 3600) + "h";
        return Math.floor(sec / 86400) + "d";
    }
}
