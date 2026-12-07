local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local RenderText = require("ui/rendertext")
local floor, max
do
  local _obj_0 = math
  floor, max = _obj_0.floor, _obj_0.max
end
local raster_segment, raster_disc, raster_annulus
do
  local _obj_0 = require("sliderule.raster")
  raster_segment, raster_disc, raster_annulus = _obj_0.raster_segment, _obj_0.raster_disc, _obj_0.raster_annulus
end
local to_color
to_color = function(gray)
  if not (type(gray) == "number") then
    return gray or Blitbuffer.COLOR_BLACK
  end
  if gray < 0 then
    gray = 0
  end
  if gray > 1 then
    gray = 1
  end
  return Blitbuffer.Color8(floor(gray * 255))
end
local paint_line
paint_line = function(bb, prim)
  local color = to_color(prim.color)
  local _list_0 = raster_segment(prim.x1, prim.y1, prim.x2, prim.y2, prim.w or 1)
  for _index_0 = 1, #_list_0 do
    local rect = _list_0[_index_0]
    bb:paintRect(rect.x, rect.y, rect.w, rect.h, color)
  end
end
local paint_circle
paint_circle = function(bb, prim)
  local color = to_color(prim.color)
  local w = prim.w or 0
  if w <= 0 then
    local _list_0 = raster_disc(prim.cx, prim.cy, prim.r)
    for _index_0 = 1, #_list_0 do
      local rect = _list_0[_index_0]
      bb:paintRect(rect.x, rect.y, rect.w, rect.h, color)
    end
  elseif w > 2 then
    local _list_0 = raster_annulus(prim.cx, prim.cy, prim.r + w / 2, prim.r - w / 2)
    for _index_0 = 1, #_list_0 do
      local rect = _list_0[_index_0]
      bb:paintRect(rect.x, rect.y, rect.w, rect.h, color)
    end
  else
    return bb:paintCircle(prim.cx, prim.cy, prim.r, color, w)
  end
end
local paint_text
paint_text = function(bb, prim)
  local text = tostring(prim.text)
  if #text == 0 then
    return 
  end
  local face = Font:getFace("cfont", max(8, floor(prim.size or 12)))
  local color = to_color(prim.color)
  local size = RenderText:sizeUtf8Text(0, bb:getWidth(), face, text, true, false)
  local x = floor((prim.x or 0) - size.x / 2)
  local baseline = floor((prim.y or 0) - (size.y_bottom - size.y_top) / 2)
  return RenderText:renderUtf8Text(bb, x, baseline, face, text, true, false, color)
end
local paint_primitive
paint_primitive = function(bb, prim)
  local _exp_0 = prim.kind
  if "line" == _exp_0 then
    return paint_line(bb, prim)
  elseif "circle" == _exp_0 then
    return paint_circle(bb, prim)
  elseif "text" == _exp_0 then
    return paint_text(bb, prim)
  end
end
local paint
paint = function(bb, primitives)
  for _index_0 = 1, #primitives do
    local prim = primitives[_index_0]
    paint_primitive(bb, prim)
  end
  return bb
end
return {
  paint = paint,
  paint_primitive = paint_primitive,
  to_color = to_color
}
