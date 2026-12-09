-- rc.lua for AwesomeWM on Termux X11
-- Compatible with: picom, feh, rofi, xfce4-terminal  (bar, dashboard1 and
-- notifications are Lua modules with rubato animations)

-- =========================================
-- LIBRARIES
-- =========================================
local gears = require("gears")
awful = require("awful")
require("awful.autofocus")
local beautiful = require("beautiful")
local wibox = require("wibox")
local notifs = require("ui.notifications")

-- =========================================
-- DEFAULT CURSOR: Bibata-Material-Cloud-Light
-- =========================================
-- Copy the folder  Bibata-Material-Cloud-Light  (the one that has  cursors/  inside) to
-- ~/.config/awesome/fonts/   (it is also found in ~/.config/awesome/ and in
-- ~/.config/awesome-vertical/fonts/).  If it doesn't show up, capitaine-cursors-light is used.
--
-- Why this goes BEFORE everything else: Awesome loads its own cursors (the bar's,
-- the dashboard's, the popups'...) only ONCE at startup, reading  Xcursor.theme  from xrdb. If the
-- theme were applied later (autostart), it would only reach the outside apps:
-- over the bar the pointer would look different. So the theme is left ready in xrdb here and, if
-- Awesome had started with another one, it restarts ONCE (before launching picom, feh, etc.).
local CURSOR = {
    theme        = "Bibata-Material-Cloud-Light",
    fallback     = "capitaine-cursors-light",
    size         = 32,
    restart_once = true,
}

