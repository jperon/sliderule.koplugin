-- raster.moon -- pure rasterization of a thick segment into integer
-- rectangles. No KOReader dependency.
--
-- A segment of thickness w is the union of w x w squares placed on every
-- Bresenham pixel of the line, both endpoints included. Consecutive pixels
-- sharing the same row (or the same column for steep lines) are merged into
-- one run, so a horizontal or vertical segment becomes a single rectangle
-- and a diagonal one rectangle per step. Any engine that can only paint
-- axis-aligned rectangles can thus draw every tick of the slide rule.
--
--   raster_segment(x1, y1, x2, y2, w) -> { {x, y, w, h}, ... }
--
-- Coordinates are rounded to the nearest integer and rectangles are all
-- non-empty (w, h >= 1). w is rounded too and clamped to at least 1.
--
-- Circles are rasterized the same way, one height-1 rectangle per row of
-- pixels whose centre lies inside the circle (no table per pixel):
--
--   raster_disc(cx, cy, r)               -> { {x, y, w, h=1}, ... }
--   raster_annulus(cx, cy, r_out, r_in)  -> { {x, y, w, h=1}, ... }
--
-- The annulus is the disc minus the open hole: a row crossing the hole gives
-- two rectangles (one on each side), a single one otherwise.

import abs, ceil, floor, max, min, sqrt from math

round = (v) -> floor v + 0.5

-- Bresenham points, both endpoints included, as integer {x, y} pairs.
line_points = (x1, y1, x2, y2) ->
  x1, y1, x2, y2 = round(x1), round(y1), round(x2), round(y2)
  points = {}
  dx = abs x2 - x1
  dy = abs y2 - y1
  sx = if x1 < x2 then 1 else -1
  sy = if y1 < y2 then 1 else -1
  err = dx - dy
  x, y = x1, y1
  while true
    table.insert points, { x: x, y: y }
    break if x == x2 and y == y2
    e2 = 2 * err
    if e2 > -dy
      err -= dy
      x += sx
    if e2 < dx
      err += dx
      y += sy
  points

raster_segment = (x1, y1, x2, y2, thickness = 1) ->
  w = max 1, floor((thickness or 1) + 0.5)
  offset = floor (w - 1) / 2
  points = line_points x1, y1, x2, y2
  -- Group runs along the dominant axis: rows for a mostly horizontal line,
  -- columns for a mostly vertical one.
  horizontal = abs(round(x2) - round(x1)) >= abs(round(y2) - round(y1))
  rects = {}
  run_key = nil
  run_first = nil
  run_last = nil
  flush = ->
    return if run_key == nil
    lo = min run_first, run_last
    len = abs(run_last - run_first) + 1
    if horizontal
      table.insert rects, { x: lo - offset, y: run_key - offset, w: len + w - 1, h: w }
    else
      table.insert rects, { x: run_key - offset, y: lo - offset, w: w, h: len + w - 1 }
  for p in *points
    key = if horizontal then p.y else p.x
    pos = if horizontal then p.x else p.y
    if run_key ~= nil and key == run_key
      run_last = pos
    else
      flush!
      run_key = key
      run_first = pos
      run_last = pos
  flush!
  rects

-- One horizontal run per row for a disc: every pixel of the row whose centre
-- is at distance <= r from the centre. Rows are scanned, never pixels, so the
-- cost is linear in the diameter.
raster_disc = (cx, cy, r) ->
  rects = {}
  return rects unless r > 0
  cx, cy = round(cx), round(cy)
  r2 = r * r
  n = floor r
  for dy = -n, n
    hw = floor sqrt(r2 - dy * dy)
    rects[#rects + 1] = { x: cx - hw, y: cy + dy, w: 2 * hw + 1, h: 1 }
  rects

-- Same rows, minus the open hole of radius r_inner: where the row crosses the
-- hole it is split into a left and a right run.
raster_annulus = (cx, cy, r_outer, r_inner) ->
  rects = {}
  return rects unless r_outer > 0
  r_inner = 0 if r_inner < 0
  cx, cy = round(cx), round(cy)
  outer2 = r_outer * r_outer
  inner2 = r_inner * r_inner
  n = floor r_outer
  for dy = -n, n
    d2 = dy * dy
    hw = floor sqrt(outer2 - d2)
    if d2 < inner2
      -- First pixel centre outside the hole on this row.
      k = ceil sqrt(inner2 - d2)
      if k <= hw
        len = hw - k + 1
        rects[#rects + 1] = { x: cx - hw, y: cy + dy, w: len, h: 1 }
        rects[#rects + 1] = { x: cx + k, y: cy + dy, w: len, h: 1 }
    else
      rects[#rects + 1] = { x: cx - hw, y: cy + dy, w: 2 * hw + 1, h: 1 }
  rects

return {
  :raster_segment
  :raster_disc
  :raster_annulus
}
