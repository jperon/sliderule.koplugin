-- geometry.moon -- layout, drawing primitives and drag handling for the
-- circular slide rule (plus a flat mode ported from the reference
-- FlatRuler). Engine-independent: primitives are plain tables and colors
-- are symbolic e-ink grays, with no transparency.
--
-- Primitive shapes:
--   { kind: "line",   x1, y1, x2, y2, w, color }
--   { kind: "text",   x, y, text, size, angle, color }
--   { kind: "circle", cx, cy, r, w, color }
-- Conventions: `w` is the stroke width, `w = 0` means a filled disc; text is
-- centered on (x, y), rotated by `angle` degrees (0 = horizontal); `angle`
-- and ring rotations are degrees, 0 = 12 o'clock for positions.

import abs, atan2, ceil, cos, floor, max, min, pi, sin, sqrt from math
import format_tick_label from require "sliderule.scales"

-- Graduation strokes are drawn this much thicker than their nominal line
-- width; the nominal width still keys the color level and the label offset.
TICK_WIDTH_SCALE = 1.6

-- Symbolic grayscale levels for e-ink (0 = black, 1 = white). A renderer is
-- free to map them to its own palette; nothing here assumes color.
colors = {
  paper: 1
  disc: 0.97
  shade: 0.92
  rule: 0.7
  tick_minor: 0.55
  tick_medium: 0.35
  tick_major: 0
  label: 0.25
  scale_label: 0.45
  cursor: 0
  accent: 0.15
}

normalize_angle = (angle) ->
  ((angle % 360) + 360) % 360

-- Number of UTF-8 characters in `text`: KOReader draws glyphs, and a
-- multi-byte character such as "π" is one glyph, not two.
utf8_length = (text) ->
  count = 0
  for _ in tostring(text)\gmatch "[^\128-\191]"
    count += 1
  count

-- Width estimate used when the caller has no font metrics (pure-logic
-- tests): 0.6 em per UTF-8 character, the historical approximation.
default_measure_text = (text, size) -> utf8_length(text) * size * 0.6

-- Indices that move with ring `index`: itself plus every ring sharing its
-- non-nil group (a ring without a group moves alone).
linked_indices = (rings, index) ->
  indices = { index }
  group = rings[index] and rings[index].group
  if group
    for i, ring in ipairs rings
      table.insert indices, i if i ~= index and ring.group == group
  indices

radians = (deg) -> deg * pi / 180

default_is_visible = (scale) ->
  scale and scale.visible ~= false

