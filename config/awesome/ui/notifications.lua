-- ui/notifications.lua
-- Notification panel + popups, with rubato animations.
--
-- API:
--   local N = require("ui.notifications")
--   N.init()                          -- once, from rc.lua
--   N.notify { app=, title=, body=, image=, kind=, store= }
--   N.launching("terminal")           -- "Launching!" popup
--   N.screenshot_ready(file)          -- popup with Copy / Delete buttons
--   N.toggle_panel() / open_panel() / close_panel()

local awful = require("awful")
local gears = require("gears")
local wibox = require("wibox")
local ui    = require("lib.ui")
local I     = require("lib.icons")
local anim  = require("lib.anim")
local C     = ui.c

local M = {}

-- =========================================
-- CONFIG
-- =========================================
local sysnotify = require("ui.sysnotify") -- popup (toast) + naughty bridge, see ui/sysnotify.lua

local CFG = {
  music_cover   = 160,   -- cover art of the music card (was 100): bigger
  panel_margin  = 20,    -- x offset of the panel (same offset the popup uses in sysnotify, so they line up)
  panel_y       = 15,    -- panel y offset
  panel_w       = 500,   -- panel width
  panel_h_pct   = 0.97,  -- panel height (percent of the screen)

  -- Panel animation (rubato)
  panel_dur     = 0.35,

  removed_delay = 1.2, -- how long "Notification removed successfully" stays visible
  drag_step     = 90,  -- drag distance in px (touch) per card
}

local scripts_dir = ui.dir .. "scripts/"

-- =========================================
-- STATE
-- =========================================
local list    = {}   -- panel notifications (newest first)
local next_id = 1
local first   = 1    -- first visible card (scroll)

local panel, panel_anim, panel_target, panel_closed_x
local list_layout

local function primary()
  return screen.primary or screen[1]
end

local function q(s)
  return "'" .. (tostring(s):gsub("'", "'\\''")) .. "'"
end

local function file_exists(p)
  local f = io.open(p, "r")
  if f then f:close() return true end
  return false
end

-- =========================================
-- COMMON PARTS
-- =========================================
-- clickable WITHOUT the hand cursor in the notifications (used by the panel card)
local function click(w, fn) return ui.clickable(w, fn, true) end

-- =========================================
-- ACTIONS
-- =========================================

-- Error log for notifications (in case something fails silently):  cat ~/.cache/awesome-notify.log
local LOG = (os.getenv("HOME") or "") .. "/.cache/awesome-notify.log"
local function log(msg)
  local f = io.open(LOG, "a")
  if f then
    f:write(os.date("%F %T "), tostring(msg), "\n")
    f:close()
  end
end

-- Confirmation notice (copied / removed): SAME path as "Launching!" (regular M.notify:
-- popup + card in the panel, app "Screenshot", title "Screenshot"). It fires FIRST and
-- on the same click, just like  notifs.launching(...)  followed by awful.spawn(...).
local function confirm(body)
  local ok, err = pcall(M.notify, { app = "Screenshot", title = "Screenshot", body = body })
  if not ok then
    log("confirm(" .. body .. "): " .. tostring(err))
    -- fallback: through the external queue (logger.sh)
    awful.spawn.with_shell("bash " .. q(scripts_dir .. "logger.sh") ..
                           " Screenshot Screenshot " .. q(body))
  end
end

local function do_screenshot_copy(file)
  log("Copy clicked: " .. tostring(file))
  confirm("Screenshot copied successfully.")

  -- the real copy runs separately without waiting: the notice is already out
  if file and file ~= "" and file_exists(file) then
    local script = scripts_dir .. "screenshot_actions.sh"
    local cmd
    if file_exists(script) then
      cmd = "timeout 4 bash " .. q(script) .. " copy " .. q(file)
    else
      cmd = "(xclip -selection clipboard -t image/png -i " .. q(file) ..
            " || wl-copy < " .. q(file) .. ") 2>/dev/null"
    end
    awful.spawn.with_shell(cmd)
  end
end

-- Delete is VISUAL ONLY: it shows the notice but does NOT delete the screenshot.
local function do_screenshot_delete(file)
  log("Delete clicked (notice only, nothing is deleted): " .. tostring(file))
  confirm("Screenshot removed successfully.")
