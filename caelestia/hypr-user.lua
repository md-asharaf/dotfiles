local vars = require("variables")
local fn   = require("utils.functions")

-- Custom launch_or_focus helper
local function launch_or_focus(app_id, startup_class)
    return hl.dsp.exec_cmd(
        "~/.local/bin/caelestia-launch "
        .. app_id .. " "
        .. startup_class
    )
end

-- Unbind upstream default binds before rebinding them (keeps SUPER+Arrows purely for workspace navigation)
local function unbind_all(keys)
    if type(keys) == "table" then
        for _, k in ipairs(keys) do unbind_all(k) end
    elseif type(keys) == "string" and keys ~= "" then
        hl.unbind(keys)
    end
end

unbind_all(vars.kbTerminal)
unbind_all(vars.kbBrowser)
unbind_all(vars.kbEditor)
unbind_all(vars.kbFileExplorer)
unbind_all(vars.kbClipboard)
unbind_all({ vars.kbWindowCycleNext, vars.kbWindowCyclePrev })
unbind_all({ "SUPER + Left", "SUPER + Right", "SUPER + Up", "SUPER + Down" })
unbind_all({ "SUPER + SHIFT + S", "SUPER + CTRL + C", "SUPER + CTRL + W", "SUPER + CTRL + I", "SUPER + N", vars.kbColorPicker, vars.kbLock })
unbind_all({ "SUPER + SPACE", "SUPER + Y" })

hl.bind("SUPER + V", hl.dsp.exec_cmd("~/.config/spotlight/spotlight-toggle clipboard toggle"))
hl.bind("SUPER + SHIFT + S", hl.dsp.exec_cmd("~/.config/spotlight/spotlight-toggle capture toggle"))
hl.bind("SUPER + CTRL + C", hl.dsp.exec_cmd("~/.config/spotlight/spotlight-toggle control toggle"))
hl.bind("SUPER + CTRL + W", hl.dsp.exec_cmd("~/.config/spotlight/spotlight-toggle widgets toggle"))
hl.bind("SUPER + CTRL + I", hl.dsp.exec_cmd("~/.config/spotlight/spotlight-toggle island toggle"))
hl.bind(vars.kbColorPicker, hl.dsp.exec_cmd('bash -c \'c=$(hyprpicker -a); [ -n "$c" ] && notify-send -a ColorPicker "Copied Color" "$c"\''))
hl.bind("SUPER + N", hl.dsp.exec_cmd("~/.config/spotlight/spotlight-toggle notifcenter toggle"))
hl.bind(vars.kbLock, hl.dsp.exec_cmd("~/.config/spotlight/spotlight-toggle lock lock"))

hl.bind("SUPER + Left", hl.dsp.focus({ workspace = "-1" }), { repeating = true })
hl.bind("SUPER + Up", hl.dsp.focus({ workspace = "-1" }), { repeating = true })
hl.bind("SUPER + Right", hl.dsp.focus({ workspace = "+1" }), { repeating = true })
hl.bind("SUPER + Down", hl.dsp.focus({ workspace = "+1" }), { repeating = true })
hl.bind("Super+Space", hl.dsp.exec_cmd("~/.config/spotlight/spotlight-toggle"))
hl.bind("Super+Y", launch_or_focus("chrome-agimnkijcaahngcdmfeangaknmldooml-Default", "crx_agimnkijcaahngcdmfeangaknmldooml"))

-- Custom Scratchpad Keybinds
hl.bind(vars.kbTerminal, fn.toggle("scratch-terminal"))
hl.bind(vars.kbGoogleChrome, fn.toggle("scratch-chrome"))
hl.bind(vars.kbDiscord, fn.toggle("scratch-discord"))
hl.bind(vars.kbWhatsapp, fn.toggle("scratch-whatsapp"))
hl.bind(vars.kbTelegram, fn.toggle("scratch-telegram"))
hl.bind(vars.kbMusic, fn.toggle("scratch-spotify"))

-- Custom Launch-or-Focus App Keybinds
hl.bind(vars.kbBrowser, launch_or_focus(vars.browser, "zen"))
hl.bind(vars.kbEditor, launch_or_focus(vars.editor, "antigravity-ide"))
hl.bind(vars.kbFileExplorer, launch_or_focus(vars.fileExplorer, "org.gnome.Nautilus"))
hl.bind(vars.kbTermius, launch_or_focus(vars.termius, "Termius"))
hl.bind(vars.kbPostman, launch_or_focus(vars.postman, "Postman"))

-- Custom Layer Rules for Spotlight
hl.layer_rule({ match = { namespace = "launcher" }, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "spotlight|clipboard|switcher|dock|island|controlcenter|widgets|capturebar|notifcenter|menubar|notifbanner" }, blur = true, ignore_alpha = 0.40 })

-- Custom Scratchpads
hl.window_rule({
    match = { class = "com.mitchellh.ghostty" },
    workspace = "special:scratch-terminal",
    opaque = true,
    float = true,
    size = "(monitor_w*0.70) (monitor_h*0.70)",
    center = true,
})

hl.window_rule({
    match = { class = "google-chrome" },
    workspace = "special:scratch-chrome",
    float = true,
    size = "(monitor_w*0.70) (monitor_h*0.70)",
    center = true,
})

hl.window_rule({
    match = { class = "vesktop" },
    workspace = "special:scratch-discord",
    float = true,
    size = "(monitor_w*0.70) (monitor_h*0.70)",
    center = true,
})

hl.window_rule({
    match = { class = "WhatsApp Desktop" },
    workspace = "special:scratch-whatsapp",
    float = true,
    size = "(monitor_w*0.70) (monitor_h*0.70)",
    center = true,
})

hl.window_rule({
    match = { class = "org.telegram.desktop" },
    workspace = "special:scratch-telegram",
    float = true,
    size = "(monitor_w*0.70) (monitor_h*0.70)",
    center = true,
})

hl.window_rule({
    match = { class = "spotify" },
    workspace = "special:scratch-spotify",
    float = true,
    size = "(monitor_w*0.70) (monitor_h*0.70)",
    center = true,
})

-- Default Workspaces
hl.window_rule({ match = { class = "zen|zen-browser|zen-beta|Zen" }, workspace = "1" })
hl.window_rule({ match = { class = "(?i)antigravity.?ide" }, workspace = "2" })
hl.window_rule({ match = { class = "dev.zed.Zed" }, workspace = "3" })
hl.window_rule({ match = { class = "chrome-agimnkijcaahngcdmfeangaknmldooml-Default|crx_agimnkijcaahngcdmfeangaknmldooml" }, workspace = "4" })
hl.window_rule({ match = { class = "jetbrains-webstorm|jetbrains-idea|jetbrains-pycharm" }, workspace = "5" })
hl.window_rule({ match = { class = "postman|Postman" }, workspace = "6" })
hl.window_rule({ match = { class = "jetbrains-datagrip" }, workspace = "7" })
hl.window_rule({ match = { class = "Thunar|thunar|org.kde.dolphin|org.gnome.Nautilus" }, workspace = "8" })
hl.window_rule({ match = { class = "Termius" }, workspace = "9" })
hl.window_rule({ match = { class = "io.missioncenter.MissionCenter" }, workspace = "10" })