new_layout = (opts = {}) ->
  opts = opts or {}
  layout = {
    width: opts.width or 0
    height: opts.height or 0
    mode: opts.mode or "circular"
    rings: opts.rings or {}
    cursor_angle: opts.cursor_angle or 0
    global_rotation: opts.global_rotation or 0
    min_tick_angle: opts.min_tick_angle or 3
    off_center: opts.off_center or false
    precise: opts.precise or false
    is_visible: opts.is_visible or default_is_visible
    -- (text, size) -> width in px. The KOReader shell passes real font
    -- metrics; pure-logic callers fall back to the per-character estimate.
    measure_text: opts.measure_text or default_measure_text
    dragging: nil
    cx: 0
    cy: 0
    outer_radius: 0
    ring_width: 0
    last_ring_extra: 0
    band_width: 0
    band_height: 0
    band_height_cap: opts.band_height_cap or 110
    start_y: 0
    margin_px: 0
    bottom_inset: opts.bottom_inset or 0
    effective_min_tick_angle: opts.min_tick_angle or 3
  }

  layout.resize_circular = =>
    w = layout.width
    h = max 0, layout.height - layout.bottom_inset
    if layout.off_center
      if w >= h
        layout.cx = w / 2
        layout.cy = h * 3 / 4
        layout.outer_radius = max 0, min(h * 0.75, w / 2 - 8)
      else
        layout.cx = w / 4
        layout.cy = h / 2
        layout.outer_radius = max 0, min(w * 0.75, h / 2 - 8)
    else
      layout.cx = w / 2
      layout.cy = h / 2
      layout.outer_radius = max 0, min(w, h) / 2 - 8
    n = #layout.rings
    -- Reference layout: ringWidth = outerRadius / (nCircles * 1.5 + 1). The
    -- remainder is the central hub, kept free for the global-rotation drag.
    layout.ring_width = if n > 0 then layout.outer_radius / (n * 1.5 + 1) else 0
    -- The innermost ring's inner edge borders the empty hub (not another
    -- ring), so unlike every other ring it can grow into that space if it
    -- needs the extra room -- e.g. it carries two scales -- without
    -- disturbing any other ring's layout. Only borrow from the hub when
    -- necessary, and never past a small minimum so a pivot area always
    -- remains (reference resize()).
    last_ring = layout.rings[1]
    last_has_both = last_ring and (layout.is_visible last_ring.outer) and (layout.is_visible last_ring.inner)
    hole_r = layout.outer_radius - n * layout.ring_width
    min_hole_r = layout.ring_width * 0.6
    if last_has_both
      layout.last_ring_extra = max 0, min(layout.ring_width * 0.6, hole_r - min_hole_r)
    else
      layout.last_ring_extra = 0
    layout.effective_min_tick_angle = layout.min_tick_angle

  layout.resize_flat = =>
    w = layout.width
    h = max 0, layout.height - layout.bottom_inset
    margin_fraction = 0.045
    layout.band_width = if w > 0 then w / (1 + 2 * margin_fraction) else 0
    layout.margin_px = margin_fraction * layout.band_width
    if layout.band_width > 0
      -- On a narrow screen a decade can be too tight for its minor ticks:
      -- raise the angle threshold so subdivisions thin out (reference
      -- FLAT_MIN_TICK_PX = 3).
      layout.effective_min_tick_angle = max layout.min_tick_angle, 3 * 360 / layout.band_width
    else
      layout.effective_min_tick_angle = layout.min_tick_angle
    n = #layout.rings
    -- Reference FlatRuler: cap the band height (the KOReader layer passes a
    -- DPI-scaled cap) and center the stack vertically instead of stretching
    -- it over the whole screen.
    layout.band_height = if n > 0 then min(h / (n * 1.5 + 1), layout.band_height_cap) else 0
    layout.start_y = (h - n * layout.band_height) / 2

  layout.resize = (width, height) =>
    layout.width = width if width
    layout.height = height if height
    if layout.mode == "flat"
      layout\resize_flat!
    else
      layout\resize_circular!
    layout

  -- Rings are inside-out: index 1 is the innermost. Radii shrink from the
  -- outside in, so ring index i sits at the (n - i)-th band from the rim.
  layout.ring_radii = (index) =>
    n = #layout.rings
    return nil unless index >= 1 and index <= n
    outer_r = layout.outer_radius - (n - index) * layout.ring_width
    extra = if index == 1 then layout.last_ring_extra else 0
    inner_r = outer_r - layout.ring_width - extra
    { outer: outer_r, inner: inner_r }

  layout.band_y_range = (index) =>
    -- Flat bands stack like the rings seen from the center outward: ring 1
    -- (innermost) is the bottom band, ring n (outermost) the top one.
    top = layout.start_y + (#layout.rings - index) * layout.band_height
    { top: top, bottom: top + layout.band_height }

  layout.angle_of = (x, y) =>
    normalize_angle atan2(y - layout.cy, x - layout.cx) * 180 / pi + 90

  layout.radius_of = (x, y) =>
    dx = x - layout.cx
    dy = y - layout.cy
    sqrt(dx * dx + dy * dy)

  layout.hit_test = (x, y) =>
    if layout.mode == "flat"
      for i = 1, #layout.rings
        { top: top, bottom: bottom } = layout\band_y_range i
        return i if y >= top and y <= bottom
    else
      radius = layout\radius_of x, y
      for i = 1, #layout.rings
        { outer: outer_r, inner: inner_r } = layout\ring_radii i
        return i if radius >= inner_r and radius <= outer_r

  -- Drag state machine, equivalent of _onDown/_onMove/_onUp without DOM
  -- events. down/move return an event table ({type: "ring"|"global"|"cursor",
  -- ...}) or nil; up clears the drag.
  layout.down = (x, y) =>
    return nil if layout.dragging
    if layout.mode == "flat"
      layout\down_flat x, y
    else
      layout\down_circular x, y

  layout.down_circular = (x, y) =>
    angle = layout\angle_of x, y
    radius = layout\radius_of x, y
    for i = 1, #layout.rings
      ring = layout.rings[i]
      { outer: outer_r, inner: inner_r } = layout\ring_radii i
      if radius >= inner_r and radius <= outer_r and ring.rotatable
        start_rotation = ring.rotation or 0
        start_rotations = {}
        for j in *linked_indices layout.rings, i
          start_rotations[j] = layout.rings[j].rotation or 0
        layout.dragging = {
          type: "ring"
          index: i
          start_angle: angle
          start_rotation: start_rotation
          start_rotations: start_rotations
        }
        return { type: "ring", index: i, rotation: start_rotation }
    if #layout.rings > 0 and radius < layout\ring_radii(1).inner
      start_rotation = layout.global_rotation
      layout.dragging = { type: "global", start_angle: angle, start_rotation: start_rotation }
      return { type: "global", rotation: start_rotation }
    layout.dragging = { type: "cursor", start_angle: angle, start_rotation: layout.cursor_angle }
    layout.cursor_angle = angle
    { type: "cursor", angle: angle }

  layout.down_flat = (x, y) =>
    for i = 1, #layout.rings
      { top: top, bottom: bottom } = layout\band_y_range i
      if y >= top and y <= bottom
        ring = layout.rings[i]
        if ring.rotatable
          start_rotation = ring.rotation or 0
          start_rotations = {}
          for j in *linked_indices layout.rings, i
            start_rotations[j] = layout.rings[j].rotation or 0
          layout.dragging = {
            type: "ring"
            index: i
            start_x: x
            start_rotation: start_rotation
            start_rotations: start_rotations
          }
          return { type: "ring", index: i, rotation: start_rotation }
        start_rotation = layout.global_rotation
        layout.dragging = { type: "global", start_x: x, start_rotation: start_rotation }
        return { type: "global", rotation: start_rotation }
    layout.dragging = { type: "cursor", start_x: x, start_rotation: layout.cursor_angle }
    if layout.band_width > 0
      layout.cursor_angle = normalize_angle((x - layout.margin_px) / layout.band_width * 360)
    { type: "cursor", angle: layout.cursor_angle }

  layout.move = (x, y) =>
    return nil unless layout.dragging
    if layout.mode == "flat"
      layout\move_flat x, y
    else
      layout\move_circular x, y

  layout.move_circular = (x, y) =>
    drag = layout.dragging
    angle = layout\angle_of x, y
    delta = angle - drag.start_angle
    while delta > 180
      delta -= 360
    while delta < -180
      delta += 360
    speed = if layout.precise then 0.1 else 1
    if drag.type == "ring"
      for index, start in pairs drag.start_rotations
        layout.rings[index].rotation = normalize_angle start + delta * speed
      ring = layout.rings[drag.index]
      { type: "ring", index: drag.index, rotation: ring.rotation }
    elseif drag.type == "global"
      layout.global_rotation = normalize_angle drag.start_rotation + delta * speed
      { type: "global", rotation: layout.global_rotation }
    else
      layout.cursor_angle = normalize_angle drag.start_rotation + delta * speed
      { type: "cursor", angle: layout.cursor_angle }

  layout.move_flat = (x, y) =>
    drag = layout.dragging
    speed = if layout.precise then 0.1 else 1
    deg_delta = if layout.band_width > 0 then (x - drag.start_x) / layout.band_width * 360 * speed else 0
    if drag.type == "cursor"
      layout.cursor_angle = normalize_angle drag.start_rotation + deg_delta
      { type: "cursor", angle: layout.cursor_angle }
    elseif drag.type == "ring"
      for index, start in pairs drag.start_rotations
        layout.rings[index].rotation = normalize_angle start + deg_delta
      ring = layout.rings[drag.index]
      { type: "ring", index: drag.index, rotation: ring.rotation }
    else
      layout.global_rotation = normalize_angle drag.start_rotation + deg_delta
      { type: "global", rotation: layout.global_rotation }

  layout.up = =>
    layout.dragging = nil

  -- --- Drawing primitives ---

  -- opts.light builds the preview used while dragging: the same graduations
  -- (all of them, same coordinates and widths), numerals, scale letters and
  -- cursor as the full render. Only the wide fills (background disc, ring
  -- shading) are left out; it assumes the target already has a clean
  -- background.
  layout.primitives = (opts = {}) =>
    opts = opts or {}
    light = opts.light and true or false
    if layout.mode == "flat"
      layout\primitives_flat!
    else
      layout\primitives_circular light

  layout.primitives_circular = (light) =>
    prims = {}
    cx = layout.cx
    cy = layout.cy
    outer_r = layout.outer_radius
    n = #layout.rings
    unless light
      table.insert prims, { kind: "circle", cx: cx, cy: cy, r: outer_r + 4, w: 0, color: colors.disc }
    table.insert prims, { kind: "circle", cx: cx, cy: cy, r: outer_r + 4, w: 1, color: colors.rule }
    unless light
      -- Rotatable ring shading as a thick stroked circle covering the annulus
      -- exactly (no fill primitive, no transparency needed). It is a very
      -- wide stroke, so the light preview leaves it out.
      for i = n, 1, -1
        ring = layout.rings[i]
        if ring.rotatable
          { outer: ring_outer, inner: ring_inner } = layout\ring_radii i
          mid = (ring_outer + ring_inner) / 2
          table.insert prims, { kind: "circle", cx: cx, cy: cy, r: mid, w: ring_outer - ring_inner, color: colors.shade }
    for i = 1, n
      { outer: ring_outer, inner: ring_inner } = layout\ring_radii i
      table.insert prims, { kind: "circle", cx: cx, cy: cy, r: ring_outer, w: 1, color: colors.rule }
      table.insert prims, { kind: "circle", cx: cx, cy: cy, r: ring_inner, w: 1, color: colors.rule }
    for i = 1, n
      ring = layout.rings[i]
      { outer: ring_outer, inner: ring_inner } = layout\ring_radii i
      rotation = (ring.rotation or 0) + layout.global_rotation
      has_both = (layout.is_visible ring.outer) and (layout.is_visible ring.inner)
      for side in *{ "outer", "inner" }
        scale = ring[side]
        continue unless layout.is_visible scale
        continue if scale.error
        layout\draw_scale prims, scale, ring_outer, ring_inner, rotation, side, i, has_both
    angle = radians layout.cursor_angle - 90
    r2 = outer_r + 8
    table.insert prims, { kind: "line", x1: cx, y1: cy, x2: cx + r2 * cos(angle), y2: cy + r2 * sin(angle), w: 2, color: colors.cursor }
    table.insert prims, { kind: "circle", cx: cx + r2 * cos(angle), cy: cy + r2 * sin(angle), r: 4, w: 0, color: colors.cursor }
    prims

  layout.draw_scale = (prims, scale, ring_outer, ring_inner, rotation, side, ring_index, has_both) =>
    cx = layout.cx
    cy = layout.cy
    is_outer = side == "outer"
    tick_radius = if is_outer then ring_outer else ring_inner
    -- Outer-edge scales point inward, inner-edge scales point outward, so
    -- adjacent rings face each other across a shared circle (reference).
    tick_dir = if is_outer then -1 else 1
    ring_width = ring_outer - ring_inner
    budget = if has_both then ring_width / 2 else ring_width
    ticks = scale\generate_ticks layout.effective_min_tick_angle
    size_factor = if has_both then 0.55 else 0.32
    label_font_size = max 9, min(24, budget * size_factor)
    letter_font_size = label_font_size * (17 / 22)
    label_gap = label_font_size * 0.3 + 5
    label_half_height = label_font_size * 0.4
    -- Tick length follows the ring thickness, capped at the reference's
    -- 20 px: a thick ring gets clearly distinct major/medium/minor
    -- graduations without the long radial strokes that used to cross the
    -- numerals and the neighbouring ring (reference maxTickLen).
    max_tick_len = max 6, min(20, budget - label_gap - label_half_height - 2)
    approx_label_r = tick_radius + tick_dir * (max_tick_len + label_gap)
    min_label_angle = 0
    letter_min_angle = 0
    if approx_label_r ~= 0
      min_label_angle = (label_font_size * 2 / approx_label_r) * 180 / pi
      letter_min_angle = ((letter_font_size * 0.75 * #scale.label + label_font_size * 2) / 2 / approx_label_r) * 180 / pi
    label_slot = 2 * (ring_index - 1) + (if is_outer then 0 else 1)
    scale_label_offset = letter_min_angle + 2 + label_slot * 12

    -- Where level-1 numerals will actually land, so the scale letter can be
    -- placed in a free angular slot (reference _drawScale).
    label_offset = scale_label_offset
    occupied = {}
    prev_occupied = nil
    prev_occupied_width = 0
    for tick in *ticks
      continue unless (tick.level or 1) == 1
      angle = scale\value_to_angle tick.value
      continue unless angle
      width = layout.measure_text format_tick_label(tick.value, scale, tick.deg_value), label_font_size
      if prev_occupied
        diff = abs(angle - prev_occupied) % 360
        diff = 360 - diff if diff > 180
        min_gap = min_label_angle
        if approx_label_r ~= 0
          min_gap = max min_gap, ((prev_occupied_width + width) / 2 + 4) / approx_label_r * 180 / pi
        continue if diff < min_gap
      prev_occupied = angle
      prev_occupied_width = width
      table.insert occupied, normalize_angle angle + rotation
    spread = 0
    while spread <= 60
      candidates = if spread == 0
        { scale_label_offset }
      else
        { scale_label_offset + spread, scale_label_offset - spread }
      clear_candidate = nil
      for candidate in *candidates
        norm = normalize_angle candidate
        clear = true
        for occupied_angle in *occupied
          d = abs(norm - occupied_angle) % 360
          d = 360 - d if d > 180
          if d < letter_min_angle
            clear = false
            break
        if clear
          clear_candidate = norm
          break
      if clear_candidate
        label_offset = clear_candidate
        break
      spread += 3

    -- Priority labels (the upper bound of a trig range) are always drawn:
    -- ordinary labels that would overlap one give way, wherever they sit in
    -- the sweep. Place them first so the sequential filter can avoid them.
    priority_labels = {}
    for tick in *ticks
      continue unless tick.priority and (tick.level or 1) == 1
      angle = scale\value_to_angle tick.value
      continue unless angle
      width = layout.measure_text format_tick_label(tick.value, scale, tick.deg_value), label_font_size
      table.insert priority_labels, { angle: angle, width: width }

    last_label_angle = nil
    last_label_width = 0
    for tick in *ticks
      angle = scale\value_to_angle tick.value
      continue unless angle
      level = tick.level or 1
      total_angle = angle + rotation - 90
      is_half = abs((tick.value % 1) - 0.5) < 0.01
      tick_len = 0
      line_width = 0
      font_size = 0
      show_label = false
      if level == 1
        tick_len = max_tick_len
        line_width = 2.5
        font_size = label_font_size
        -- Numerals are cheap (a text primitive each); the spacing filter
        -- below keeps neighbouring ones from overlapping.
        show_label = true
      elseif level == 2
        tick_len = if is_half then max_tick_len * 0.88 else max_tick_len * 0.65
        line_width = if is_half then 2.0 else 1.2
        font_size = 0
        show_label = false
      else
        tick_len = max_tick_len * 0.4
        line_width = 0.8
        font_size = 0
        show_label = false
      if show_label
        width = layout.measure_text format_tick_label(tick.value, scale, tick.deg_value), font_size
        unless tick.priority
          if last_label_angle
            diff = abs(angle - last_label_angle) % 360
            diff = 360 - diff if diff > 180
            min_gap = min_label_angle
            if approx_label_r ~= 0
              min_gap = max min_gap, ((last_label_width + width) / 2 + 4) / approx_label_r * 180 / pi
            show_label = diff >= min_gap
          if show_label
            for placed in *priority_labels
              diff = abs(angle - placed.angle) % 360
              diff = 360 - diff if diff > 180
              min_gap = min_label_angle
              if approx_label_r ~= 0
                min_gap = max min_gap, ((placed.width + width) / 2 + 4) / approx_label_r * 180 / pi
              if diff < min_gap
                show_label = false
                break
        if show_label and not tick.priority
          last_label_angle = angle
          last_label_width = width
      tick_color = if is_half
        colors.accent
      elseif level == 1
        colors.tick_major
      elseif level == 2
        colors.tick_medium
      else
        colors.tick_minor
      rad = radians total_angle
      r1 = tick_radius
      r2 = tick_radius + tick_dir * tick_len
      table.insert prims, {
        kind: "line"
        x1: cx + r1 * cos(rad)
        y1: cy + r1 * sin(rad)
        x2: cx + r2 * cos(rad)
        y2: cy + r2 * sin(rad)
        w: line_width * TICK_WIDTH_SCALE
        color: tick_color
      }
      if show_label
        label_r = tick_radius + tick_dir * (tick_len + label_gap)
        angular_offset = 0
        if label_r ~= 0
          angular_offset = ((line_width / 2 + 2) / label_r) * (180 / pi)
        label_total = total_angle + angular_offset
        label_rad = radians label_total
        lx = cx + label_r * cos(label_rad)
        ly = cy + label_r * sin(label_rad)
        table.insert prims, {
          kind: "text"
          x: lx
          y: ly
          text: format_tick_label tick.value, scale, tick.deg_value
          size: font_size
          angle: label_total + 90
          color: tick_color
        }

    -- Scale letter at the numeral radius, fixed on screen (reference).
    letter_rad = radians label_offset - 90
    lx = cx + approx_label_r * cos(letter_rad)
    ly = cy + approx_label_r * sin(letter_rad)
    table.insert prims, {
      kind: "text"
      x: lx
      y: ly
      text: scale.label
      size: letter_font_size
      angle: label_offset
      color: colors.scale_label
    }

  layout.primitives_flat = =>
    prims = {}
    n = #layout.rings
    for i = 1, n
      ring = layout.rings[i]
      { top: top, bottom: bottom } = layout\band_y_range i
      table.insert prims, { kind: "line", x1: 0, y1: top, x2: layout.width, y2: top, w: 1, color: colors.rule }
      table.insert prims, { kind: "line", x1: 0, y1: bottom, x2: layout.width, y2: bottom, w: 1, color: colors.rule }
      rotation = (ring.rotation or 0) + layout.global_rotation
      has_both = (layout.is_visible ring.outer) and (layout.is_visible ring.inner)
      for side in *{ "outer", "inner" }
        scale = ring[side]
        continue unless layout.is_visible scale
        continue if scale.error
        layout\draw_scale_flat prims, scale, top, bottom, rotation, side, has_both
    cursor_x = normalize_angle(layout.cursor_angle) / 360 * layout.band_width + layout.margin_px
    -- The cursor only spans the bands: it used to cross the whole screen,
    -- including the old title bar and the readout area.
    if n > 0
      first_band = layout\band_y_range 1
      last_band = layout\band_y_range n
      -- Band 1 is the bottom band and band n the top one: the cursor spans
      -- from the top of band n to the bottom of band 1, and its dot stays at
      -- the bottom of the cursor.
      table.insert prims, { kind: "line", x1: cursor_x, y1: last_band.top, x2: cursor_x, y2: first_band.bottom, w: 2, color: colors.cursor }
      table.insert prims, { kind: "circle", cx: cursor_x, cy: first_band.bottom - 6, r: 4, w: 0, color: colors.cursor }
    prims

  layout.draw_scale_flat = (prims, scale, top, bottom, rotation, side, has_both) =>
    return if layout.band_width <= 0
    is_outer = side == "outer"
    -- Bands stack inside-out: band i (ring i) is below band i+1, and the
    -- outer edge of ring i is the top of band i, shared with the inner
    -- edge of ring i+1 at the bottom of band i+1. So an outer scale sits on
    -- the top edge and points down into its band, an inner scale on the
    -- bottom edge and points up: adjacent scales meet back to back on the
    -- frontier between their bands, as they face each other in circular mode.
    baseline = if is_outer then top else bottom
    tick_dir = if is_outer then 1 else -1
    band_height = bottom - top
    budget = if has_both then band_height / 2 else band_height
    font_size = max 9, min(20, budget * (if has_both then 0.5 else 0.3))
    -- Same cap as the reference FlatRuler: 18 px at most, never past the
    -- label's own line.
    max_tick_len = max 6, min(18, budget - font_size - 4)
    ticks = scale\generate_ticks layout.effective_min_tick_angle
    repeats = ceil(layout.width / layout.band_width) + 2

    -- Collect every (tick, tile) instance first so labels can be filtered in
    -- real left-to-right order (reference FlatRuler does the same).
    instances = {}
    for tick in *ticks
      angle = scale\value_to_angle tick.value
      continue unless angle
      level = tick.level or 1
      phase = normalize_angle(angle + rotation) / 360 * layout.band_width
      is_half = abs((tick.value % 1) - 0.5) < 0.01
      tick_len = 0
      line_width = 0
      show_label = false
      if level == 1
        tick_len = max_tick_len
        line_width = 2.5
        show_label = true
      elseif level == 2
        tick_len = if is_half then max_tick_len * 0.88 else max_tick_len * 0.65
        line_width = if is_half then 2.0 else 1.2
        show_label = false
      else
        tick_len = max_tick_len * 0.4
        line_width = 0.8
        show_label = false
      for k = -1, repeats
        x = phase + k * layout.band_width + layout.margin_px
        continue if x < -max_tick_len or x > layout.width + max_tick_len
        table.insert instances, {
          x: x
          tick_len: tick_len
          line_width: line_width
          is_half: is_half
          show_label: show_label
          priority: tick.priority
          value: tick.value
          deg_value: tick.deg_value
        }
    table.sort instances, (a, b) -> a.x < b.x

    -- The scale letter is drawn in the left margin, past the tick ends:
    -- reserve its width so no numeral is drawn over it.
    letter_width = layout.measure_text scale.label, font_size
    last_label_right = 24 + letter_width + 4
    label_half = font_size * 0.5
    -- Priority labels are always drawn: ordinary labels that would overlap
    -- one give way. Their spans are known up front, in both directions.
    priority_spans = {}
    for inst in *instances
      continue unless inst.show_label and inst.priority
      label = format_tick_label inst.value, scale, inst.deg_value
      width = layout.measure_text label, font_size
      table.insert priority_spans, { left: inst.x - width / 2, right: inst.x + width / 2 }
    for inst in *instances
      tick_color = if inst.is_half
        colors.accent
      elseif inst.line_width >= 2
        colors.tick_major
      elseif inst.line_width >= 1
        colors.tick_medium
      else
        colors.tick_minor
      table.insert prims, {
        kind: "line"
        x1: inst.x
        y1: baseline
        x2: inst.x
        y2: baseline + tick_dir * inst.tick_len
        w: inst.line_width * TICK_WIDTH_SCALE
        color: tick_color
      }
      continue unless inst.show_label
      label = format_tick_label inst.value, scale, inst.deg_value
      label_width = layout.measure_text label, font_size
      label_left = inst.x - label_width / 2
      label_right = inst.x + label_width / 2
      unless inst.priority
        continue if label_left < last_label_right + 2
        blocked = false
        for span in *priority_spans
          if label_left < span.right + 2 and label_right > span.left - 2
            blocked = true
            break
        continue if blocked
      -- The text primitive is centered on y: push the whole glyph box past
      -- the tick end so numerals never sit on the graduations, and keep it
      -- inside the band.
      label_y = baseline + tick_dir * (inst.tick_len + label_half + 3)
      if tick_dir > 0
        label_y = min bottom - label_half, label_y
      else
        label_y = max top + label_half, label_y
      table.insert prims, {
        kind: "text"
        x: inst.x
        y: label_y
        text: label
        size: font_size
        angle: 0
        color: tick_color
      }
      last_label_right = inst.x + label_width / 2
    -- The letter sits in the left margin, its y derived from the baseline.
    letter_y = baseline + tick_dir * (max_tick_len + font_size)
    if tick_dir > 0
      letter_y = min bottom - font_size / 2, letter_y
    else
      letter_y = max top + font_size / 2, letter_y
    table.insert prims, {
      kind: "text"
      x: 24
      y: letter_y
      text: scale.label
      size: font_size
      angle: 0
      color: colors.scale_label
    }

  layout\resize opts.width, opts.height
  layout

return {
  :new_layout
  :normalize_angle
  :colors
}