do
    local gfs  = gears.filesystem
    local home = os.getenv("HOME") or ""
    local cfg  = (gfs.get_configuration_dir():gsub("/$", ""))
    local logf = home .. "/.cache/awesome-cursor.log"

    os.execute("mkdir -p " .. "'" .. home .. "/.cache'")
    local function log(msg)
        local f = io.open(logf, "a")
        if f then f:write(os.date("%F %T "), msg, "\n") f:close() end
    end
    local function q(x) return "'" .. tostring(x):gsub("'", "'\\''") .. "'" end
    local function has_theme(parent, name)
        return gfs.dir_readable(parent .. "/" .. name .. "/cursors")
    end

    -- 1) where the theme folder is
    local prefix = os.getenv("PREFIX") or "/data/data/com.termux/files/usr"
    local parents = {
        cfg .. "/fonts", cfg, cfg .. "/cursors",
        home .. "/.config/awesome-vertical/fonts",
        home .. "/.icons", home .. "/.local/share/icons", prefix .. "/share/icons",
    }
    local theme, where = CURSOR.fallback, nil
    for _, d in ipairs(parents) do
        if has_theme(d, CURSOR.theme) then theme, where = CURSOR.theme, d break end
    end
    if where then
        -- Xcursor looks in ~/.icons, ~/.local/share/icons and /usr/share/icons: if the theme is in
        -- another folder (awesome's), it is linked from ~/.icons so EVERYTHING finds it
        local std = (where == home .. "/.icons") or (where == home .. "/.local/share/icons")
                    or (where == prefix .. "/share/icons")
        if not std and not has_theme(home .. "/.icons", theme) then
            os.execute("mkdir -p " .. q(home .. "/.icons") .. " && ln -sfn " ..
                       q(where .. "/" .. theme) .. " " .. q(home .. "/.icons/" .. theme))
            log("enlace ~/.icons/" .. theme .. " -> " .. where .. "/" .. theme)
        end
        log("theme found at " .. where)
    else
        log("could not find " .. CURSOR.theme .. "; using " .. CURSOR.fallback)
    end

    -- 2) ~/.Xresources (everything else is kept, only the Xcursor.* lines are replaced)
    local xr = home .. "/.Xresources"
    local keep = {}
    local f = io.open(xr, "r")
    if f then
        for line in f:lines() do
            if not line:match("^%s*Xcursor%.theme") and not line:match("^%s*Xcursor%.size") then
                keep[#keep + 1] = line
            end
        end
        f:close()
    end
    keep[#keep + 1] = "Xcursor.theme: " .. theme
    keep[#keep + 1] = "Xcursor.size: " .. CURSOR.size
    f = io.open(xr, "w")
    if f then f:write(table.concat(keep, "\n"), "\n") f:close() end

    -- 3) which theme is Awesome starting with? (what xrdb has RIGHT NOW)
    local function xrdb_theme()
        local p = io.popen("xrdb -query 2>/dev/null")
        if not p then return nil end
        local out = p:read("*a") or ""
        p:close()
        return out:match("[Xx]cursor%.theme:%s*([^\r\n]-)%s*[\r\n]")
    end
    local before = xrdb_theme()
    if before ~= theme then
        os.execute("xrdb -merge " .. q(xr) .. " 2>/dev/null")
        local after = xrdb_theme()
        log("xrdb: " .. tostring(before) .. " -> " .. tostring(after))
        if CURSOR.restart_once and after == theme then
            log("one-time Awesome restart to load the cursor " .. theme)
            awesome.restart()
        end
    end

    CURSOR.active = theme
end

-- =========================================
-- HELPER: Rounded corners
-- =========================================
-- titlebars_enabled = true is GLOBAL (see RULES below: any normal/dialog
-- window), so the radius is applied to all of them in the
-- "request::titlebars" signal, not just terminal/thunar/audacious/firefox.
-- NOTE: c.shape clips the WHOLE window, titlebar included (the 3-button
-- bar is not a separate window, so its own .shape does nothing).
-- That's why the client is rounded on all 4 corners, so the left corners,
-- which are the 3-button bar's, are rounded too.
local ROUND_RADIUS = 16

local function shape_rounded(cr, w, h)
    gears.shape.rounded_rect(cr, w, h, ROUND_RADIUS)
end

-- maximized / fullscreen: square corners
local function update_round_shape(c)
    if not c.valid or not c._round_ready then return end
    if c.maximized or c.fullscreen then
        c.shape = gears.shape.rectangle
    else
        c.shape = shape_rounded
    end
end

client.connect_signal("property::maximized", update_round_shape)
client.connect_signal("property::fullscreen", update_round_shape)

-- =========================================
-- HELPER: Identify specific applications ignoring case
-- =========================================
local function is_target_app(c)
    if not c then return false end
    local cls = string.lower(c.class or "")
    local inst = string.lower(c.instance or "")
    return (string.find(cls, "xfce4%-terminal") or
            string.find(cls, "thunar") or
            string.find(cls, "audacious") or
            string.find(cls, "firefox") or
            string.find(inst, "navigator") or
            string.find(cls, "navigator"))
end

-- =========================================
-- Smart function to move windows
-- =========================================
local function smart_move(dx, dy)
    local c = client.focus
    if c and (is_target_app(c) or not lock_mode_enabled) then
        c:relative_move(dx, dy, 0, 0)
    end
end

-- =========================================
-- Smart function to resize windows
-- =========================================
local function smart_resize(dw, dh)
    local c = client.focus
    if c and (is_target_app(c) or not lock_mode_enabled) then
        local g = c:geometry()
        c:geometry({
            x = g.x,
            y = g.y,
            width = math.max(100, g.width + dw),
            height = math.max(100, g.height + dh)
        })
    end
end

-- =========================================
-- VARIABLES
-- =========================================
terminal = "xfce-terminal --hide-menubar"
modkey = "Mod4"

-- =========================================
-- THEME
-- =========================================
beautiful.init(gears.filesystem.get_themes_dir() .. "default/theme.lua")
beautiful.bg_normal = "#090E20"

-- =========================================
-- AUTOSTART
-- =========================================
awful.spawn.with_shell("feh --bg-fill ~/.config/Wallpaper/wallpaper.jpg &")
-- picom with blur for the powermenu ("splash" window); if the config doesn't exist, plain picom
awful.spawn.with_shell([[
  CONF="$HOME/.config/awesome/assets/picom/picom.conf"
  pkill -x picom 2>/dev/null; sleep 0.3
  if [ -f "$CONF" ]; then picom --config "$CONF" > "$HOME/.cache/picom.log" 2>&1 &
  else picom & fi
]])
-- root cursor (desktop background): the same theme the block above already set up
awful.spawn.with_shell(string.format([[
    export XCURSOR_THEME='%s' XCURSOR_SIZE=%d
    xrdb -merge ~/.Xresources
    xsetroot -cursor_name left_ptr
]], CURSOR.active, CURSOR.size))

-- =========================================
-- LAYOUTS
-- =========================================
awful.layout.layouts = {
    awful.layout.suit.tile,      -- Grid
    awful.layout.suit.floating,  -- Floating
    awful.layout.suit.max        -- Fullscreen
}


-- =========================================
-- TAGS
-- =========================================
awful.screen.connect_for_each_screen(function(s)
    awful.tag({ "1", "2", "3", "4", "5" }, s, awful.layout.layouts[1])

    -- Dashboard (Super-button on the bar) and vertical bar, now in Lua
    s.mydash = require("ui.dashboard1").build(s)
    s.mybar  = require("ui.bar").build(s, {
        on_dashboard = function() s.mydash.toggle() end,
    })
end)

-- Notification panel + popups + song notices
notifs.init()

-- =========================================
-- KEYS
-- =========================================
globalkeys = gears.table.join(
    awful.key({ "Control" }, "Return", function ()
        notifs.launching("terminal")
        awful.spawn("xfce4-terminal --hide-menubar")
    end),

    awful.key({ "Mod1" }, "r", awesome.restart),
    awful.key({ "Mod1" }, "q", awesome.quit),
    awful.key({ "Control" }, "d", function () awful.spawn.with_shell("rofi -show drun") end),

    awful.key({ "Control" }, "Left",  function () smart_move(-20, 0) end),
    awful.key({ "Control" }, "Down",  function () smart_move(0, 20) end),
    awful.key({ "Control" }, "Up",    function () smart_move(0, -20) end),
    awful.key({ "Control" }, "Right", function () smart_move(20, 0) end),

    awful.key({ "Mod1" }, "Left",  function() smart_resize(-20, 0) end),
    awful.key({ "Mod1" }, "Down",  function() smart_resize(0, 20) end),
    awful.key({ "Mod1" }, "Up",    function() smart_resize(0, -20) end),
    awful.key({ "Mod1" }, "Right", function() smart_resize(20, 0) end),

    -- Full-screen screenshot with maim (Alt + /)
    awful.key({ "Mod1" }, "/", function ()
        local file = os.getenv("HOME") .. "/storage/downloads/Screenshot_" .. os.date("%Y%m%d_%H%M%S") .. ".png"
        local cmd = "mkdir -p \"$HOME/storage/downloads\" && maim -u '" .. file .. "' && echo ok"
        awful.spawn.easy_async_with_shell(cmd, function(out)
            if out and out:match("ok") then notifs.screenshot_ready(file) end
        end)
    end),

    -- Area screenshot with slop + maim (Alt + -)
    awful.key({ "Mod1" }, "-", function ()
        local file = os.getenv("HOME") .. "/storage/downloads/Screenshot_" .. os.date("%Y%m%d_%H%M%S") .. ".png"
        local cmd = "mkdir -p \"$HOME/storage/downloads\"; geo=$(slop -b 6 -c 0.686,0.780,0.980,1) && maim -u -g \"$geo\" '" .. file .. "'; " ..
                    "if [ -s '" .. file .. "' ]; then echo ok; else rm -f '" .. file .. "'; fi"
        awful.spawn.easy_async_with_shell(cmd, function(out)
            if out and out:match("ok") then notifs.screenshot_ready(file) end
        end)
    end),

    -- Quick popup test (Alt + n)
    awful.key({ "Mod1" }, "n", function ()
        notifs.notify { app = "Test", title = "Test popup", body = "If you can see this, popups work." }
    end),

    awful.key({ "Control" }, "n", function ()
        awful.spawn.with_shell("pkill -f selector_gtk.py")
    end,
    {description = "Close GTK selector", group = "launcher"})
)
root.keys(globalkeys)

-- =========================================
-- GLOBAL VARIABLES AND BUTTONS
-- =========================================
mouse_mode_enabled = false
lock_mode_enabled = true
local last_click_time = 0
local double_click_interval = 0.30

clientbuttons = gears.table.join(
    awful.button({}, 1, function(c)
        c:emit_signal("request::activate", "mouse_click", {raise = true})
        if mouse_mode_enabled and not lock_mode_enabled then
            local current_time = os.clock()
            if current_time - last_click_time < double_click_interval then
                awful.mouse.client.resize(c)
            end
            last_click_time = current_time
        end
    end),
    awful.button({ "Mod1" }, 1, function(c)
        c:emit_signal("request::activate", "mouse_click", {raise = true})
        if mouse_mode_enabled and not lock_mode_enabled then
            awful.mouse.client.move(c)
        end
    end)
)

-- menu1 (context menu) is a Lua module: ~/.config/awesome/ui/menu1.lua (show(x, y) / hide())
local function menu1(fn, ...)
    local ok, m = pcall(require, "ui.menu1")
    if ok and type(m) == "table" and type(m[fn]) == "function" then m[fn](...) end
end

root.buttons(gears.table.join(
    -- RIGHT CLICK -> CONTEXT MENU
    awful.button({}, 3, function()
        local coords = mouse.coords()
        menu1("show", coords.x + 8, coords.y + 8)
    end),

    -- LEFT CLICK -> CLOSE MENU
    awful.button({}, 1, function()
        menu1("hide")
    end)
))

-- =========================================
-- RULES
-- =========================================
awful.rules.rules = {
    {
        -- Base rule for ALL windows
        rule = {},
        properties = {
            border_width = 0,
            focus = awful.client.focus.filter,
            raise = true,
            floating = true,
            placement = awful.placement.centered + awful.placement.no_offscreen,
            size_hints_honor = false,
            screen = awful.screen.preferred,
            titlebars_enabled = false, -- default OFF; the global rule below turns it on for normal/dialog
            buttons = clientbuttons,
        },
        callback = function(c)
            awful.placement.centered(c, nil)
        end
    },
    {
        -- The 3 dots, GLOBAL: like AlphaTechnolog (configuration/rules.lua), any
        -- normal or dialog window gets them automatically, without listing apps one by one.
        rule_any = { type = { "normal", "dialog" } },
        properties = {
            titlebars_enabled = true,
        }
    },
    {
        -- Rule for Terminal, Thunar, and Audacious
        rule_any = { class = { "Xfce4-terminal", "Thunar", "thunar", "Audacious", "audacious" } },
        properties = {
            width  = 650,
            height = 400,
            placement = awful.placement.centered,
        },
        callback = function(c)
            awful.placement.centered(c, nil)
        end
    },
    {
        -- SPECIFIC rule for Firefox with all its possible name variations
        rule_any = {
            class = { "Firefox", "firefox", "Navigator", "firefox-esr", "Firefox-esr" },
            instance = { "Navigator", "firefox", "firefox-esr" }
        },
        properties = {
            floating = true,
            width  = 900,
            height = 550,
            placement = awful.placement.centered,
            size_hints_honor = false,
        },
        callback = function(c)
            -- Initial centering
            awful.placement.centered(c, nil)

            -- Magic delay: Forces the position and BUTTONS once Firefox manages to load
            gears.timer.delayed_call(function()
                if c.valid then
                    awful.placement.centered(c, nil)
                    c:emit_signal("request::titlebars")
                end
            end)
        end
    },
    {
        -- Powermenu: must NEVER have a titlebar. It goes LAST to beat the
        -- global rule above (otherwise the power menu popup would get the 3 dots).
        rule = { instance = "powermenu" },
        properties = {
            floating = true,
            border_width = 0,
            titlebars_enabled = false,
            sticky = true,
            ontop = true,
            skip_taskbar = true,
        }
    },
}

-- =========================================
-- SIGNALS AND MAC/IOS BUTTON ENVIRONMENT
-- =========================================
local function create_dot_button(color, action)
    local button = wibox.widget {
        markup = '<span foreground="' .. color .. '">●</span>',
        font   = "Sans 14",
        align  = "center",
        valign = "center",
        widget = wibox.widget.textbox
    }
    button:buttons(gears.table.join(
        awful.button({ }, 1, action)
    ))
    return button
end

client.connect_signal("request::titlebars", function(c)
    -- HERE IS THE TRICK: We remove the name filter.
    -- If the window reaches this function, it is because the rules above allowed "titlebars_enabled = true"
    c.border_width = 0

    -- Rounded corners on all 4 corners (includes the 3-button bar's)
    c._round_ready = true
    update_round_shape(c)

    local sidebar = awful.titlebar(c, {
        position = "left",
        size     = 40,
        bg       = "#090E20"
    })

    sidebar:setup {
        {
            {
                create_dot_button("#ed6a7f", function() c:kill() end),
                create_dot_button("#f2d68f", function() c.minimized = true end),
                create_dot_button("#a8e8c0", function()
                    c.maximized = not c.maximized
                    c:raise()
                end),
                spacing = 14,
                layout  = wibox.layout.fixed.vertical
            },
            top    = 22,
            left   = 14,
            right  = 0,
            widget = wibox.container.margin
        },
        nil,
        nil,
        layout = wibox.layout.align.vertical
    }
end)

-- (The NAUGHTY -> Lua panel bridge now lives in ui/sysnotify.lua, next to the
-- popup render; it connects itself, from notifs.init() above.)

-- (The layout icon and its tooltip are now handled by bar/init.lua directly.)
