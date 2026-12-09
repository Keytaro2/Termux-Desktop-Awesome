-- ui/sysnotify.lua
-- Bridge to naughty + popup (toast) rendering/animation. Separate from
-- ui/notifications.lua (which keeps the panel/history, the external queue and
-- the music watcher).
--
-- API:
--   local sysnotify = require("ui.sysnotify")
--   sysnotify.show { kind=, header=, title=, body=, image=, cover=,
--                     on_copy=, on_delete=, on_prev=, on_next= }
--   sysnotify.hide(instant)
--   sysnotify.connect_naughty(notify_fn)  -- hooks naughty's request::display[_error]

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
local CFG = {
  popup_w            = 380,  -- popup width
  popup_margin       = 20,   -- x margin
  popup_y            = 15,   -- y offset
  popup_dur          = 0.35, -- seconds (rubato, no fade)
  popup_time         = 4,    -- seconds visible (simple popups)
  popup_time_actions = 6,    -- popups with buttons (Copy/Delete, Previous/Next)
}

local function primary()
  return screen.primary or screen[1]
end

local function click(w, fn) return ui.clickable(w, fn, true) end

local function pill_button(text, fn)
  local lbl = ui.label { text = text, size = 14, bold = true, halign = "center", color = C.fg }
  return click(
    ui.box(lbl, { bg = C.btn_bg, radius = 18, pad = { 6, 8, 6, 8 }, border = 1, border_color = C.btn }),
    fn)
end

local function separator()
  return wibox.widget { forced_height = 1, bg = C.fg, widget = wibox.container.background }
end

-- =========================================
-- POPUP
-- =========================================
local pop -- current popup { popup, anim, timer }

function M.hide(instant)
  if not pop then return end
  local cur = pop
  if cur.timer then cur.timer:stop() end
  if instant then
    cur.popup.visible = false
    pop = nil
  else
    cur.closing = true
    cur.anim:set(cur.closed_x)
  end
end

local function build_popup_card(spec, close)
  -- HEADER
  local header
  if spec.kind == "screenshot" or spec.kind == "music" then
    local thumb = ui.image(spec.image or spec.cover, 32, 32, gears.shape.circle)
    local l = ui.label { text = spec.header, size = 16, bold = true }
    header = wibox.widget { thumb, l, spacing = 12, layout = wibox.layout.fixed.horizontal }
  else
    local ic = ui.label { text = I.notif, size = 26, color = C.blue, box = 38, halign = "center" }
    local l  = ui.label { text = spec.header, size = 16, bold = true }
    header = wibox.widget {
      ui.margin(ic, 0, 6, 0, 0), l,
      spacing = 12, layout = wibox.layout.fixed.horizontal,
    }
  end

  -- INFO
  local title_txt = spec.title
  local body_txt  = spec.body
  if spec.kind == "music" then
    title_txt = ui.limit(spec.title ~= "" and spec.title or "Unknown Title", 25)
    body_txt  = ui.limit(spec.body ~= "" and spec.body or "Unknown Artist", 30)
  end
  local info = wibox.widget {
    ui.label { text = title_txt, size = 18, bold = true, halign = "center", wrap = true },
    ui.label { text = body_txt,  size = 14, halign = "center", wrap = true },
    spacing = 6, layout = wibox.layout.fixed.vertical,
  }

  local has_actions = spec.kind == "screenshot" or spec.kind == "music"

  local top = wibox.widget {
    ui.margin(header, 0, 0, 8, 0),
    ui.margin(separator(), 0, 0, 12, 0),
    ui.margin(info, 0, 0, has_actions and 16 or 6, 0),
    layout = wibox.layout.fixed.vertical,
  }
  -- click on the text area = close
  top:buttons(gears.table.join(awful.button({}, 1, close)))

  local content
  if spec.kind == "screenshot" then
    content = wibox.widget {
      top,
      {
        pill_button("Copy",   function() if spec.on_copy then spec.on_copy() end end),
        pill_button("Delete", function() if spec.on_delete then spec.on_delete() end end),
        spacing = 15, layout = wibox.layout.flex.horizontal,
      },
      layout = wibox.layout.fixed.vertical,
    }
  elseif spec.kind == "music" then
    content = wibox.widget {
      top,
      {
        pill_button("Previous", function() if spec.on_prev then spec.on_prev() end end),
        pill_button("Next",     function() if spec.on_next then spec.on_next() end end),
        spacing = 15, layout = wibox.layout.flex.horizontal,
      },
      layout = wibox.layout.fixed.vertical,
    }
  else
    content = top
  end

  return ui.box(content, {
    bg = C.bg, radius = 20, pad = { 10, 18, 10, 18 },
    border = 1, border_color = C.border,
  }), has_actions
end

function M.show(spec)
  M.hide(true)

  local s  = primary()
  local g  = s.geometry
  local fx = g.x + g.width - CFG.popup_margin - CFG.popup_w
  local fy = g.y + CFG.popup_y

  local cur = {}
  local function close() M.hide(false) end

  local card, has_actions = build_popup_card(spec, close)

  cur.popup = awful.popup {
    widget  = { card, strategy = "exact", width = CFG.popup_w, widget = wibox.container.constraint },
    ontop   = true,
    visible = false,
    bg      = "#00000000",
    type    = "notification",
    screen  = s,
    x       = g.x + g.width,
    y       = fy,
  }
  cur.closed_x = g.x + g.width -- off-screen, to the right

  -- ANIMATION (rubato): x goes from off-screen to its place, no fade
  cur.anim = anim.new {
    duration = CFG.popup_dur,
    pos      = cur.closed_x,
    on_update = function(x)
      if not cur.popup then return end
      cur.popup.x = math.floor(x + 0.5)
      if cur.closing and x >= cur.closed_x - 0.5 then
        cur.popup.visible = false
        if pop == cur then pop = nil end
      end
    end,
  }

  cur.timer = gears.timer {
    timeout     = has_actions and CFG.popup_time_actions or CFG.popup_time,
    single_shot = true,
    callback    = function() if pop == cur then M.hide(false) end end,
  }

  -- While the mouse is over it, it doesn't close by itself
  card:connect_signal("mouse::enter", function() cur.timer:stop() end)
  card:connect_signal("mouse::leave", function()
    if pop == cur and not cur.closing then cur.timer:again() end
  end)

  pop = cur
  cur.popup.x = cur.closed_x
  cur.popup.visible = true
  cur.anim:set(fx)
  cur.timer:start()
end

-- =========================================
-- NAUGHTY BRIDGE -> Lua panel
-- (it used to live loose in rc.lua; now kept next to the popup render,
-- in a single module)
-- =========================================
local bridge_connected = false
function M.connect_naughty(notify_fn)
  if bridge_connected then return end
  bridge_connected = true

  local naughty = require("naughty")

  -- error notices (including Awesome startup errors)
  naughty.connect_signal("request::display_error", function(message, startup)
    naughty.notification {
      urgency = "critical",
      title = "An error happened" .. (startup and " during startup" or ""),
      message = message,
    }
  end)

  -- system notifications (dbus / notify-send) -> same pipeline as
  -- the external queue and the music watcher: saved in the panel and shown as a popup
  naughty.connect_signal("request::display", function(n)
    notify_fn {
      app   = tostring(n.app_name or "System"),
      title = tostring(n.title or "Notification"),
      body  = tostring(n.message or ""),
    }
    pcall(function() n:destroy() end)
  end)
end

return M