end

-- =========================================
-- PANEL: CARDS
-- =========================================
local function build_item(item)
  -- "removed" state: compact card
  if item.removed then
    local row = wibox.widget {
      ui.label { text = I.notif, size = 20, color = C.blue, box = 26, halign = "center" },
      ui.label { text = "Notification removed successfully", size = 16, bold = true },
      spacing = 12, layout = wibox.layout.fixed.horizontal,
    }
    -- thin card: it used to be 68 px tall (pad 16 + icon 36); now ~42 px
    return ui.margin(
      ui.box(row, { bg = C.card2, radius = 16, pad = { 8, 16, 8, 16 } }), 0, 0, 8, 0)
  end

  -- Header
  local app = ui.label { text = item.app, size = 22, bold = true, halign = "left" }
  local del = click(
    ui.label { text = I.trash, size = 20, color = C.red, halign = "right", box = 30 },
    function() M.remove(item.id) end)
  local header = ui.box(
    wibox.widget { first = app, third = del, layout = wibox.layout.align.horizontal },
    { bg = C.card2, radius = { 20, 20, 0, 0 }, pad = { 12, 18, 12, 18 } })

  -- Body
  local body
  local is_music = (item.app == "Music" or item.app == "Audacious")
  local has_img  = item.image and item.image ~= "" and item.image ~= "null"

  if is_music then
    item._cover = item._cover or ui.image(item.image, CFG.music_cover, CFG.music_cover, ui.rrect(14))
    local texts = wibox.widget {
      ui.label { text = item.title, size = 28, bold = true, halign = "center", wrap = true },
      ui.label { text = item.body,  size = 20, halign = "center", wrap = true },
      spacing = 6, layout = wibox.layout.fixed.vertical,
    }
    body = wibox.widget {
      first = item._cover,
      second = ui.margin(ui.center(texts), 0, 0, 0, 20),
      layout = wibox.layout.align.horizontal,
    }
  elseif has_img then
    -- usable width: panel 500 - panel padding 24 - card padding 30 = 446
    item._big = item._big or ui.image(item.image, 446, 220, ui.rrect(12))
    body = wibox.widget {
      ui.margin(item._big, 0, 0, 5, 0),
      {
        ui.label { text = item.title, size = 28, bold = true, halign = "center", wrap = true },
        ui.label { text = item.body,  size = 16, halign = "center", wrap = true },
        spacing = 3, layout = wibox.layout.fixed.vertical,
      },
      spacing = 10, layout = wibox.layout.fixed.vertical,
    }
  else
    local ic = ui.label { text = I.notif, size = 45, color = C.blue, halign = "center", box = 64 }
    -- text CENTERED in the space left to the right of the icon
    -- (Copy / Remove / Launching)
    local texts = wibox.widget {
      ui.label { text = item.title, size = 22, bold = true, halign = "center", wrap = true },
      ui.label { text = item.body,  size = 16, halign = "center", wrap = true },
      spacing = 6, layout = wibox.layout.fixed.vertical,
    }
    body = wibox.widget {
      first = ui.margin(ic, 0, 15, 0, 0),
      second = wibox.widget { texts, halign = "center", valign = "center", widget = wibox.container.place },
      layout = wibox.layout.align.horizontal,
    }
  end

  local card_body = ui.box(body, { bg = C.card, radius = { 0, 0, 20, 20 }, pad = { 15, 15, 15, 15 } })

  return ui.margin(
    ui.box(wibox.widget { header, card_body, layout = wibox.layout.fixed.vertical },
           { bg = C.card2, radius = 20 }),
    0, 0, 8, 0)
end

local function rebuild()
  if not list_layout then return end
  if first > #list then first = math.max(1, #list) end
  list_layout:reset()
  for i = first, #list do
    list_layout:add(build_item(list[i]))
  end
end

function M.remove(id)
  for _, it in ipairs(list) do
    if it.id == id and not it.removed then
      it.removed = true
      rebuild()
      gears.timer.start_new(CFG.removed_delay, function()
        for i, x in ipairs(list) do
          if x.id == id then table.remove(list, i) break end
        end
        rebuild()
        return false
      end)
      return
    end
  end
end

function M.clear()
  list = {}
  first = 1
  rebuild()
