-- date1/init.lua
-- Calendar, hand-built so it looks like a GTK calendar:
--
-- · own header "Month Year" (#7aa2f7, bold, spacing 10), no native header
-- · week names of 3 letters (Sun Mon Tue ...) in #2dd4bf bold
-- · days of the previous / next month fill the gaps when 6 rows are shown
-- · today = oval #2dd4bf with text #090E20 (border-radius 50px)
--
-- SIZE / POSITION: window of ~270 px wide, stuck to the right of the bar
--   (7 px gap) and with its bottom edge aligned with the bar's bottom edge.
--   Week starts on MONDAY, 2-letter day names (Mo Tu We Th Fr Sa Su), no days from other months;
--   only the rows the month needs are drawn (5 or 6) and the window fits them.
-- Style: background #090E20 · text #c0caf5
--
-- Usage:  require("ui.date1").toggle()      (the bar already calls it with ui.call)

local awful  = require("awful")
local gears  = require("gears")
local wibox  = require("wibox")
local ui     = require("lib.ui")
local G      = require("lib.glyph")

local M = {}

local CFG = {
  -- position: to the right of the bar, bottom edge level with the bar's
  bar_right = 110,         -- x of the bar (20) + width (90): right edge of the bar
  gap_x     = 10,          -- gap to the bar (10 = same as the dashboard, x 120)
  bar_pct   = 0.97,        -- bar height (97 %) to align the bottom edge
  -- size
  cell_w = 35,             -- width of each day  (7 x 35 = 245)
  cell_h = 35,             -- height of each day row
  wd_h   = 24,             -- height of the day-name row (Mo Tu We ...)
  head_h = 24,             -- height of "Month Year"
  pad_x  = 12,             -- side margin (window = 7*cell_w + 2*pad_x = 269)
  pad_top = 20,            -- top margin
  pad_bottom = 25,         -- bottom margin
  head_gap = 11,           -- between "Month Year" and the day names
  wd_gap   = 5,            -- between the names and the first row
  -- style
  bg = "#090E20",          -- calendar box background
  radius = 10,             -- rounded corners
  accent = "#2dd4bf",      -- day names and "today"
  fg = "#c0caf5",          -- numbers
  head = "#7aa2f7",        -- "Month Year"
  px = 13,                 -- font size
  family = ui.mono,
  start_sunday = false,    -- false = the week starts on Monday
  wd_chars = 2,            -- letters of each day name (Mo, Tu, We...)
}

CFG.w = 7 * CFG.cell_w + 2 * CFG.pad_x   -- 269

local TRANSPARENT = "#00000000"

local win, tick, set_month, set_year
local row_w = {}           -- row_w[1..6] = day rows (the unused ones are hidden)
local cells = {}           -- cells[1..42] = { bg = container, tb = textbox }

-- first n letters (UTF-8) without the trailing dot: "Mon." -> "Mo"
local function first_chars(str, n)
  str = str:gsub("%.$", "")
  local out, count = {}, 0
  for ch in str:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    count = count + 1
    if count > n then break end
    out[#out + 1] = ch
  end
  return table.concat(out)
end

-- SHORT day names (always English, regardless of the system language)
local DAY_NAMES = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local MONTH_NAMES = { "January", "February", "March", "April", "May", "June", "July",
                      "August", "September", "October", "November", "December" }

local function weekday_names()
  local names = {}
  local first = CFG.start_sunday and 0 or 1
  for i = 0, 6 do
    names[#names + 1] = first_chars(DAY_NAMES[(first + i) % 7 + 1], CFG.wd_chars)
  end
  return names
end

local function win_height(rows)
  return CFG.pad_top + CFG.head_h + CFG.head_gap + CFG.wd_h + CFG.wd_gap
       + rows * CFG.cell_h + CFG.pad_bottom
end

-- window stuck to the bar, with its bottom edge aligned with the bar's
local function place_win(s, rows)
  local g = s.geometry
  local h = win_height(rows)
  local bar_h = math.floor(g.height * CFG.bar_pct)
  local bar_bottom = g.y + math.floor((g.height - bar_h) / 2) + bar_h
  win.width, win.height = CFG.w, h
  win.x = g.x + CFG.bar_right + CFG.gap_x
  win.y = bar_bottom - h
end

local function refresh()
  local now = os.date("*t")
  set_month(MONTH_NAMES[now.month])
  set_year(os.date("%Y"))

  -- weekday of the 1st of the month (1 = Sunday) -> how many gaps go before it
  local first = os.date("*t", os.time { year = now.year, month = now.month, day = 1, hour = 12 })
  local offset = CFG.start_sunday and (first.wday - 1) or ((first.wday + 5) % 7)
  -- day 0 of next month = last day of this month
  local dim  = os.date("*t", os.time { year = now.year, month = now.month + 1, day = 0, hour = 12 }).day
  local rows = math.ceil((offset + dim) / 7)

  for i = 0, 41 do
    local c = cells[i + 1]
    local day = i - offset + 1
    if day >= 1 and day <= dim then
      local is_today = (day == now.day)
      c.tb.text = tostring(day)
      c.bg.bg   = is_today and CFG.accent or TRANSPARENT   -- selected day
      c.bg.fg   = is_today and CFG.bg or CFG.fg
    else
      c.tb.text = ""          -- gaps of other months: empty
      c.bg.bg   = TRANSPARENT
    end
  end
  for r = 1, 6 do row_w[r].visible = (r <= rows) end

  if win then place_win(awful.screen.focused(), rows) end
end

local function build()
  local month_l, set_m = ui.label { text = "", size = CFG.px, bold = true,
                                    color = CFG.head, family = CFG.family, halign = "center" }
  local year_l,  set_y = ui.label { text = "", size = CFG.px, bold = true,
                                    color = CFG.head, family = CFG.family, halign = "center" }
  set_month, set_year = set_m, set_y

  local header = wibox.widget {
    month_l, year_l,
    spacing = 10,                       -- spacing 10
    layout  = wibox.layout.fixed.horizontal,
  }

  -- day-name row (bold, accent color)
  local wd_row = wibox.widget { layout = wibox.layout.fixed.horizontal }
  for _, name in ipairs(weekday_names()) do
    wd_row:add(wibox.widget {
      {
        text   = name,
        font   = ui.font(CFG.px, true, CFG.family),
        halign = "center", valign = "center", ellipsize = "none",
        widget = wibox.widget.textbox,
      },
      fg            = CFG.accent,
      forced_width  = CFG.cell_w,
      forced_height = CFG.wd_h,
      widget        = wibox.container.background,
    })
  end

  local rows = wibox.widget { layout = wibox.layout.fixed.vertical }
  rows:add(wd_row)
  rows:add(wibox.widget { forced_height = CFG.wd_gap, widget = wibox.container.background })

  -- 6 rows x 7 days
  for r = 0, 5 do
    local row = wibox.widget { layout = wibox.layout.fixed.horizontal }
    for c = 0, 6 do
      local tb = wibox.widget {
        text   = "",
        font   = ui.font(CFG.px, false, CFG.family),
        halign = "center", valign = "center", ellipsize = "none",
        widget = wibox.widget.textbox,
      }
      local bg = wibox.widget {
        tb,
        bg            = TRANSPARENT,
        fg            = CFG.fg,
        shape         = gears.shape.rounded_bar,     -- border-radius: 50px
        forced_width  = CFG.cell_w,
        forced_height = CFG.cell_h,
        widget        = wibox.container.background,
      }
      cells[r * 7 + c + 1] = { bg = bg, tb = tb }
      row:add(bg)
    end
    row_w[r + 1] = row
    rows:add(row)
  end

  local content = wibox.widget {
    { header, forced_height = CFG.head_h, halign = "center", valign = "center",
      widget = wibox.container.place },
    { { rows, halign = "center", valign = "top", widget = wibox.container.place },
      top = CFG.head_gap, widget = wibox.container.margin },
    layout = wibox.layout.fixed.vertical,
  }

  win = wibox {
    type    = "dock",
    ontop   = true,
    visible = false,
    width   = CFG.w,
    height  = win_height(6),
    bg      = "#00000000",
    widget  = ui.box(content, { bg = CFG.bg, radius = CFG.radius,
                                pad = { CFG.pad_top, CFG.pad_x, CFG.pad_bottom, CFG.pad_x } }),
  }

  -- only runs while the calendar is open
  tick = gears.timer { timeout = 10, call_now = false, autostart = false, callback = refresh }
end

function M.show()
  if not win then build() end
  refresh()               -- also places and sizes the window
  win.visible = true
  tick:start()
end

function M.hide()
  if not win then return end
  win.visible = false
  tick:stop()
end

function M.toggle()
  if win and win.visible then M.hide() else M.show() end
end

return M
