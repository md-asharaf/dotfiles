return {
    -- Custom Apps
    terminal                   = "ghostty",
    browser                    = "zen",
    editor                     = "antigravity-ide",
    fileExplorer               = "org.gnome.Nautilus",
    audioSettings              = "pavucontrol",
    termius                    = "termius",
    discord                    = "vesktop",
    telegram                   = "telegram-desktop",
    whatsapp                   = "whatsapp-linux-desktop",
    postman                    = "postman",
    googleChrome               = "google-chrome-stable",
    spotify                    = "spotify",

    -- Custom Workspace Navigation
    kbNextWs                   = { "SUPER + mouse_down", "SUPER + Right", "SUPER + Page_Down", "SUPER + Down" },
    kbPrevWs                   = { "SUPER + mouse_up", "SUPER + Left", "SUPER + Page_Up", "SUPER + Up" },

    -- Disabled Default Window Binds
    kbMoveWindow               = "",
    kbPinWindow                = "",
    kbWindowFullscreen         = "",
    kbCloseWindow              = { "SUPER + Q", "ALT + F4" },
    kbMoveWinToWsSpecial       = "CTRL + SUPER + SHIFT + Up",

    -- Disabled Default Special Workspaces (replaced by your custom scratchpads)
    kbSpecialWs                = "",
    kbSystemMonitorWs          = "",
    kbMusicWs                  = "",
    kbCommunicationWs          = "",
    kbTodoWs                   = "",

    -- Custom App Keybinds
    kbTerminal                 = "SUPER + T",
    kbBrowser                  = "SUPER + Z",
    kbEditor                   = "SUPER + C",
    kbFileExplorer             = "SUPER + F",
    kbTermius                  = "SUPER + E",
    kbDiscord                  = "SUPER + D",
    kbTelegram                 = "SUPER + R",
    kbMusic                    = "SUPER + M",
    kbWhatsapp                 = "SUPER + W",
    kbPostman                  = "SUPER + P",
    kbGoogleChrome             = "SUPER + G",
    kbAudioSettings            = "CTRL + ALT + V",

    -- Custom Utilities & Misc
    kbScreenshot               = "SUPER + ALT + S",
    kbScreenshotFreeze         = "Print",
    kbScreenshotRegion         = "SUPER + CTRL + S",
    kbLauncher                 = "SUPER + A",

    -- macOS-like Window Padding, Rounding & Border
    workspaceGaps              = 0,
    singleWindowGapsOut        = 4,
    windowGapsIn               = 4,
    windowGapsOut              = 4,
    windowRounding             = 16,
    windowRoundingPower        = 3,
    windowBorderSize           = 1,
}