end

-- =========================================
-- API: NOTIFY
-- =========================================
-- Turns on a menu2 icon for a few seconds (if the module exists)
local function flash_icon(key)
  local ok, m2 = pcall(require, "ui.menu2")
  if ok and type(m2) == "table" and m2.flash then pcall(m2.flash, key) end
end

function M.notify(n)
  local item = {
    id    = next_id,
    app   = tostring(n.app or "System"),
    title = tostring(n.title or "Notification"),
    body  = tostring(n.body or n.message or ""),
    image = n.image or "",
  }
  next_id = next_id + 1

  if n.store ~= false then
    table.insert(list, 1, item)
    first = 1
    rebuild()
  end

  if n.popup ~= false then
    flash_icon("notif")
    if n.kind == "screenshot" then
      flash_icon("screenshot")
      sysnotify.show { kind = "screenshot", header = "Screenshot",
                        title = item.title, body = item.body, image = item.image,
                        on_copy   = function() do_screenshot_copy(item.image) end,
                        on_delete = function() do_screenshot_delete(item.image) end }
    elseif item.app == "Music" or item.app == "Audacious" then
      sysnotify.show { kind = "music", header = "Music",
                        title = item.title, body = item.body, cover = item.image,
                        on_prev = function() awful.spawn.with_shell("audtool playlist-reverse") end,
                        on_next = function() awful.spawn.with_shell("audtool playlist-advance") end }
    else
      sysnotify.show { kind = "plain", header = item.app,
                        title = item.title, body = item.body }
    end
  end
  return item.id
end

-- Replaces: logger.sh 'Launchers' 'Launching!' 'Launching <x>, please wait...'
function M.launching(what)
  M.notify {
    app = "Launchers", title = "Launching!",
    body = "Launching " .. what .. ", please wait...",
  }
end

-- Replaces: logger.sh 'Screenshot' 'Screenshot Is Ready!' 'Screenshot saved successfully' $FILE
function M.screenshot_ready(file)
  M.notify {
    app = "Screenshot", title = "Screenshot Is Ready!",
    body = "Screenshot saved successfully", image = file, kind = "screenshot",
  }
end

-- =========================================
-- PANEL: WINDOW
-- =========================================
local function panel_geometry()
  local g = primary().geometry
  local h = math.floor(g.height * CFG.panel_h_pct)
  return {
    x = g.x + g.width - CFG.panel_margin - CFG.panel_w,
    y = g.y + CFG.panel_y,
    w = CFG.panel_w,
    h = h,
  }
end

