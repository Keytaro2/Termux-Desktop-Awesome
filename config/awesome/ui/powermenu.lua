-- powermenu/init.lua
-- Full-screen power menu.
--
-- Layout: 100% x 100% window · circular avatar (assets/pfp.png) · "Hey" + "Keytaro!" ·
--         "What do you want to do?" · 4 buttons: poweroff · reboot · logout · close
-- Style:  window background rgba(0,0,0,.6) · JetBrainsMono Nerd Font everywhere
--         buttons -> background rgba(26,27,38,.75), hover rgba(36,40,59,.95)
--                    power #f7768e · reboot #e0af68 · logout #bb9af7 · close #7aa2f7
--
-- SIZES: those of the powermenu in AlphaTechnolog/dotfiles (ui/powermenu/init.lua), written in
--       Pango points with dpi():  avatar 128x128 · greeting 20 pt · subtitle
--       10 pt · 32 pt glyphs inside a circle with margin 2/18 (top-bottom / sides) ·
--       gap between buttons 18 · between blocks 7 (greeting-subtitle 2) · buttons +10 on top ·
--       general margin 12. Colors, texts, glyphs and background are yours.
--
-- The first 3 buttons call  scripts/poweroff.sh {poweroff|reboot|logout}
-- (located in ~/.config/awesome/scripts).
-- If that script doesn't exist, "logout" still closes Awesome.
--
-- Close: the X button, or the Escape key.
-- Usage:  require("ui.powermenu").toggle()

local awful = require("awful")
local gears = require("gears")
local wibox = require("wibox")
local xresources = require("beautiful.xresources")
local cairo = require("lgi").cairo
local ui    = require("lib.ui")
local G     = require("lib.glyph")

local M = {}

local dpi = xresources.apply_dpi

-- Pango points (like  font .. ' 20') -> px expected by ui.label
local function pt(n)
  local d = xresources.get_dpi()
  if not d or d <= 0 then d = 96 end
  return n * d / 72
end

