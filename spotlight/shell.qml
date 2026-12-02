import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets

ShellRoot {
    id: root

    property bool open: false
    property var results: []
    property int currentIndex: 0
    property int nextQueryId: 1
    property int lastReceivedId: 0
    property string topCalcHint: ""

    property bool clipOpen: false
    property var clipItems: []
    property int clipNextReqId: 1
    property int clipLastReqId: 0
    property string clipPreviewText: ""
    property string clipSelectedId: ""

    property bool switcherOpen: false
    property bool switcherLoading: false
    property var switcherItems: []
    property int switcherIndex: 0
    property int switcherPendingSteps: 0
    property bool switcherCommitPending: false

    property bool controlOpen: false
    property var controlState: ({})
    property bool widgetsEnabled: false
    property var widgetsData: ({})
    property bool islandEnabled: true
    property var audibleApps: null
    Connections {
        target: Hyprland

        function onRawEvent(event): void {
            if (["fullscreen", "activewindowv2", "workspacev2", "openwindow", "closewindow", "movewindowv2"].includes(event.name))
                Hyprland.refreshToplevels();
        }
    }

    readonly property bool fullscreenActive: {
        if (Hyprland.activeToplevel && Hyprland.activeToplevel.lastIpcObject.fullscreen > 1)
            return true;
        for (const monitor of Hyprland.monitors.values) {
            if (monitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1))
                return true;
        }
        return false;
    }
    property var islandTimers: []
    property bool captureOpen: false

    // Notification Center
    property bool ncOpen:  false
    property var  ncItems: []
    property bool ncDnd:   false
    property var  menuBarData: ({})
    property var  wallpaperItems: []

    Component.onCompleted: {
        sendBackend({ type: "dock_list" });
        sendBackend({ type: "island_timers" });
    }

    readonly property var activeScreen: {
        const focusedName = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "";
        for (let i = 0; i < Quickshell.screens.length; i++) {
            if (Quickshell.screens[i].name === focusedName)
                return Quickshell.screens[i];
        }
        return Quickshell.screens[0];
    }

    readonly property var selectedItem: (currentIndex >= 0 && currentIndex < results.length) ? results[currentIndex] : null
    readonly property string backendPath: Quickshell.shellDir + "/backend.py"
    readonly property int cardWidth: 680
    readonly property int barHeight: 56
    readonly property int bodyHeight: 380
    readonly property int shadowPad: 26

    function toggle(): void {
        if (open)
            close();
        else
            show();
    }

    function show(): void {
        clipOpen = false;
        controlOpen = false;
        captureOpen = false;
        cancelSwitcher();
        results = [];
        currentIndex = 0;
        topCalcHint = "";
        searchInput.text = "";
        sendBackend({ type: "refresh" });
        open = true;
        Qt.callLater(() => searchInput.forceActiveFocus());
    }

    function toggleControl(): void {
        if (controlOpen) {
            controlOpen = false;
            return;
        }
        close();
        closeClip();
        cancelSwitcher();
        captureOpen = false;
        sendBackend({ type: "control_state" });
        controlOpen = true;
    }

    function openCaptureBar(): void {
        close();
        closeClip();
        cancelSwitcher();
        controlOpen = false;
        captureOpen = true;
    }

    function toggleWidgetsPanel(): void {
        widgetsEnabled = !widgetsEnabled;
    }

    function close(): void {
        open = false;
        searchInput.text = "";
        results = [];
        currentIndex = 0;
        topCalcHint = "";
    }

    function toggleClip(): void {
        if (clipOpen)
            closeClip();
        else
            openClip();
    }

    function openClip(): void {
        close();
        cancelSwitcher();
        clipPreviewText = "";
        clipSelectedId = "";
        const rid = clipNextReqId++;
        sendBackend({ type: "clipboard_list", id: rid, q: "" });
        clipOverlay.focusInput();
        clipOpen = true;
    }

    function closeClip(): void {
        clipOpen = false;
        clipPreviewText = "";
        clipOverlay.clearSearch();
    }

    function stepSwitcher(delta): void {
        close();
        closeClip();
        if (!switcherOpen) {
            switcherPendingSteps += delta;
            if (!switcherLoading) {
                switcherLoading = true;
                switcherCommitPending = false;
                sendBackend({ type: "switcher_list" });
            }
        } else {
            switcherHud.step(delta);
            switcherIndex = switcherHud.currentIndex;
        }
    }

    function commitSwitcher(): void {
        if (switcherLoading && !switcherOpen) {
            switcherCommitPending = true;
            return;
        }
        if (!switcherOpen)
            return;
        const winItem = (switcherIndex >= 0 && switcherIndex < switcherItems.length)
            ? switcherItems[switcherIndex]
            : null;
        switcherOpen = false;
        switcherLoading = false;
        switcherPendingSteps = 0;
        switcherCommitPending = false;
        if (winItem && winItem.address)
            sendBackend({ type: "switcher_focus", address: winItem.address, workspace: winItem.workspace || "" });
    }

    function cancelSwitcher(): void {
        switcherOpen = false;
        switcherLoading = false;
        switcherItems = [];
        switcherIndex = 0;
        switcherPendingSteps = 0;
        switcherCommitPending = false;
    }

    function sendBackend(obj): void {
        if (!backendProc.running)
            backendProc.running = true;
        backendProc.write(JSON.stringify(obj) + "\n");
    }

    function triggerQuery(): void {
        const q = searchInput.text;
        if (!q || q.trim().length === 0) {
            results = [];
            currentIndex = 0;
            topCalcHint = "";
            return;
        }
        const qid = nextQueryId++;
        sendBackend({ type: "query", id: qid, q: q });
    }

    function activateItem(item, secondary): void {
        if (!item)
            return;
        sendBackend({ type: "exec", item: item, secondary: !!secondary });
        close();
    }

    function iconSource(iconName, isImage): string {
        if (!iconName)
            return Quickshell.iconPath("application-x-executable");
        if (isImage || iconName.startsWith("/"))
            return Qt.resolvedUrl("file://" + iconName);
        return Quickshell.iconPath(iconName, "application-x-executable");
    }

    IpcHandler {
        target: "spotlight"
        function toggle(): void { root.toggle(); }
        function show(): void { root.show(); }
        function close(): void { root.close(); }
    }

    IpcHandler {
        target: "clipboard"
        function toggle(): void { root.toggleClip(); }
        function openPanel(): void { root.openClip(); }
        function closePanel(): void { root.closeClip(); }
    }

    IpcHandler {
        target: "switcher"
        function next(): void { root.stepSwitcher(1); }
        function prev(): void { root.stepSwitcher(-1); }
        function commit(): void { root.commitSwitcher(); }
        function cancel(): void { root.cancelSwitcher(); }
    }

    IpcHandler {
        target: "dock"
        function toggle(): void {
            if (macDock.dockVisible)
                macDock.hideNow();
            else
                macDock.showNow(true);
        }
        function showDock(): void { macDock.showNow(false); }
        function hideDock(): void { macDock.hideNow(); }
    }

    IpcHandler {
        target: "control"
        function toggle(): void { root.toggleControl(); }
        function openPanel(): void { if (!root.controlOpen) root.toggleControl(); }
        function closePanel(): void { root.controlOpen = false; }
    }

    IpcHandler {
        target: "widgets"
        function toggle(): void { root.toggleWidgetsPanel(); }
        function showPanel(): void { root.widgetsEnabled = true; }
        function hidePanel(): void { root.widgetsEnabled = false; }
    }

    IpcHandler {
        target: "island"
        function toggle(): void { root.islandEnabled = !root.islandEnabled; }
        function expand(): void { dynamicIsland.openExpanded(); }
    }

    IpcHandler {
        target: "capture"
        function openBar(): void { root.openCaptureBar(); }
        function toggle(): void {
            if (root.captureOpen)
                root.captureOpen = false;
            else
                root.openCaptureBar();
        }
        function region(): void { root.sendBackend({ type: "capture_run", mode: "region" }); }
        function ocr(): void { root.sendBackend({ type: "capture_run", mode: "ocr" }); }
    }

    IpcHandler {
        target: "notifcenter"
        function toggle(): void {
            root.ncOpen = !root.ncOpen;
            if (root.ncOpen) root.sendBackend({ type: "notif_list" });
        }
        function open(): void   { root.ncOpen = true;  root.sendBackend({ type: "notif_list" }); }
        function close(): void  { root.ncOpen = false; }
        function dnd(): void    { root.sendBackend({ type: "notif_dnd_toggle" }); }
        function clear(): void  { root.sendBackend({ type: "notif_clear_all" }); root.ncItems = []; }
    }

    IpcHandler {
        target: "toast"
        function push(payload: string): void {
            if (root.ncDnd)
                return;
            const parts = (payload || "").split("||");
            notifBanner.showToast(parts[0] || "System", parts[1] || "", parts[2] || "");
        }
    }

    IpcHandler {
        target: "lock"
        function lock(): void { lockScreen.lockNow(); }
        function unlock(): void { lockScreen.unlockNow(); }
        function isLocked(): bool { return lockScreen.locked; }
    }

    Timer {
        id: dockRefreshDebounce
        interval: 45
        onTriggered: root.sendBackend({ type: "dock_list" })
    }

    Connections {
        target: Hyprland
        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            if (["openwindow", "closewindow", "activewindow", "movewindow", "workspace", "activespecial"].includes(n))
                dockRefreshDebounce.restart();
        }
    }

    Process {
        id: backendProc
        running: true
        stdinEnabled: true
        command: ["python3", root.backendPath]
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim();
                if (!s)
                    return;
                try {
                    const msg = JSON.parse(s);
                    if (msg.type === "results" && msg.id >= root.lastReceivedId) {
                        root.lastReceivedId = msg.id;
                        if (searchInput.text.trim().length === 0) {
                            root.results = [];
                            root.topCalcHint = "";
                            return;
                        }
                        root.results = msg.results || [];
                        root.currentIndex = root.results.length > 0 ? 0 : -1;
                        const first = root.results.length > 0 ? root.results[0] : null;
                        root.topCalcHint = (first && first.isCalc) ? first.title : "";
                    } else if (msg.type === "clipboard_list" && msg.id >= root.clipLastReqId) {
                        root.clipLastReqId = msg.id;
                        root.clipItems = msg.items || [];
                        if (root.clipItems.length === 0) {
                            root.clipPreviewText = "";
                            root.clipSelectedId = "";
                        }
                    } else if (msg.type === "clipboard_preview") {
                        if (msg.clipId === root.clipSelectedId)
                            root.clipPreviewText = msg.text || "";
                    } else if (msg.type === "clipboard_done") {
                        root.closeClip();
                    } else if (msg.type === "switcher_list") {
                        root.switcherLoading = false;
                        const list = msg.items || [];
                        if (list.length === 0) {
                            root.cancelSwitcher();
                            return;
                        }
                        const delta = root.switcherPendingSteps !== 0 ? root.switcherPendingSteps : 1;
                        const idx = (delta % list.length + list.length) % list.length;
                        root.switcherItems = list;
                        root.switcherIndex = idx;
                        root.switcherPendingSteps = 0;
                        if (root.switcherCommitPending) {
                            root.switcherCommitPending = false;
                            const chosen = list[idx];
                            root.cancelSwitcher();
                            if (chosen && chosen.address)
                                root.sendBackend({ type: "switcher_focus", address: chosen.address, workspace: chosen.workspace || "" });
                        } else {
                            root.switcherOpen = true;
                        }
                    } else if (msg.type === "dock_list") {
                        macDock.syncItems(msg.items || []);
                    } else if (msg.type === "dock_launched") {
                        dockRefreshDebounce.restart();
                    } else if (msg.type === "control_state") {
                        root.controlState = msg.data || ({});
                        if (msg.data && msg.data.dndEnabled !== undefined)
                            root.ncDnd = !!msg.data.dndEnabled;
                    } else if (msg.type === "control_brightness") {
                        const updated = Object.assign({}, root.controlState);
                        updated.brightness = (msg.data && msg.data.brightness !== undefined) ? msg.data.brightness : updated.brightness;
                        root.controlState = updated;
                    } else if (msg.type === "widgets_state") {
                        root.widgetsData = msg.data || ({});
                    } else if (msg.type === "notes_updated") {
                        const w = Object.assign({}, root.widgetsData);
                        w.notes = msg.notes || [];
                        root.widgetsData = w;
                    } else if (msg.type === "island_timers") {
                        root.islandTimers = msg.timers || [];
                    } else if (msg.type === "executed") {
                        root.sendBackend({ type: "island_timers" });
                    } else if (msg.type === "notif_list") {
                        root.ncItems = msg.items || [];
                        root.ncDnd   = msg.dnd   || false;
                    } else if (msg.type === "audio_active") {
                        root.audibleApps = msg.apps === undefined ? null : msg.apps;
                    } else if (msg.type === "notif_dnd") {
                        root.ncDnd = msg.dnd || false;
                        const updated = Object.assign({}, root.controlState);
                        updated.dndEnabled = root.ncDnd;
                        root.controlState = updated;
                    } else if (msg.type === "menubar_state") {
                        root.menuBarData = msg.data || ({});
                    } else if (msg.type === "wallpaper_list") {
                        root.wallpaperItems = msg.items || [];
                    } else if (msg.type === "notif_toast" && msg.notif) {
                        notifBanner.showToast(
                            msg.notif.appName || "System",
                            msg.notif.summary || "",
                            msg.notif.body || "",
                            msg.notif.appIcon || "",
                            msg.notif.image || ""
                        );
                    }
                } catch (e) {
                    console.warn("Spotlight backend parse error:", e);
                }
            }
        }
        onExited: restartTimer.start()
    }

    ClipboardOverlay {
        id: clipOverlay
        open: root.clipOpen
        items: root.clipItems
        previewText: root.clipPreviewText
        targetScreen: root.activeScreen
        onQueryChanged: q => {
            const rid = root.clipNextReqId++;
            root.sendBackend({ type: "clipboard_list", id: rid, q: q });
        }
        onSelectionChanged: (clipId, isImage) => {
            root.clipSelectedId = clipId;
            root.clipPreviewText = "";
            if (!isImage && clipId)
                root.sendBackend({ type: "clipboard_preview", clipId: clipId });
        }
        onCopyRequested: clipId => {
            root.sendBackend({ type: "clipboard_exec", clipId: clipId });
            root.closeClip();
        }
        onDeleteRequested: (clipId, rawSnippet, q) => {
            const rid = root.clipNextReqId++;
            root.sendBackend({ type: "clipboard_delete", id: rid, clipId: clipId, rawSnippet: rawSnippet, q: q });
        }
        onWipeRequested: () => {
            const rid = root.clipNextReqId++;
            root.sendBackend({ type: "clipboard_wipe", id: rid });
        }
        onCloseRequested: root.closeClip()
    }

    Dock {
        id: macDock
        targetScreen: root.activeScreen
        onRefreshRequested: root.sendBackend({ type: "dock_list" })
        onLaunchRequested: (desktopFile, address, workspace) => {
            root.sendBackend({
                type: "dock_launch",
                desktopFile: desktopFile,
                address: address,
                workspace: workspace,
            });
        }
        onCloseWindowRequested: address => {
            root.sendBackend({ type: "switcher_close", address: address });
        }
        onPinToggled: (desktopFile, pin) => {
            root.sendBackend({ type: "dock_pin", desktopFile: desktopFile, pin: pin });
        }
    }

    readonly property bool isRecording: !!(root.menuBarData && root.menuBarData.recording)
    readonly property bool isRecordingPaused: !!(root.menuBarData && root.menuBarData.recordingPaused)

    DynamicIsland {
        id: dynamicIsland
        audibleApps: root.audibleApps
        enabled: root.islandEnabled && (!root.fullscreenActive || root.isRecording || dynamicIsland.expanded)
        targetScreen: root.activeScreen
        activeTimers: root.islandTimers
        recording: root.isRecording
        recordingPaused: root.isRecordingPaused
        recordingElapsed: (root.menuBarData && root.menuBarData.recordingElapsed) ? root.menuBarData.recordingElapsed : 0
        brightness: (root.controlState && root.controlState.brightness !== undefined) ? root.controlState.brightness : -1
        onRequestTimersRefresh: root.sendBackend({ type: "island_timers" })
        onCancelTimerRequested: pid => root.sendBackend({ type: "cancel_timer", pid: pid })
        onStopRecordRequested: root.sendBackend({ type: "control_exec", op: "system_action", action: "stop_record" })
        onPauseRecordRequested: root.sendBackend({ type: "control_exec", op: "system_action", action: "pause_record" })
        onFocusMedia: (identity, title) => root.sendBackend({ type: "media_focus", identity: identity, title: title })
    }

    ControlCenter {
        id: controlCenter
        audibleApps: root.audibleApps
        open: root.controlOpen
        targetScreen: root.activeScreen
        state: root.controlState
        widgetsVisible: root.widgetsEnabled
        onRequestRefresh: root.sendBackend({ type: "control_state" })
        onControlAction: payload => {
            const req = Object.assign({ type: "control_exec" }, payload);
            root.sendBackend(req);
        }
        onOpenCaptureBar: root.openCaptureBar()
        onToggleWidgets: root.toggleWidgetsPanel()
        onCloseRequested: root.controlOpen = false
    }

    NotificationCenter {
        id: notifCenter
        ncOpen:  root.ncOpen
        ncItems: root.ncItems
        dndOn:   root.ncDnd
        targetScreen: root.activeScreen
        onDismissAll: { root.sendBackend({ type: "notif_clear_all" }); root.ncItems = []; }
        onDismissOne: i => {
            root.sendBackend({ type: "notif_clear_one", index: i });
            const copy = root.ncItems.slice();
            copy.splice(i, 1);
            root.ncItems = copy;
        }
        onToggleDnd:  root.sendBackend({ type: "notif_dnd_toggle" })
        onRequestRefresh: root.sendBackend({ type: "notif_list" })
        onCloseRequested: root.ncOpen = false
    }

    NotifBanner {
        id: notifBanner
        blockedByFullscreen: root.fullscreenActive
        targetScreen: root.activeScreen
    }

    MenuBar {
        id: topMenuBar
        visible: !root.fullscreenActive
        targetScreen: root.activeScreen
        menuData: root.menuBarData
        controlState: root.controlState
        widgetsActive: root.widgetsEnabled
        onRequestRefresh: root.sendBackend({ type: "menubar_state" })
        onSwitchWorkspace: wsId => root.sendBackend({ type: "menubar_ws", id: wsId })
        onToggleSpotlight: root.toggle()
        onToggleControlCenter: {
            root.ncOpen = false;
            root.toggleControl();
        }
        onToggleNotifCenter: {
            root.controlOpen = false;
            root.ncOpen = !root.ncOpen;
            if (root.ncOpen) root.sendBackend({ type: "notif_list" });
        }
        onToggleCaptureBar: {
            root.controlOpen = false;
            root.ncOpen = false;
            if (root.captureOpen) root.captureOpen = false;
            else root.openCaptureBar();
        }
        onToggleWidgets: {
            root.controlOpen = false;
            root.ncOpen = false;
            root.toggleWidgetsPanel();
        }
        onSystemAction: act => root.sendBackend({ type: "control_exec", op: "system_action", action: act })
    }

    DesktopWidgets {
        id: desktopWidgets
        enabled: root.widgetsEnabled && !root.controlOpen && !root.ncOpen
        targetScreen: root.activeScreen
        data: root.widgetsData
        onRequestRefresh: root.sendBackend({ type: "widgets_state" })
        onNoteAction: (op, id, text) => root.sendBackend({ type: "note_mutate", op: op, id: id, text: text })
        onCloseRequested: root.widgetsEnabled = false
    }

    ScreenshotBar {
        id: screenshotBar
        open: root.captureOpen
        targetScreen: root.activeScreen
        recording: root.isRecording
        recordingPaused: root.isRecordingPaused
        onCaptureRequested: mode => root.sendBackend({ type: "capture_run", mode: mode })
        onStopRecordRequested: root.sendBackend({ type: "control_exec", op: "system_action", action: "stop_record" })
        onPauseRecordRequested: root.sendBackend({ type: "control_exec", op: "system_action", action: "pause_record" })
        onCloseRequested: root.captureOpen = false
    }

    LockScreen {
        id: lockScreen
        batteryPct: (root.menuBarData && root.menuBarData.battery && root.menuBarData.battery.percent !== undefined) ? root.menuBarData.battery.percent : -1
        batteryCharging: !!(root.menuBarData && root.menuBarData.battery && root.menuBarData.battery.charging)
        onSleepRequested: root.sendBackend({ type: "control_exec", op: "system_action", action: "sleep" })
    }

    Timer {
        id: restartTimer
        interval: 400
        onTriggered: backendProc.running = true
    }

    Timer {
        id: queryDebounce
        interval: 18
        onTriggered: root.triggerQuery()
    }

    PanelWindow {
        id: win

        screen: root.activeScreen

        visible: root.open
        color: "transparent"

        WlrLayershell.namespace: "spotlight"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        anchors.top: true
        margins.top: Math.max(40, Math.round((screen ? screen.height : 1080) * 0.21) - root.shadowPad)

        implicitWidth: root.cardWidth + root.shadowPad * 2
        implicitHeight: (root.results.length > 0 ? (root.barHeight + 1 + root.bodyHeight) : root.barHeight) + root.shadowPad * 2

        mask: Region {
            item: spotlightCard
        }

        HyprlandFocusGrab {
            active: root.open
            windows: [win]
            onCleared: root.close()
        }

        Item {
            anchors.fill: parent

            // Invisible source shape for soft macOS drop shadow
            Rectangle {
                id: shadowSource
                anchors.fill: spotlightCard
                radius: spotlightCard.radius
                color: "#FF1D1D21"
                visible: false
            }

            MultiEffect {
                source: shadowSource
                anchors.fill: shadowSource
                shadowEnabled: true
                shadowBlur: 0.78
                shadowVerticalOffset: 10
                shadowHorizontalOffset: 0
                shadowColor: "#6B000000"
            }

            Rectangle {
                id: spotlightCard

                x: root.shadowPad
                y: root.shadowPad
                width: root.cardWidth
                height: root.results.length > 0 ? (root.barHeight + 1 + root.bodyHeight) : root.barHeight
                radius: 16
                clip: true
                color: "#BA1C1C20"
                border.width: 1
                border.color: "#42FFFFFF"

                Behavior on height {
                    NumberAnimation {
                        duration: 140
                        easing.type: Easing.OutCubic
                    }
                }

                // Subtle top specular highlight rim (macOS glass feel)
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

                    // Top Search Bar (56px)
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.barHeight

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 16
                            spacing: 13

                            Image {
                                Layout.preferredWidth: 20
                                Layout.preferredHeight: 20
                                source: Qt.resolvedUrl("assets/search.svg")
                                sourceSize.width: 24
                                sourceSize.height: 24
                                smooth: true
                                opacity: 0.88
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    text: "Spotlight Search"
                                    font.family: "Inter"
                                    font.pixelSize: 20
                                    font.weight: Font.Normal
                                    color: "#66EBEBF5"
                                    visible: searchInput.text.length === 0
                                }

                                TextInput {
                                    id: searchInput
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    font.family: "Inter"
                                    font.pixelSize: 20
                                    font.weight: Font.Normal
                                    color: "#F5F5F7"
                                    selectionColor: "#660A84FF"
                                    selectedTextColor: "#FFFFFF"
                                    clip: true
                                    focus: true

                                    onTextChanged: queryDebounce.restart()

                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Escape) {
                                            root.close();
                                            event.accepted = true;
                                            return;
                                        }
                                        if (event.key === Qt.Key_Down || ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_J || event.key === Qt.Key_N))) {
                                            if (root.results.length > 0)
                                                root.currentIndex = (root.currentIndex + 1) % root.results.length;
                                            event.accepted = true;
                                            return;
                                        }
                                        if (event.key === Qt.Key_Up || ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_K || event.key === Qt.Key_P))) {
                                            if (root.results.length > 0)
                                                root.currentIndex = (root.currentIndex - 1 + root.results.length) % root.results.length;
                                            event.accepted = true;
                                            return;
                                        }
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            const secondary = !!(event.modifiers & Qt.ControlModifier);
                                            root.activateItem(root.selectedItem, secondary);
                                            event.accepted = true;
                                            return;
                                        }
                                        if (event.key === Qt.Key_Tab) {
                                            const item = root.selectedItem;
                                            if (item && item.path && (searchInput.text.startsWith("~/") || searchInput.text.startsWith("/"))) {
                                                searchInput.text = item.path + (item.isDir ? "/" : "");
                                                searchInput.cursorPosition = searchInput.text.length;
                                            } else if (root.results.length > 0) {
                                                root.currentIndex = (root.currentIndex + 1) % root.results.length;
                                            }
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

                            // Inline quick calculator answer pill
                            Rectangle {
                                visible: root.topCalcHint.length > 0 && searchInput.text.length > 0
                                radius: 7
                                color: "#280A84FF"
                                border.width: 1
                                border.color: "#440A84FF"
                                implicitWidth: calcHintText.implicitWidth + 16
                                implicitHeight: 26

                                Text {
                                    id: calcHintText
                                    anchors.centerIn: parent
                                    text: "= " + root.topCalcHint
                                    font.family: "Inter"
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: "#FF64B5FF"
                                }
                            }

                            // Clear input button
                            Rectangle {
                                visible: searchInput.text.length > 0
                                Layout.preferredWidth: 20
                                Layout.preferredHeight: 20
                                radius: 10
                                color: clearMouse.containsMouse ? "#45EBEBF5" : "#26EBEBF5"

                                Text {
                                    anchors.centerIn: parent
                                    text: "×"
                                    font.family: "Inter"
                                    font.pixelSize: 14
                                    font.weight: Font.Medium
                                    color: "#EEFFFFFF"
                                }

                                MouseArea {
                                    id: clearMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        searchInput.text = "";
                                        searchInput.forceActiveFocus();
                                    }
                                }
                            }
                        }
                    }

                    // Divider between search bar & split view
                    Rectangle {
                        visible: root.results.length > 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: "#22FFFFFF"
                    }

                    // Two-Column Results + Quick Look Preview Body
                    RowLayout {
                        visible: root.results.length > 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 0

                        // Left Column: Categorized Results List
                        ListView {
                            id: resultsList
                            Layout.preferredWidth: 288
                            Layout.fillHeight: true
                            topMargin: 6
                            bottomMargin: 8
                            clip: true
                            model: root.results
                            currentIndex: root.currentIndex
                            highlightMoveDuration: 60
                            boundsBehavior: Flickable.StopAtBounds

                            onCurrentIndexChanged: {
                                if (currentIndex >= 0)
                                    positionViewAtIndex(currentIndex, ListView.Contain);
                            }

                            section.property: "category"
                            section.criteria: ViewSection.FullString
                            section.delegate: Item {
                                required property string section
                                width: resultsList.width
                                height: 24

                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 16
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 3
                                    text: section
                                    font.family: "Inter"
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: "#7AEBEBF5"
                                }
                            }

                            delegate: Item {
                                id: rowItem
                                required property var modelData
                                required property int index

                                readonly property bool selected: index === root.currentIndex
                                width: resultsList.width
                                height: 36

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    anchors.topMargin: 1
                                    anchors.bottomMargin: 1
                                    radius: 8
                                    color: rowItem.selected ? "#D90A84FF" : (rowHover.containsMouse ? "#16FFFFFF" : "transparent")

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 10

                                        Item {
                                            Layout.preferredWidth: 22
                                            Layout.preferredHeight: 22

                                            Text {
                                                anchors.centerIn: parent
                                                visible: !!rowItem.modelData.emojiChar
                                                text: rowItem.modelData.emojiChar || ""
                                                font.pixelSize: 18
                                            }

                                            Image {
                                                anchors.fill: parent
                                                visible: !!rowItem.modelData.isImage
                                                source: rowItem.modelData.isImage ? root.iconSource(rowItem.modelData.icon, true) : ""
                                                fillMode: Image.PreserveAspectCrop
                                                sourceSize.width: 44
                                                sourceSize.height: 44
                                                asynchronous: true
                                            }

                                            IconImage {
                                                anchors.fill: parent
                                                visible: !rowItem.modelData.isImage && !rowItem.modelData.emojiChar
                                                asynchronous: true
                                                source: (!rowItem.modelData.isImage && !rowItem.modelData.emojiChar)
                                                    ? root.iconSource(rowItem.modelData.icon, false)
                                                    : ""
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: rowItem.modelData.title || ""
                                            font.family: "Inter"
                                            font.pixelSize: 13
                                            font.weight: rowItem.selected ? Font.Medium : Font.Normal
                                            color: rowItem.selected ? "#FFFFFFFF" : "#F0F5F5F7"
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            visible: rowItem.selected
                                            text: "↵"
                                            font.family: "Inter"
                                            font.pixelSize: 12
                                            color: "#CCFFFFFF"
                                        }
                                    }

                                    MouseArea {
                                        id: rowHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onEntered: root.currentIndex = rowItem.index
                                        onClicked: root.activateItem(rowItem.modelData, false)
                                    }
                                }
                            }
                        }

                        // Vertical Hairline Separator
                        Rectangle {
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            color: "#1EFFFFFF"
                        }

                        // Right Column: Quick Look Preview Pane
                        Item {
                            id: previewPane
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            readonly property var item: root.selectedItem
                            readonly property var preview: item ? (item.preview || ({})) : ({})

                            // Hero Preview Mode (Calculator, Emoji, Quick Timers)
                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 22
                                spacing: 10
                                visible: !!(previewPane.item && (previewPane.item.isCalc || previewPane.preview.isHero))

                                Item { Layout.fillHeight: true }

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: previewPane.preview.subheadline || ""
                                    font.family: "Inter"
                                    font.pixelSize: 15
                                    color: "#99EBEBF5"
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: previewPane.preview.headline || ""
                                    font.family: "Inter Display"
                                    font.pixelSize: previewPane.preview.heroSize ? Math.round(previewPane.preview.heroSize) : 34
                                    font.weight: Font.Bold
                                    color: "#FFFFFFFF"
                                    wrapMode: Text.Wrap
                                }

                                Item { Layout.fillHeight: true }

                                RowLayout {
                                    Layout.alignment: Qt.AlignHCenter
                                    spacing: 10

                                    Rectangle {
                                        visible: !!(previewPane.preview.primaryLabel || (previewPane.item && previewPane.item.isCalc))
                                        radius: 8
                                        color: calcPrimaryHover.containsMouse ? "#FF1F91FF" : "#D90A84FF"
                                        implicitWidth: calcPrimaryLbl.implicitWidth + 24
                                        implicitHeight: 30
                                        Text {
                                            id: calcPrimaryLbl
                                            anchors.centerIn: parent
                                            text: (previewPane.preview.primaryLabel || "Copy Result") + "  ↵"
                                            font.family: "Inter"
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            color: "#FFFFFFFF"
                                        }
                                        MouseArea {
                                            id: calcPrimaryHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.activateItem(root.selectedItem, false)
                                        }
                                    }

                                    Rectangle {
                                        visible: !!(previewPane.preview.secondaryLabel || (previewPane.item && previewPane.item.isCalc))
                                        radius: 8
                                        color: calcSecHover.containsMouse ? "#32FFFFFF" : "#1EFFFFFF"
                                        implicitWidth: calcSecLbl.implicitWidth + 20
                                        implicitHeight: 30
                                        Text {
                                            id: calcSecLbl
                                            anchors.centerIn: parent
                                            text: previewPane.preview.secondaryLabel || "Copy Expression"
                                            font.family: "Inter"
                                            font.pixelSize: 12
                                            color: "#DDEBEBF5"
                                        }
                                        MouseArea {
                                            id: calcSecHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.activateItem(root.selectedItem, true)
                                        }
                                    }
                                }
                            }

                            // Standard Quick Look Preview Mode (Apps, Windows, Files, Bookmarks, Projects)
                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 20
                                spacing: 10
                                visible: !!(previewPane.item && !previewPane.item.isCalc && !previewPane.preview.isHero)

                                // Hero Icon or Image Thumbnail
                                Item {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: previewPane.preview.imagePath ? 148 : 88

                                    Rectangle {
                                        visible: !!(previewPane.preview.imagePath)
                                        anchors.centerIn: parent
                                        width: Math.min(parent.width, previewImg.paintedWidth + 8)
                                        height: Math.min(parent.height, previewImg.paintedHeight + 8)
                                        radius: 10
                                        clip: true
                                        color: "#22000000"
                                        border.width: 1
                                        border.color: "#28FFFFFF"

                                        Image {
                                            id: previewImg
                                            anchors.centerIn: parent
                                            width: parent.parent.width - 8
                                            height: parent.parent.height - 8
                                            source: previewPane.preview.imagePath ? Qt.resolvedUrl("file://" + previewPane.preview.imagePath) : ""
                                            fillMode: Image.PreserveAspectFit
                                            sourceSize.width: 380
                                            sourceSize.height: 220
                                            asynchronous: true
                                        }
                                    }

                                    IconImage {
                                        visible: !(previewPane.preview.imagePath)
                                        anchors.centerIn: parent
                                        implicitSize: 68
                                        asynchronous: true
                                        source: (previewPane.item && !previewPane.preview.imagePath)
                                            ? root.iconSource(previewPane.item.icon, false)
                                            : ""
                                    }
                                }

                                // Title + Kind
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3

                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: previewPane.item ? (previewPane.item.title || "") : ""
                                        font.family: "Inter Display"
                                        font.pixelSize: 15
                                        font.weight: Font.DemiBold
                                        color: "#F5F5F7"
                                        maximumLineCount: 2
                                        wrapMode: Text.Wrap
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: previewPane.preview.kind || (previewPane.item ? previewPane.item.category : "")
                                        font.family: "Inter"
                                        font.pixelSize: 12
                                        color: "#8AEBEBF5"
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 1
                                    color: "#1AFFFFFF"
                                }

                                // Key-Value Metadata Rows
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: previewPane.preview.meta || []

                                        RowLayout {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 10

                                            Text {
                                                Layout.preferredWidth: 82
                                                horizontalAlignment: Text.AlignRight
                                                text: modelData.label || ""
                                                font.family: "Inter"
                                                font.pixelSize: 12
                                                color: "#7AEBEBF5"
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.value || ""
                                                font.family: "Inter"
                                                font.pixelSize: 12
                                                color: "#E0EBEBF5"
                                                elide: Text.ElideMiddle
                                            }
                                        }
                                    }
                                }

                                Item { Layout.fillHeight: true }

                                // Bottom Action Pills
                                RowLayout {
                                    Layout.alignment: Qt.AlignHCenter
                                    spacing: 10

                                    Rectangle {
                                        visible: !!(previewPane.preview.primaryLabel)
                                        radius: 8
                                        color: priHover.containsMouse ? "#FF1F91FF" : "#D90A84FF"
                                        implicitWidth: priTxt.implicitWidth + 22
                                        implicitHeight: 28

                                        Text {
                                            id: priTxt
                                            anchors.centerIn: parent
                                            text: (previewPane.preview.primaryLabel || "Open") + "  ↵"
                                            font.family: "Inter"
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            color: "#FFFFFFFF"
                                        }

                                        MouseArea {
                                            id: priHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.activateItem(root.selectedItem, false)
                                        }
                                    }

                                    Rectangle {
                                        visible: !!(previewPane.preview.secondaryLabel)
                                        radius: 8
                                        color: secHover.containsMouse ? "#32FFFFFF" : "#1EFFFFFF"
                                        implicitWidth: secTxt.implicitWidth + 20
                                        implicitHeight: 28

                                        Text {
                                            id: secTxt
                                            anchors.centerIn: parent
                                            text: (previewPane.preview.secondaryLabel || "") + "  ⌃↵"
                                            font.family: "Inter"
                                            font.pixelSize: 12
                                            color: "#DDEBEBF5"
                                        }

                                        MouseArea {
                                            id: secHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.activateItem(root.selectedItem, true)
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
