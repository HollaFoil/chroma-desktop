-- Everything a key can do, with its default bind. Rebinding happens in the
-- settings UI (Arch button > Settings > Keybinds) and lands in
-- state/keybinds.json; the ids below are what that file refers to, so rename
-- one and its override is orphaned. See lib/actions.lua for the fields.
-- Binds reference: https://wiki.hypr.land/Configuring/Basics/Binds/
local A = require("lib.actions")

local HOME = os.getenv("HOME")
local terminal    = "kitty"
local fileManager = "nemo"
local menu        = "qs ipc call launcher toggle"

local mainMod = "SUPER" -- Sets "Windows" key as main modifier

A.categories({ "Apps", "Windows", "Workspaces", "Utilities", "While drawing", "Session", "Media" })

------------------
----   APPS   ----
------------------

A.define({ id = "app.terminal", name = "Terminal (kitty)", category = "Apps",
           keys = { mainMod .. " + Q" }, run = hl.dsp.exec_cmd(terminal) })
A.define({ id = "app.files", name = "File manager (nemo)", category = "Apps",
           keys = { mainMod .. " + E" }, run = hl.dsp.exec_cmd(fileManager) })
A.define({ id = "app.launcher", name = "App launcher", category = "Apps",
           keys = { mainMod .. " + R" }, run = hl.dsp.exec_cmd(menu) })

------------------
----  WINDOWS ----
------------------

A.define({ id = "win.close", name = "Close window", category = "Windows",
           keys = { mainMod .. " + C" }, run = hl.dsp.window.close() })
A.define({ id = "win.float", name = "Toggle floating", category = "Windows",
           keys = { mainMod .. " + V" }, run = hl.dsp.window.float({ action = "toggle" }) })
A.define({ id = "win.pseudo", name = "Pseudo-tile", category = "Windows",
           keys = { mainMod .. " + P" }, run = hl.dsp.window.pseudo() })

-- "Fake" fullscreen: the client is TOLD it is fullscreen (so it drops its own
-- chrome and renders a fullscreen layout) while Hyprland leaves the window at
-- its normal tiled geometry. Verified live: size stayed [961, 671] with
-- fullscreenClient going 0 -> 2.
--
-- Not the old `fakefullscreen` dispatcher, which is gone in 0.56. The API is
-- fullscreen_state{ internal, client } where both are REQUIRED and take the
-- mode ints 0 = none, 1 = maximized, 2 = fullscreen. internal = 0 is what
-- keeps the window its current size; client = 2 is the lie the app is told.
-- action = "toggle" makes the one bind flip both ways.
--
-- SUPER + SHIFT + F is real fullscreen, for when you do want the whole screen.
A.define({ id = "win.fake_fullscreen", name = "Fake fullscreen (window keeps its size)", category = "Windows",
           keys = { mainMod .. " + F" },
           run = hl.dsp.window.fullscreen_state({ internal = 0, client = 2, action = "toggle" }) })
A.define({ id = "win.fullscreen", name = "Real fullscreen", category = "Windows",
           keys = { mainMod .. " + SHIFT + F" },
           run = hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }) })
A.define({ id = "win.togglesplit", name = "Toggle split direction", category = "Windows",
           keys = { mainMod .. " + J" }, run = hl.dsp.layout("togglesplit") })    -- dwindle only

local ARROWS = { "left", "right", "up", "down" }
A.define({ id = "win.focus", name = "Move focus", category = "Windows",
           params = ARROWS, params_label = "Arrows", keys = { mainMod },
           run = function(dir) return hl.dsp.focus({ direction = dir }) end })
