-- Games: tag them, then strip everything the compositor would otherwise do to
-- a fullscreen frame. Loaded after conf/rules.lua on purpose: translucent-all
-- (opacity 0.95 on every window) has to lose to these, and later rules win.
--
-- Why this matters: a fullscreen window that is fully opaque, undecorated and
-- alone on its monitor becomes a "solitary" client, and with direct scanout
-- Hyprland stops rendering it at all and flips the game's buffer straight to
-- the display. Translucent (0.95) means a blur + blend pass on every frame
-- instead. `hyprctl monitors -j` shows .solitary and .directScanoutTo while a
-- game runs; both non-zero is the goal.
-- https://wiki.hypr.land/Configuring/Basics/Window-Rules/
-- https://wiki.hypr.land/Configuring/Advanced-and-Cool/Tearing/

-- Proton/Steam windows are steam_app_<appid>; gamescope wraps anything.
-- Extend the list for native games that do not run through Steam.
local GAME_CLASSES = "^(steam_app_\\d+|gamescope|cs2|dota2|Minecraft.*)$"

hl.window_rule({
    name  = "game-tag-by-class",
    match = { class = GAME_CLASSES },
    tag   = "+game",
})

-- Anything that announces itself as a game (wp-content-type: gamescope,
-- SDL3, Proton's Wayland driver) gets the tag as well.
hl.window_rule({
    name  = "game-tag-by-content",
    match = { content = "game" },
    tag   = "+game",
})

hl.window_rule({
    name  = "game-render",
    match = { tag = "game" },

    -- Undo translucent-all: solid, and force opaque even if the client sends
    -- an alpha channel (XWayland games often do).
    opacity = "1.0 override 1.0 override 1.0 override",
    opaque  = true,

    no_blur   = true,
    no_shadow = true,
    no_anim   = true,
    no_dim    = true,

    -- Marks the surface as game content, which is what render:direct_scanout
    -- = 2 keys on (see below).
    content = "game",

    -- Never blank or lock mid-match.
    idle_inhibit = "fullscreen",

    -- Tearing: lets the game present immediately instead of waiting for
    -- vblank; lowest latency, but visible tear lines, and on NVIDIA it is
    -- hit and miss (fine on AMD). Needs general.allow_tearing = true
    -- (conf/look.lua) as well. Off until measured (~/.local/bin/framelog).
    -- immediate = true,
})

-- Direct scanout only for windows with content type "game" (the rule above
-- sets it). 1 would do it for every fullscreen window, including video
-- players, where flicker has been reported on NVIDIA; AMD is fine either
-- way. Set to 0 if a game shows glitches or a black screen in fullscreen.
hl.config({ render = { direct_scanout = 2 } })

-- Wine and Proton take a game's resolution list from the X11 *primary*
-- display, and Xwayland never marks one. Wine then falls back to the first
-- output it was told about, which is whichever connector the kernel happened
-- to enumerate first: after a GPU swap that was the 1080p side monitor, and
-- Rocket League offered nothing above 1920x1080 while sitting on the 2K one.
-- So mark the owner of workspace 1 (Settings > Displays' primary, through
-- lib/workspaces.lua) as the RandR primary. Setting primary is one of the few
-- things xrandr may do against Xwayland; mode changes are refused.
--
-- Needs xorg-xrandr (packages.txt [optional]); a machine without it skips this
-- quietly. config.reloaded also fires for the very first config load, before
-- Xwayland exists and before DISPLAY is in the environment (hyprland.log:
-- the command runs right after "Creating the EventManager"), so the shell
-- side waits up to 30 s and finds the display through /tmp/.X11-unix itself.
-- Re-done on reload, since Settings > Displays changes the primary through
-- one, and when a monitor comes back, since Xwayland recreates its output
-- then and the primary flag goes with the old one. That happens more than
-- one would think: the 2K monitor drops off and back every half hour or so
-- while the displays are off overnight (the shell logs a null screen each
-- time), and every drop cleared the flag.
--
-- Success is checked by reading the flag back, not by xrandr's exit status:
-- for an output it does not know yet xrandr says "not found; ignoring" and
-- exits 0, which is exactly the race with monitor.added, where Hyprland has
-- the monitor a moment before Xwayland has the output.
local function mark_x_primary()
    local primary = require("lib.workspaces").map()[1]
    if not primary then return end
    hl.exec_cmd(string.format(
        "command -v xrandr >/dev/null || exit 0; "
        .. "for _ in $(seq 60); do "
        ..   "for s in ${DISPLAY:+env} /tmp/.X11-unix/X*; do "
        ..     "if [ \"$s\" = env ]; then d=\"$DISPLAY\"; else d=\":${s##*/X}\"; fi; "
        ..     "DISPLAY=\"$d\" xrandr --output '%s' --primary >/dev/null 2>&1; "
        ..     "DISPLAY=\"$d\" xrandr --query 2>/dev/null | grep -q '^%s connected primary' && exit 0; "
        ..   "done; "
        ..   "sleep 0.5; "
        .. "done",
        primary, primary))
end
hl.on("config.reloaded", mark_x_primary)
hl.on("monitor.added",   mark_x_primary)

-- CS2 stretched 4:3. CS2 on Linux has no exclusive-fullscreen mode any more
-- (only Fullscreen Windowed), so a 4:3 pick renders letterboxed inside the
-- native frame. csgo-vulkan-fix lies to the window about the monitor size:
-- launch CS2 windowed at the 4:3 size and the plugin stretches it over the
-- whole output once you fullscreen it with the compositor bind.
--
--   Steam launch options:  -vulkan -window -w 1920 -h 1440 -vulkan
--   in game: aspect 4:3, 1920x1440 (4:3 at 1440p), then SUPER fullscreen.
--
-- The plugin is a built binary, not tracked here. hyprpm wants sudo for its
-- state store, so it is built by hand from hyprwm/hyprland-plugins against the
-- installed hyprland headers (~/.local/src/hyprland-plugins/rebuild), and has
-- to be rebuilt after every Hyprland update (the API hash must match). Missing
-- .so => the block is skipped and everything else keeps working.
-- https://github.com/hyprwm/hyprland-plugins/tree/main/csgo-vulkan-fix
local VKFIX = os.getenv("HOME") .. "/.local/lib/hyprland/plugins/csgo-vulkan-fix.so"
local vkfix_so = io.open(VKFIX, "r")
if vkfix_so then
    vkfix_so:close()
    -- load is idempotent across `hyprctl reload`; pcall so a stale build after
    -- a Hyprland update only costs the stretch, not the config.
    local ok, err = pcall(hl.plugin.load, VKFIX)
    if ok and hl.plugin.csgo_vulkan_fix then
        hl.config({ plugin = { csgo_vulkan_fix = { fix_mouse = true } } })
        hl.plugin.csgo_vulkan_fix.vkfix_app({ app = "cs2", w = 1920, h = 1440 })
    else
        hl.notification.create({ text = "games.lua: csgo-vulkan-fix not loaded (rebuild?): " .. tostring(err), timeout = 8000 })
    end
end
