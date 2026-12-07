-- koreader_painter.moon -- paint geometry primitives on a KOReader
-- Blitbuffer. This is the only drawing layer tied to KOReader: primitives are
-- produced by sliderule/geometry and thick segments are rasterized by
-- sliderule/raster.
--
--   paint(bb, primitives) -> bb
--   paint_primitive(bb, primitive)
--   to_color(gray) -> Blitbuffer color
--
-- Text is centered on its (x, y) anchor but never rotated: a primitive's
-- `angle` is accepted and ignored (accepted limitation of this port).

Blitbuffer = require "ffi/blitbuffer"
Font = require "ui/font"
RenderText = require "ui/rendertext"

import floor, max from math
import raster_segment, raster_disc, raster_annulus from require "sliderule.raster"

-- Symbolic e-ink gray in [0, 1] -> 8-bit gray. Values that already are a
-- Blitbuffer color pass through unchanged; nil means black.
to_color = (gray) ->
  unless type(gray) == "number"
    return gray or Blitbuffer.COLOR_BLACK
  gray = 0 if gray < 0
  gray = 1 if gray > 1
  Blitbuffer.Color8 floor(gray * 255)

paint_line = (bb, prim) ->
  color = to_color prim.color
  for rect in *raster_segment prim.x1, prim.y1, prim.x2, prim.y2, prim.w or 1
    bb\paintRect rect.x, rect.y, rect.w, rect.h, color

paint_circle = (bb, prim) ->
  color = to_color prim.color
  w = prim.w or 0
  if w <= 0
    -- Filled disc: Blitbuffer:paintCircle fills it only when the stroke is
    -- omitted, and it is slow, so paint the rasterized rows instead.
    for rect in *raster_disc prim.cx, prim.cy, prim.r
      bb\paintRect rect.x, rect.y, rect.w, rect.h, color
  elseif w > 2
    -- Thick stroke: the ring between r - w/2 and r + w/2, where paintCircle
    -- is the slowest.
    for rect in *raster_annulus prim.cx, prim.cy, prim.r + w / 2, prim.r - w / 2
      bb\paintRect rect.x, rect.y, rect.w, rect.h, color
  else
    -- Thin stroke: paintCircle stays exact (and cheap) there.
    bb\paintCircle prim.cx, prim.cy, prim.r, color, w

paint_text = (bb, prim) ->
  text = tostring prim.text
  return if #text == 0
  face = Font\getFace "cfont", max(8, floor(prim.size or 12))
  color = to_color prim.color
  size = RenderText\sizeUtf8Text 0, bb\getWidth!, face, text, true, false
  x = floor (prim.x or 0) - size.x / 2
  -- Vertical centering: glyph top is baseline - y_top, bottom is
  -- baseline + y_bottom, so the text center is baseline + (bottom - top) / 2.
  baseline = floor (prim.y or 0) - (size.y_bottom - size.y_top) / 2
  RenderText\renderUtf8Text bb, x, baseline, face, text, true, false, color

paint_primitive = (bb, prim) ->
  switch prim.kind
    when "line" then paint_line bb, prim
    when "circle" then paint_circle bb, prim
    when "text" then paint_text bb, prim

paint = (bb, primitives) ->
  for prim in *primitives
    paint_primitive bb, prim
  bb

return {
  :paint
  :paint_primitive
  :to_color
}