-- Hyprland refuses to move a fullscreen window by direction ("Can't move
-- fullscreen window"), but moving it to the monitor in that direction works
-- and keeps it fullscreen (verified with a fullscreen Unity player: it landed
-- on the other output and re-created its swapchain at that output's size). So
-- the same key does that for a fullscreen window. pcall: the monitor move
-- errors when there is nothing in that direction, and that is not worth a
-- warning.
local MONITOR_DIR = { left = "l", right = "r", up = "u", down = "d" }
A.define({ id = "win.move", name = "Move window", category = "Windows",
           params = ARROWS, params_label = "Arrows", keys = { mainMod .. " + SHIFT" },
           run = function(dir)
               return function()
                   local w = hl.get_active_window()
                   if w and w.fullscreen ~= 0 then
                       pcall(hl.dispatch, hl.dsp.window.move({ monitor = MONITOR_DIR[dir] }))
                   else
                       hl.dispatch(hl.dsp.window.move({ direction = dir }))
                   end
               end
           end })

-- Cycle windows on the current workspace (there was no alt-tab bind at all).
-- Forward only: cycle_next accepts "prev" / { prev = true } / { last = true }
-- without complaining but ignores every one of them and always steps forward
-- (checked against a known cycle order with four windows), so a reverse bind
-- would silently do the wrong thing. SUPER + arrows moves focus spatially.
A.define({ id = "win.cycle", name = "Cycle windows on this workspace", category = "Windows",
           keys = { mainMod .. " + TAB", "ALT + TAB" }, run = hl.dsp.window.cycle_next() })

-- Move/resize windows with mainMod + LMB/RMB and dragging
A.define({ id = "win.drag", name = "Move window (drag)", category = "Windows",
           keys = { mainMod .. " + mouse:272" }, keys_label = mainMod .. " + LMB drag",
           run = hl.dsp.window.drag(), flags = { mouse = true } })

-- The same gesture on a fullscreen window. Hyprland rejects the drag itself,
-- and taking the window out of fullscreen for the duration is worse: the
-- client relayouts twice and restoring fullscreen afterwards put the window
-- back on its original monitor when tried. What does work on a fullscreen
-- window is a monitor-targeted move, so: press remembers the fullscreen window
-- under the pointer, release moves it to the monitor the pointer is over now.
-- Nothing happens for tiled/floating windows (win.drag handles those) or when
-- the pointer is released over the same monitor. Two hidden actions because a
-- bind is press or release, not both; they share win.drag's default keys.
local fullscreen_drag = nil
A.define({ id = "win.drag_fullscreen_press", name = "Move fullscreen window (drag, press)", category = "Windows",
           keys = { mainMod .. " + mouse:272" }, cheatsheet = false,
           run = function()
               fullscreen_drag = nil
               local m = hl.get_monitor_at_cursor()
               local ws = m and m.active_workspace
               local w = ws and ws.fullscreen_window
               if w then fullscreen_drag = { address = w.address, monitor = m.name } end
           end })
A.define({ id = "win.drag_fullscreen_release", name = "Move fullscreen window (drag, release)", category = "Windows",
           keys = { mainMod .. " + mouse:272" }, cheatsheet = false, flags = { release = true },
           run = function()
               local d = fullscreen_drag
               fullscreen_drag = nil
               local m = hl.get_monitor_at_cursor()
               if not d or not m or m.name == d.monitor then return end
               pcall(hl.dispatch, hl.dsp.window.move({ window = "address:" .. d.address, monitor = m.name }))
           end })
A.define({ id = "win.resize_drag", name = "Resize window (drag)", category = "Windows",
           keys = { mainMod .. " + mouse:273" }, keys_label = mainMod .. " + RMB drag",
           run = hl.dsp.window.resize(), flags = { mouse = true } })

-- lock: without it the translucent-all rule is re-applied on every focus
-- change and fights the prop (visible as flicker while hovering)
A.define({ id = "win.opaque", name = "Toggle window opaque (for video)", category = "Windows",
           keys = { mainMod .. " + T" },
           run = hl.dsp.window.set_prop({ prop = "opaque", value = "toggle", lock = true }) })

--------------------
----  WORKSPACES ----
--------------------

-- Workspaces are per monitor: SUPER+1..5 is the 1st..5th workspace of the
-- monitor the pointer is over, so both hands stay home and no key past 5 is
-- needed. The actual ids behind them are banked (1-5, 11-15, 21-25) because
-- Hyprland has one global set of workspaces; lib/workspaces.lua owns that map
-- and the bar relabels each bank 1-5. Point at another monitor and the same
-- five keys drive it.
--
-- SHIFT throws the focused window at that workspace, which means dropping it
-- on another monitor is SUPER+SHIFT+N with the pointer over that monitor.
local WSlib = require("lib.workspaces")
local WS = {}
for n = 1, WSlib.PER_MON do WS[n] = n end

--- nil when the pointed monitor has fewer than n workspaces: better to do
--- nothing than to jump to some other monitor's.
local function on_pointed(n, dispatch)
    return function()
        local ws = WSlib.nth_pointed(n)
        if ws then hl.dispatch(dispatch(ws)) end
    end
end

A.define({ id = "ws.focus", name = "Switch to workspace (pointed monitor)", category = "Workspaces",
           params = WS, key_of = tostring, params_label = "1-5", keys = { mainMod },
           run = function(n)
               return on_pointed(n, function(ws) return hl.dsp.focus({ workspace = tostring(ws) }) end)
           end })
A.define({ id = "ws.move", name = "Move window to workspace (pointed monitor)", category = "Workspaces",
           params = WS, key_of = tostring, params_label = "1-5", keys = { mainMod .. " + SHIFT" },
           run = function(n)
               return on_pointed(n, function(ws) return hl.dsp.window.move({ workspace = tostring(ws) }) end)
           end })

-- Scroll through existing workspaces with mainMod + scroll
A.define({ id = "ws.scroll", name = "Cycle workspaces", category = "Workspaces",
           params = { "mouse_down", "mouse_up" }, params_label = "Scroll", keys = { mainMod },
           run = function(wheel)
               return hl.dsp.focus({ workspace = wheel == "mouse_down" and "e+1" or "e-1" })
           end })

-- Special workspace (scratchpad).
A.define({ id = "ws.special", name = "Toggle scratchpad", category = "Workspaces",
           keys = { mainMod .. " + S" }, run = hl.dsp.workspace.toggle_special("magic") })
A.define({ id = "ws.to_special", name = "Send window to scratchpad", category = "Workspaces",
           keys = { mainMod .. " + ALT + S" }, run = hl.dsp.window.move({ workspace = "special:magic" }) })

-------------------
----  UTILITIES ----
-------------------

-- ~/.local/bin/snip: freezes the screen, then crop / draw / copy / save in satty
A.define({ id = "util.screenshot", name = "Screenshot (crop, draw, copy, save)", category = "Utilities",
           keys = { mainMod .. " + SHIFT + S" }, run = hl.dsp.exec_cmd(HOME .. "/.local/bin/snip") })
-- the shell's instant replay buffer (record panel): runs while a game is open
A.define({ id = "util.replay", name = "Save instant replay", category = "Utilities",
           keys = { mainMod .. " + G" }, run = hl.dsp.exec_cmd("qs ipc call record saveReplay") })
A.define({ id = "util.clips", name = "Clips (watch, cut, send to Discord)", category = "Utilities",
           keys = { mainMod .. " + SHIFT + G" }, run = hl.dsp.exec_cmd("qs ipc call clips toggle") })
-- Screen ink (Services/Draw.qml), for coaching over a game: draw on the
-- monitor under the pointer, then back to the game with the ink left on top.
-- Universal, so the same keys work inside the draw submap.
local function ink(name) return hl.dsp.global("quickshell:draw." .. name) end
A.define({ id = "util.draw", name = "Draw on screen (toggle; the ink stays)", category = "Utilities",
           keys = { mainMod .. " + D" }, flags = { submap_universal = true }, run = ink("toggle") })
A.define({ id = "util.draw_clear", name = "Clear the screen ink", category = "Utilities",
           keys = { mainMod .. " + SHIFT + D" }, flags = { submap_universal = true }, run = ink("clearAll") })

A.define({ id = "util.notifications", name = "Toggle notification panel", category = "Utilities",
           keys = { mainMod .. " + SHIFT + N" }, run = hl.dsp.exec_cmd("qs ipc call notifs toggle") })
A.define({ id = "util.clipboard", name = "Clipboard history", category = "Utilities",
           keys = { mainMod .. " + SHIFT + C" }, run = hl.dsp.exec_cmd("qs ipc call clip toggle") })
A.define({ id = "util.wallpaper", name = "Wallpaper picker", category = "Utilities",
           keys = { mainMod .. " + W" }, run = hl.dsp.exec_cmd("qs ipc call wallstrip toggle") })
A.define({ id = "util.settings", name = "Settings", category = "Utilities",
           keys = { mainMod .. " + comma" }, run = hl.dsp.exec_cmd("qs ipc call settings toggle") })
A.define({ id = "util.cheatsheet", name = "This cheatsheet", category = "Utilities",
           keys = { mainMod .. " + slash" }, run = hl.dsp.exec_cmd("qs ipc call cheatsheet toggle") })

------------------------
----  WHILE DRAWING ----
------------------------

-- The shell enters the "draw" submap while drawing (SUPER + D). The ink layer
-- never takes the keyboard from a game if it can help it, so these keys reach
-- the ink through Hyprland; any key not bound here still goes to the focused
-- window. Defaults sit on the left hand, next to the mouse. Escape leaves the
-- submap itself, so it gets out even when the shell is gone.
local drawing = "While drawing"
local function draw(id, name, keys, flags)
    A.define({ id = "draw." .. id, name = name, category = drawing, keys = keys, flags = flags,
               submap = "draw", cheatsheet = false, run = ink(id) })
end
A.define({ id = "draw.done", name = "Stop drawing (the ink stays)", category = drawing,
           keys = { "Escape" }, submap = "draw", cheatsheet = false,
           run = function()
               hl.dispatch(hl.dsp.submap("reset"))
               hl.dispatch(ink("done"))
           end })
draw("brush",   "Brush",                 { "B" })
draw("arrow",   "Arrow",                 { "A" })
draw("line",    "Line",                  { "R" })
draw("circle",  "Circle",                { "C" })
draw("square",  "Square",                { "S" })
draw("eraser",  "Eraser (whole strokes)", { "E" })
draw("undo",    "Undo",                  { "CTRL + Z" }, { repeating = true })
draw("redo",    "Redo",                  { "CTRL + SHIFT + Z", "CTRL + Y" }, { repeating = true })
draw("wipe",    "Clear this monitor",    { "X", "Delete" })
draw("thinner", "Thinner",               { "Q", "bracketleft" })
draw("thicker", "Thicker",               { "W", "bracketright" })
-- in Services/Draw.qml's inks order
for i, name in ipairs({ "blue", "orange", "white", "black", "theme primary", "theme secondary", "theme tertiary" }) do
    draw("ink" .. i, "Ink: " .. name, { tostring(i) })
end

-----------------
----  SESSION ----
-----------------

A.define({ id = "session.exit", name = "Exit Hyprland", category = "Session",
           keys = { mainMod .. " + M" },
           run = hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'") })
-- The shell locks (Lock/LockSession.qml); hyprlock is the fallback when the
-- shell is not running.
A.define({ id = "session.lock", name = "Lock screen", category = "Session",
           keys = { mainMod .. " + L" }, flags = { locked = true },
           run = hl.dsp.exec_cmd("qs ipc call lock lock || hyprlock") })

---------------
----  MEDIA ----
---------------

-- Laptop multimedia keys for volume and LCD brightness. Off the cheatsheet:
-- the keycaps say what they do.
local media = { locked = true, repeating = true }
A.define({ id = "media.volume_up", name = "Volume up", category = "Media", cheatsheet = false,
           keys = { "XF86AudioRaiseVolume" }, flags = media,
           run = hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+") })
A.define({ id = "media.volume_down", name = "Volume down", category = "Media", cheatsheet = false,
           keys = { "XF86AudioLowerVolume" }, flags = media,
           run = hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-") })
A.define({ id = "media.mute", name = "Mute", category = "Media", cheatsheet = false,
           keys = { "XF86AudioMute" }, flags = media,
           run = hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle") })
A.define({ id = "media.mic_mute", name = "Mute microphone", category = "Media", cheatsheet = false,
           keys = { "XF86AudioMicMute" }, flags = media,
           run = hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle") })
A.define({ id = "media.brightness_up", name = "Brightness up", category = "Media", cheatsheet = false,
           keys = { "XF86MonBrightnessUp" }, flags = media,
           run = hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%+") })
A.define({ id = "media.brightness_down", name = "Brightness down", category = "Media", cheatsheet = false,
           keys = { "XF86MonBrightnessDown" }, flags = media,
           run = hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%-") })

-- Requires playerctl. Spotify first, like the bar's transport: a bare playerctl
-- takes the first player, often a browser tab
local player = "playerctl -p spotify,%any "
A.define({ id = "media.next", name = "Next track", category = "Media", cheatsheet = false,
           keys = { "XF86AudioNext" }, flags = { locked = true }, run = hl.dsp.exec_cmd(player .. "next") })
-- media-fade fades Spotify in and out, and toggles any other player plainly
A.define({ id = "media.play_pause", name = "Play / pause", category = "Media", cheatsheet = false,
           keys = { "XF86AudioPause", "XF86AudioPlay" }, flags = { locked = true },
           run = hl.dsp.exec_cmd(HOME .. "/.local/bin/media-fade") })
A.define({ id = "media.previous", name = "Previous track", category = "Media", cheatsheet = false,
           keys = { "XF86AudioPrev" }, flags = { locked = true }, run = hl.dsp.exec_cmd(player .. "previous") })
