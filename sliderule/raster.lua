local abs, ceil, floor, max, min, sqrt
do
  local _obj_0 = math
  abs, ceil, floor, max, min, sqrt = _obj_0.abs, _obj_0.ceil, _obj_0.floor, _obj_0.max, _obj_0.min, _obj_0.sqrt
end
local round
round = function(v)
  return floor(v + 0.5)
end
local line_points
line_points = function(x1, y1, x2, y2)
  x1, y1, x2, y2 = round(x1), round(y1), round(x2), round(y2)
  local points = { }
  local dx = abs(x2 - x1)
  local dy = abs(y2 - y1)
  local sx
  if x1 < x2 then
    sx = 1
  else
    sx = -1
  end
  local sy
  if y1 < y2 then
    sy = 1
  else
    sy = -1
  end
  local err = dx - dy
  local x, y = x1, y1
  while true do
    table.insert(points, {
      x = x,
      y = y
    })
    if x == x2 and y == y2 then
      break
    end
    local e2 = 2 * err
    if e2 > -dy then
      err = err - dy
      x = x + sx
    end
    if e2 < dx then
      err = err + dx
      y = y + sy
    end
  end
  return points
end
local raster_segment
raster_segment = function(x1, y1, x2, y2, thickness)
  if thickness == nil then
    thickness = 1
  end
  local w = max(1, floor((thickness or 1) + 0.5))
  local offset = floor((w - 1) / 2)
  local points = line_points(x1, y1, x2, y2)
  local horizontal = abs(round(x2) - round(x1)) >= abs(round(y2) - round(y1))
  local rects = { }
  local run_key = nil
  local run_first = nil
  local run_last = nil
  local flush
  flush = function()
    if run_key == nil then
      return 
    end
    local lo = min(run_first, run_last)
    local len = abs(run_last - run_first) + 1
    if horizontal then
      return table.insert(rects, {
        x = lo - offset,
        y = run_key - offset,
        w = len + w - 1,
        h = w
      })
    else
      return table.insert(rects, {
        x = run_key - offset,
        y = lo - offset,
        w = w,
        h = len + w - 1
      })
    end
  end
  for _index_0 = 1, #points do
    local p = points[_index_0]
    local key
    if horizontal then
      key = p.y
    else
      key = p.x
    end
    local pos
    if horizontal then
      pos = p.x
    else
      pos = p.y
    end
    if run_key ~= nil and key == run_key then
      run_last = pos
    else
      flush()
      run_key = key
      run_first = pos
      run_last = pos
    end
  end
  flush()
  return rects
end
local raster_disc
raster_disc = function(cx, cy, r)
  local rects = { }
  if not (r > 0) then
    return rects
  end
  cx, cy = round(cx), round(cy)
  local r2 = r * r
  local n = floor(r)
  for dy = -n, n do
    local hw = floor(sqrt(r2 - dy * dy))
    rects[#rects + 1] = {
      x = cx - hw,
      y = cy + dy,
      w = 2 * hw + 1,
      h = 1
    }
  end
  return rects
end
local raster_annulus
raster_annulus = function(cx, cy, r_outer, r_inner)
  local rects = { }
  if not (r_outer > 0) then
    return rects
  end
  if r_inner < 0 then
    r_inner = 0
  end
  cx, cy = round(cx), round(cy)
  local outer2 = r_outer * r_outer
  local inner2 = r_inner * r_inner
  local n = floor(r_outer)
  for dy = -n, n do
    local d2 = dy * dy
    local hw = floor(sqrt(outer2 - d2))
    if d2 < inner2 then
      local k = ceil(sqrt(inner2 - d2))
      if k <= hw then
        local len = hw - k + 1
        rects[#rects + 1] = {
          x = cx - hw,
          y = cy + dy,
          w = len,
          h = 1
        }
        rects[#rects + 1] = {
          x = cx + k,
          y = cy + dy,
          w = len,
          h = 1
        }
      end
    else
      rects[#rects + 1] = {
        x = cx - hw,
        y = cy + dy,
        w = 2 * hw + 1,
        h = 1
      }
    end
  end
  return rects
end
return {
  raster_segment = raster_segment,
  raster_disc = raster_disc,
  raster_annulus = raster_annulus
}
