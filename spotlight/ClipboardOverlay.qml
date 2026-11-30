import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Item {
    id: root

    property bool open: false
    property var items: []
    property int currentIndex: 0
    property string previewText: ""
    property var targetScreen: null

    signal queryChanged(string query)
    signal selectionChanged(string clipId, bool isImage)
    signal copyRequested(string clipId)
    signal deleteRequested(string clipId, string rawSnippet, string query)
    signal wipeRequested()
    signal closeRequested()

    readonly property var selectedItem: (currentIndex >= 0 && currentIndex < items.length) ? items[currentIndex] : null
    readonly property int cardWidth: 720
    readonly property int cardHeight: 446
    readonly property int shadowPad: 26

    property bool confirmWipe: false

    function focusInput(): void {
        confirmWipe = false;
        searchInput.text = "";
        Qt.callLater(() => searchInput.forceActiveFocus());
    }

    function clearSearch(): void {
        searchInput.text = "";
    }

    function _selectIndex(idx): void {
        if (items.length <= 0) {
            currentIndex = -1;
            return;
        }
        const bounded = (idx % items.length + items.length) % items.length;
        currentIndex = bounded;
        clipList.positionViewAtIndex(bounded, ListView.Contain);
        const it = items[bounded];
        if (it)
            selectionChanged(it.clipId, !!it.isImage);
    }

    onItemsChanged: {
        if (items.length <= 0) {
            currentIndex = -1;
        } else {
            if (currentIndex < 0 || currentIndex >= items.length)
                currentIndex = 0;
            const it = items[currentIndex];
            if (it)
                selectionChanged(it.clipId, !!it.isImage);
        }
    }

    Timer {
        id: wipeResetTimer
        interval: 2600
        onTriggered: root.confirmWipe = false
    }

    Timer {
        id: filterDebounce
        interval: 25
        onTriggered: root.queryChanged(searchInput.text)
    }

    PanelWindow {
        id: win
        screen: root.targetScreen || Quickshell.screens[0]
        visible: root.open
        color: "transparent"

        WlrLayershell.namespace: "clipboard"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        anchors.top: true
        margins.top: Math.max(40, Math.round((screen ? screen.height : 1080) * 0.19) - root.shadowPad)

        implicitWidth: root.cardWidth + root.shadowPad * 2
        implicitHeight: root.cardHeight + root.shadowPad * 2

        mask: Region {
            item: clipCard
        }

        HyprlandFocusGrab {
            active: root.open
            windows: [win]
            onCleared: root.closeRequested()
        }

        Item {
            anchors.fill: parent

            Rectangle {
                id: shadowSrc
                anchors.fill: clipCard
                radius: clipCard.radius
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
                shadowColor: "#6B000000"
            }

            Rectangle {
                id: clipCard
                x: root.shadowPad
                y: root.shadowPad
                width: root.cardWidth
                height: root.cardHeight
                radius: 16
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
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    height: 1
                    color: "#22FFFFFF"
                    z: 10
                }

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0

                    // Top Filter Bar (52px)
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 52

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 14
                            spacing: 12

                            Image {
                                Layout.preferredWidth: 18
                                Layout.preferredHeight: 18
                                source: Qt.resolvedUrl("assets/search.svg")
                                sourceSize.width: 24
                                sourceSize.height: 24
                                smooth: true
                                opacity: 0.85
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    text: "Search Clipboard History"
                                    font.family: "Inter"
                                    font.pixelSize: 18
                                    color: "#66EBEBF5"
                                    visible: searchInput.text.length === 0
                                }

                                TextInput {
                                    id: searchInput
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    font.family: "Inter"
                                    font.pixelSize: 18
                                    color: "#F5F5F7"
                                    selectionColor: "#660A84FF"
                                    selectedTextColor: "#FFFFFF"
                                    clip: true
                                    focus: true

                                    onTextChanged: filterDebounce.restart()

                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Escape) {
                                            root.closeRequested();
                                            event.accepted = true;
                                            return;
                                        }
                                        if (event.key === Qt.Key_Down || ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_J || event.key === Qt.Key_N))) {
                                            root._selectIndex(root.currentIndex + 1);
                                            event.accepted = true;
                                            return;
                                        }
                                        if (event.key === Qt.Key_Up || ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_K || event.key === Qt.Key_P))) {
                                            root._selectIndex(root.currentIndex - 1);
                                            event.accepted = true;
                                            return;
                                        }
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            if (root.selectedItem)
                                                root.copyRequested(root.selectedItem.clipId);
                                            event.accepted = true;
                                            return;
                                        }
                                        if (event.key === Qt.Key_Delete || ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_D)) {
                                            if (root.selectedItem)
                                                root.deleteRequested(root.selectedItem.clipId, root.selectedItem.rawSnippet || "", searchInput.text);
                                            event.accepted = true;
                                            return;
                                        }
                                        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_L) {
                                            searchInput.text = "";
                                            event.accepted = true;
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                radius: 7
                                color: "#1AFFFFFF"
                                implicitWidth: countLbl.implicitWidth + 14
                                implicitHeight: 24
                                Text {
                                    id: countLbl
                                    anchors.centerIn: parent
                                    text: root.items.length + (root.items.length === 1 ? " item" : " items")
                                    font.family: "Inter"
                                    font.pixelSize: 11
                                    color: "#99EBEBF5"
                                }
                            }

                            Rectangle {
                                visible: root.items.length > 0
                                radius: 7
                                color: root.confirmWipe ? "#CCFF453A" : (wipeHover.containsMouse ? "#40FF453A" : "#22FF453A")
                                border.width: 1
                                border.color: root.confirmWipe ? "#FFFF6961" : "#44FF453A"
                                implicitWidth: wipeLbl.implicitWidth + 16
                                implicitHeight: 24

                                Text {
                                    id: wipeLbl
                                    anchors.centerIn: parent
                                    text: root.confirmWipe ? "Confirm Clear" : "Clear All"
                                    font.family: "Inter"
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: root.confirmWipe ? "#FFFFFFFF" : "#FFFF8A80"
                                }

                                MouseArea {
                                    id: wipeHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!root.confirmWipe) {
                                            root.confirmWipe = true;
                                            wipeResetTimer.restart();
                                        } else {
                                            root.confirmWipe = false;
                                            wipeResetTimer.stop();
                                            root.wipeRequested();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Horizontal Hairline Divider
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: "#22FFFFFF"
                    }

                    // Split View Body
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 0

                        // Left Column: Clipboard Entries List
                        Item {
                            Layout.preferredWidth: 288
                            Layout.fillHeight: true

                            Text {
                                anchors.centerIn: parent
                                visible: root.items.length === 0
                                text: "No clipboard entries"
                                font.family: "Inter"
                                font.pixelSize: 13
                                color: "#66EBEBF5"
                            }

                            ListView {
                                id: clipList
                                anchors.fill: parent
                                anchors.topMargin: 6
                                anchors.bottomMargin: 6
                                clip: true
                                model: root.items
                                boundsBehavior: Flickable.StopAtBounds

                                delegate: Item {
                                    id: clipRow
                                    required property var modelData
                                    required property int index

                                    readonly property bool selected: index === root.currentIndex
                                    width: clipList.width
                                    height: 44

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        anchors.topMargin: 2
                                        anchors.bottomMargin: 2
                                        radius: 8
                                        color: clipRow.selected ? "#D90A84FF" : (clipRowHover.containsMouse ? "#16FFFFFF" : "transparent")

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 9
                                            anchors.rightMargin: 9
                                            spacing: 9

                                            // Miniature thumbnail or icon pill
                                            Rectangle {
                                                Layout.preferredWidth: 28
                                                Layout.preferredHeight: 28
                                                radius: 6
                                                clip: true
                                                color: clipRow.selected ? "#30FFFFFF" : "#1CFFFFFF"

                                                Image {
                                                    anchors.fill: parent
                                                    visible: !!(clipRow.modelData.isImage && clipRow.modelData.imagePath)
                                                    source: clipRow.modelData.imagePath ? Qt.resolvedUrl("file://" + clipRow.modelData.imagePath) : ""
                                                    fillMode: Image.PreserveAspectCrop
                                                    sourceSize.width: 56
                                                    sourceSize.height: 56
                                                    asynchronous: true
                                                }

                                                Text {
                                                    anchors.centerIn: parent
                                                    visible: !(clipRow.modelData.isImage && clipRow.modelData.imagePath)
                                                    text: clipRow.modelData.isImage ? "IMG" : "TXT"
                                                    font.family: "Inter"
                                                    font.pixelSize: 9
                                                    font.weight: Font.Bold
                                                    color: clipRow.selected ? "#FFFFFFFF" : "#9AEBEBF5"
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: clipRow.modelData.title || ""
                                                    font.family: "Inter"
                                                    font.pixelSize: 13
                                                    font.weight: clipRow.selected ? Font.Medium : Font.Normal
                                                    color: clipRow.selected ? "#FFFFFFFF" : "#F0F5F5F7"
                                                    elide: Text.ElideRight
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: clipRow.modelData.metaText || ""
                                                    font.family: "Inter"
                                                    font.pixelSize: 11
                                                    color: clipRow.selected ? "#D0FFFFFF" : "#6EEBEBF5"
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: clipRowHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onEntered: root._selectIndex(clipRow.index)
                                            onClicked: root.copyRequested(clipRow.modelData.clipId)
                                        }
                                    }
                                }
                            }
                        }

                        // Vertical Hairline Divider
                        Rectangle {
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            color: "#1EFFFFFF"
                        }

                        // Right Column: Quick Look Clipboard Preview
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 18
                                spacing: 10

                            // Empty preview state
                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                visible: !root.selectedItem

                                Text {
                                    anchors.centerIn: parent
                                    text: "Select an item to preview"
                                    font.family: "Inter"
                                    font.pixelSize: 13
                                    color: "#66EBEBF5"
                                }
                            }

                            // Image Preview
                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                visible: !!(root.selectedItem && root.selectedItem.isImage)

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    radius: 10
                                    clip: true
                                    color: "#2A000000"
                                    border.width: 1
                                    border.color: "#28FFFFFF"

                                    Image {
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        source: (root.selectedItem && root.selectedItem.imagePath)
                                            ? Qt.resolvedUrl("file://" + root.selectedItem.imagePath)
                                            : ""
                                        fillMode: Image.PreserveAspectFit
                                        sourceSize.width: 420
                                        sourceSize.height: 300
                                        asynchronous: true
                                    }
                                }
                            }

                            // Full Text / Code Scrollable Preview
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                visible: !!(root.selectedItem && !root.selectedItem.isImage)
                                radius: 10
                                clip: true
                                color: "#26000000"
                                border.width: 1
                                border.color: "#22FFFFFF"

                                Flickable {
                                    id: textFlick
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    contentWidth: width
                                    contentHeight: fullPreviewText.implicitHeight
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds

                                    Text {
                                        id: fullPreviewText
                                        width: textFlick.width
                                        text: root.previewText || (root.selectedItem ? root.selectedItem.title : "")
                                        font.family: "JetBrains Mono, monospace"
                                        font.pixelSize: 12
                                        color: "#EAEAEF"
                                        wrapMode: Text.WrapAnywhere
                                    }
                                }
                            }

                            // Metadata Footer + Action Buttons
                            RowLayout {
                                Layout.fillWidth: true
                                visible: !!root.selectedItem
                                spacing: 10

                                Text {
                                    Layout.fillWidth: true
                                    text: root.selectedItem
                                        ? (root.selectedItem.kind + "  •  " + root.selectedItem.metaText)
                                        : ""
                                    font.family: "Inter"
                                    font.pixelSize: 11
                                    color: "#8AEBEBF5"
                                    elide: Text.ElideRight
                                }

                                Rectangle {
                                    radius: 8
                                    color: delHover.containsMouse ? "#42FF453A" : "#22FFFFFF"
                                    implicitWidth: delTxt.implicitWidth + 18
                                    implicitHeight: 28

                                    Text {
                                        id: delTxt
                                        anchors.centerIn: parent
                                        text: "Delete  Del"
                                        font.family: "Inter"
                                        font.pixelSize: 12
                                        color: delHover.containsMouse ? "#FFFF8A80" : "#DDEBEBF5"
                                    }

                                    MouseArea {
                                        id: delHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (root.selectedItem)
                                                root.deleteRequested(root.selectedItem.clipId, root.selectedItem.rawSnippet || "", searchInput.text);
                                        }
                                    }
                                }

                                Rectangle {
                                    radius: 8
                                    color: copyHover.containsMouse ? "#FF1F91FF" : "#D90A84FF"
                                    implicitWidth: copyTxt.implicitWidth + 20
                                    implicitHeight: 28

                                    Text {
                                        id: copyTxt
                                        anchors.centerIn: parent
                                        text: "Copy  ↵"
                                        font.family: "Inter"
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        color: "#FFFFFFFF"
                                    }

                                    MouseArea {
                                        id: copyHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (root.selectedItem)
                                                root.copyRequested(root.selectedItem.clipId);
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
    }
}