local CFG = {
  name     = "Keytaro!",
  overlay  = "#00000066",    -- background if the screen can NOT be captured (picom blurs it)
  -- Own blurred background (doesn't depend on picom): the screen is captured before opening the menu,
  -- shrunk and stretched back (that blurs it) and darkened with dim.
  snapshot = true,
  blur_div = 14,             -- higher = blurrier (the capture is shrunk by 1/blur_div)
  dim      = 0.30,           -- darkening on top of the blur (0 = none, 1 = black)
  family   = ui.mono,
  avatar   = 160,            -- dotfiles use 128; bigger on request (circle of the image)
  greet_pt = 20,             -- dotfiles: font_name .. ' 20'
  hey      = "#c0caf5",
  name_c   = "#7aa2f7",
  sub_pt   = 10,             -- dotfiles: theme.font_size = 10
  btn_pt   = 32,             -- dotfiles: nerd_font .. ' 32'
  btn_ratio = 1.5,          -- diameter of the circle = glyph * 1.5 (same for the 4 buttons)
  btn_m_y  = 2,              -- margin above/below the glyph (dpi)
  btn_m_x  = 18,             -- margin on the sides of the glyph (dpi)
  btn_bg   = "#1a1b26bf",    -- rgba(26, 27, 38, 0.75)
  btn_bg_h = "#24283bf2",    -- rgba(36, 40, 59, 0.95)
  gap      = 18,             -- spacing between buttons (dpi)
  block    = 7,              -- spacing between avatar / texts / buttons (dpi)
  text_gap = 2,              -- spacing between greeting and subtitle (dpi)
  btn_top  = 10,             -- extra margin above the buttons (dpi)
  pad      = 12,             -- general margin (dpi)
  overlap  = 40 / 37,        -- -40px at 37px font size, in "em": scales with the greeting
}

local SC     = ui.dir .. "scripts/"
local ASSETS = ui.dir .. "assets/"

local win, grabber

local function file_exists(p)
  local f = io.open(p, "r")
  if f then f:close() return true end
  return false
end

local function power(action)
  return function()
    M.hide()
    local script = SC .. "poweroff.sh"
    if file_exists(script) then
      awful.spawn.with_shell("bash " .. script .. " " .. action)
    elseif action == "logout" then
      awesome.quit()
    else
      require("ui.notifications").notify {
        app = "Power", title = "poweroff.sh not found",
        body = "Copy poweroff.sh to ~/.config/awesome/scripts/",
      }
    end
  end
end

-- Round button with a glyph (btn-power / btn-reboot / btn-logout / btn-close).
-- All 4 buttons are EXACTLY the same size (fixed circle). The glyph goes in a textbox of the same
-- size as the circle, centered: before, the textbox was only as big as the text and the Nerd Font
-- icons, which overflow their box a bit, were cut off.
local function btn(cp, color, fn)
  local size = math.floor(pt(CFG.btn_pt) * CFG.btn_ratio + 0.5)
  local glyph = wibox.widget {
    markup        = string.format('<span foreground="%s">%s</span>', color, G.char(cp)),
    font          = string.format("%s %d", CFG.family, CFG.btn_pt),
    align         = "center",
    valign        = "center",
    forced_width  = size,
    forced_height = size,
    widget        = wibox.widget.textbox,
  }
  local box = wibox.widget {
    glyph,
    bg            = CFG.btn_bg,
    shape         = gears.shape.circle,
    forced_width  = size,
    forced_height = size,
    widget        = wibox.container.background,
  }
  box:connect_signal("mouse::enter", function() box.bg = CFG.btn_bg_h end)
  box:connect_signal("mouse::leave", function() box.bg = CFG.btn_bg end)
  return ui.clickable(box, fn, true)
end

local function build()
  -- circular avatar
  local avatar = ui.image(ASSETS .. "pfp.png", CFG.avatar, CFG.avatar, gears.shape.circle)

  -- Greeting: a single textbox  "Hey <name in blue>"
  local greet = wibox.widget {
    markup = string.format('<b><span foreground="%s">Hey </span><span foreground="%s">%s</span></b>',
                           CFG.hey, CFG.name_c, gears.string.xml_escape(CFG.name)),
    font   = string.format("%s %d", CFG.family, CFG.greet_pt),
    align  = "center",
    widget = wibox.widget.textbox,
  }

  local sub = ui.label { text = "What do you want to do?", size = pt(CFG.sub_pt), color = CFG.hey,
                         family = CFG.family, halign = "center" }

  local buttons = wibox.widget {
    btn(0x23FB,  "#f7768e", power("poweroff")),
    btn(0xF01E,  "#e0af68", power("reboot")),
    btn(0xF0343, "#bb9af7", power("logout")),
    btn(0xF00D,  "#7aa2f7", function() M.hide() end),
    spacing = dpi(CFG.gap),
    layout  = wibox.layout.fixed.horizontal,
  }

  -- column: avatar / (greeting + subtitle, spacing 2) / buttons (+10 on top)
  local column = wibox.widget {
    {
      {
        { avatar, halign = "center", widget = wibox.container.place },
        {
          { greet, halign = "center", widget = wibox.container.place },
          { sub,   halign = "center", widget = wibox.container.place },
          spacing = dpi(CFG.text_gap),
          layout  = wibox.layout.fixed.vertical,
        },
        { { buttons, halign = "center", widget = wibox.container.place },
          top = dpi(CFG.btn_top), widget = wibox.container.margin },
        spacing = dpi(CFG.block),
        layout  = wibox.layout.fixed.vertical,
      },
      margins = dpi(CFG.pad),
      widget  = wibox.container.margin,
    },
    halign = "center", widget = wibox.container.place,
  }

  win = wibox {
    type    = "splash",    -- picom blurs ONLY "splash" windows (assets/picom/picom.conf)
    ontop   = true,
    visible = false,
    bg      = CFG.overlay,
    widget  = { column, halign = "center", valign = "center", widget = wibox.container.place },
  }

  local kok, kg = pcall(function()
    return awful.keygrabber {
      autostart = false,
      keypressed_callback = function(_, _, key)
        if key == "Escape" then M.hide() end
      end,
    }
  end)
  grabber = kok and kg or nil
end

-- Captures the screen and returns a shrunk version (blurry once stretched). nil on failure.
local function blurred_snapshot(g)
  local ok, out = pcall(function()
    local src = gears.surface(root.content())
    local function step(img, ox, oy, k, w, h)
      local nw, nh = math.max(1, math.floor(w / k)), math.max(1, math.floor(h / k))
      local o  = cairo.ImageSurface(cairo.Format.ARGB32, nw, nh)
      local cr = cairo.Context(o)
      cr:scale(nw / w, nh / h)
      cr:set_source_surface(img, -ox, -oy)
      cr:paint()
      return o
    end
    local a = step(src, g.x, g.y, 4, g.width, g.height)           -- 1/4 of the screen
    local aw, ah = gears.surface.get_size(a)
    return step(a, 0, 0, CFG.blur_div / 4, aw, ah)                 -- and then down to 1/blur_div
  end)
  if ok then return out end
  return nil
end

function M.show()
  local s = awful.screen.focused()
  if not win then build() end
  local g = s.geometry
  win:geometry { x = g.x, y = g.y, width = g.width, height = g.height }
  -- the capture happens BEFORE showing the menu, so the menu itself doesn't appear in the background
  local snap = CFG.snapshot and blurred_snapshot(g) or nil
  if snap then
    local sw, sh = gears.surface.get_size(snap)
    win.bgimage = function(_, cr, w, h)
      cr:save()
      cr:scale(w / sw, h / sh)
      cr:set_source_surface(snap, 0, 0)
      cr:paint()
      cr:restore()
      cr:set_source_rgba(0, 0, 0, CFG.dim)
      cr:paint()
    end
  else
    win.bgimage = nil
  end
  win.visible = true
  if grabber then grabber:start() end
end

function M.hide()
  if grabber then grabber:stop() end
  if win then win.visible = false end
end

function M.toggle()
  if win and win.visible then M.hide() else M.show() end
end

return M
