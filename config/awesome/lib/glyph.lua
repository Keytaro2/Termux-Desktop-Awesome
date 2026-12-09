-- lib/glyph.lua
-- Small helpers shared by date1, menu1, menu2, powermenu and screnshoot.
--
--   G.char(0xF489)  -> the UTF-8 character of that codepoint (works in Lua 5.1/5.3/5.4/LuaJIT).
--                      Nerd Font icons use private codepoints that get lost when
--                      copy/pasting; written as a number they never break.
--   G.center_xy(s, w, h, dx, dy) -> x, y of a w*h window centered on screen s
--                      and shifted by (dx, dy).

local M = {}

function M.char(cp)
  if utf8 and utf8.char then return utf8.char(cp) end
  if cp < 0x80 then
    return string.char(cp)
  elseif cp < 0x800 then
    return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40)
  elseif cp < 0x10000 then
    return string.char(0xE0 + math.floor(cp / 0x1000),
                       0x80 + math.floor(cp / 0x40) % 0x40,
                       0x80 + cp % 0x40)
  end
  return string.char(0xF0 + math.floor(cp / 0x40000),
                     0x80 + math.floor(cp / 0x1000) % 0x40,
                     0x80 + math.floor(cp / 0x40) % 0x40,
                     0x80 + cp % 0x40)
end

function M.center_xy(s, w, h, dx, dy)
  local g = s.geometry
  return math.floor(g.x + (g.width - w) / 2 + (dx or 0)),
         math.floor(g.y + (g.height - h) / 2 + (dy or 0))
end

-- Window w*h stuck to the right of the bar with its bottom edge aligned with the bar's
-- (same as the dashboard in x and the calendar). Bar values: x 20, width 90,
-- height 97 %. gap = separation from the bar (10 = the dashboard's, x 120).
M.BAR = { x = 20, w = 90, pct = 0.97, gap = 10 }
function M.beside_bar(s, w, h)
  local g = s.geometry
  local bar_h = math.floor(g.height * M.BAR.pct)
  local bottom = g.y + math.floor((g.height - bar_h) / 2) + bar_h
  return g.x + M.BAR.x + M.BAR.w + M.BAR.gap, bottom - h
end

-- Keeps (x, y) inside screen s for a w*h window
function M.clamp_xy(s, x, y, w, h)
  local g = s.geometry
  x = math.max(g.x, math.min(x, g.x + g.width - w))
  y = math.max(g.y, math.min(y, g.y + g.height - h))
  return math.floor(x), math.floor(y)
end

return M