local function build_panel()
  local geo = panel_geometry()
  local sg  = primary().geometry
  panel_closed_x = sg.x + sg.width

  list_layout = wibox.widget { spacing = 8, layout = wibox.layout.fixed.vertical }

  -- Scroll: mouse wheel or finger drag (per card)
  local scroll = wibox.widget { list_layout, widget = wibox.container.background }
  scroll:buttons(gears.table.join(
    awful.button({}, 4, function()
      if first > 1 then first = first - 1; rebuild() end
    end),
    awful.button({}, 5, function()
      if first < #list then first = first + 1; rebuild() end
    end)
  ))
  local drag = { on = false, y0 = 0, f0 = 1 }
  scroll:connect_signal("button::press", function(_, _, _, b)
    if b == 1 then
      drag.on, drag.y0, drag.f0 = true, mouse.coords().y, first
    end
  end)
  scroll:connect_signal("button::release", function() drag.on = false end)
  scroll:connect_signal("mouse::leave", function() drag.on = false end)
  scroll:connect_signal("mouse::move", function()
    if not drag.on then return end
    local steps = math.floor((drag.y0 - mouse.coords().y) / CFG.drag_step)
    local nf = math.max(1, math.min(math.max(1, #list), drag.f0 + steps))
    if nf ~= first then first = nf; rebuild() end
  end)

  local title = ui.label { text = "Notifications", size = 34, bold = true,
                           halign = "center", valign = "top" }

  local content = ui.box(
    wibox.widget {
      first  = ui.margin(title, 0, 0, 5, 0),
      second = scroll,
      layout = wibox.layout.align.vertical,
    },
    { bg = C.bg, radius = 24, pad = { 12, 12, 12, 12 } })

  panel = wibox {
    screen  = primary(),
    type    = "dock",
    ontop   = true,
    visible = false,
    bg      = "#00000000",
    x = panel_closed_x, y = geo.y,
    width = geo.w, height = geo.h,
  }
  panel.widget = content

  panel_anim = anim.new {
    duration = CFG.panel_dur,
    pos      = panel_closed_x,
    on_update = function(x)
      if not panel then return end
      panel.x = math.floor(x + 0.5)
      if panel_target == 0 and x >= panel_closed_x - 0.5 then
        panel.visible = false
      end
    end,
  }
end

function M.open_panel()
  if not panel then return end
  local geo = panel_geometry()
  panel.y, panel.height = geo.y, geo.h
  first = 1
  rebuild()
  panel.visible = true
  panel_target = 1
  panel_anim:set(geo.x)
end

function M.close_panel()
  if not panel then return end
  panel_target = 0
  panel_anim:set(panel_closed_x)
end

function M.toggle_panel()
  if panel_target == 1 then M.close_panel() else M.open_panel() end
end

-- =========================================
-- EXTERNAL NOTIFICATION QUEUE (scripts -> popup), no awesome-client or dbus
-- logger.sh appends a line to ~/.cache/awesome-notify.queue:
--     app<TAB>title<TAB>message<TAB>image
-- and here we read it with `tail -F` (no polling, costs nothing while idle).
-- =========================================
local QUEUE = (os.getenv("HOME") or "") .. "/.cache/awesome-notify.queue"
local PIDF  = QUEUE .. ".pid"

local function handle_queue_line(line)
  local app, title, body, image = line:match("^(.-)\t(.-)\t(.-)\t(.*)$")
  if not app then return end
  if app == "Screenshot" and image ~= "" then
    M.screenshot_ready(image)
  else
    M.notify {
      app   = app ~= "" and app or "System",
      title = title,
      body  = body,
      image = image,
    }
  end
end

local function watch_queue()
  -- kills the tail of a previous awesome (restart with Alt+r), empties the queue and listens
  local cmd = table.concat({
    "mkdir -p \"$(dirname " .. q(QUEUE) .. ")\"",
    "if [ -f " .. q(PIDF) .. " ]; then o=$(cat " .. q(PIDF) .. "); " ..
      "grep -aq awesome-notify.queue /proc/$o/cmdline 2>/dev/null && kill $o 2>/dev/null; fi",
    ": > " .. q(QUEUE),
    "echo $$ > " .. q(PIDF),
    "exec tail -n 0 -F " .. q(QUEUE) .. " 2>/dev/null",
  }, "; ")
  awful.spawn.with_line_callback({ "sh", "-c", cmd }, { stdout = handle_queue_line })
end

-- =========================================
-- MUSIC: notifies when the song changes
-- =========================================
local function watch_music()
  local last, primed = nil, false
  gears.timer {
    timeout   = 3,
    autostart = true,
    call_now  = true,
    callback  = function()
      ui.sh("audtool current-song-tuple-data title 2>/dev/null; echo '|||'; " ..
            "audtool current-song-tuple-data artist 2>/dev/null",
        function(out)
          local title, artist = out:match("^(.-)%s*|||%s*(.-)$")
          title, artist = title or "", artist or ""
          local key = title .. "|" .. artist

          -- first check: it only remembers what was already playing (no notice at startup),
          -- but if Audacious wasn't open yet, the first song DOES notify.
          if not primed then
            primed = true
            if title ~= "" then last = key end
            return
          end
          if title == "" then last = nil return end
          if key == last then return end
          last = key

          local cover_script = scripts_dir .. "cover.sh"
          local function go(cover)
            M.notify { app = "Music", title = title, body = artist, image = cover or "" }
          end
          if file_exists(cover_script) then
            ui.sh("timeout 4 bash " .. q(cover_script) .. " 2>/dev/null", go)
          else
            go("")
          end
        end)
    end,
  }
end

-- =========================================
-- INIT
-- =========================================
local started = false
function M.init()
  if started then return end
  started = true
  build_panel()
  rebuild()
  sysnotify.connect_naughty(M.notify) -- bridge naughty -> this same pipeline (saves + popup)
  watch_queue()
  watch_music()
end

return M
