local abs, atan2, ceil, cos, floor, max, min, pi, sin, sqrt
do
  local _obj_0 = math
  abs, atan2, ceil, cos, floor, max, min, pi, sin, sqrt = _obj_0.abs, _obj_0.atan2, _obj_0.ceil, _obj_0.cos, _obj_0.floor, _obj_0.max, _obj_0.min, _obj_0.pi, _obj_0.sin, _obj_0.sqrt
end
local format_tick_label
format_tick_label = require("sliderule.scales").format_tick_label
local TICK_WIDTH_SCALE = 1.6
local colors = {
  paper = 1,
  disc = 0.97,
  shade = 0.92,
  rule = 0.7,
  tick_minor = 0.55,
  tick_medium = 0.35,
  tick_major = 0,
  label = 0.25,
  scale_label = 0.45,
  cursor = 0,
  accent = 0.15
}
local normalize_angle
normalize_angle = function(angle)
  return ((angle % 360) + 360) % 360
end
local utf8_length
utf8_length = function(text)
  local count = 0
  for _ in tostring(text):gmatch("[^\128-\191]") do
    count = count + 1
  end
  return count
end
local default_measure_text
default_measure_text = function(text, size)
  return utf8_length(text) * size * 0.6
end
local linked_indices
linked_indices = function(rings, index)
  local indices = {
    index
  }
  local group = rings[index] and rings[index].group
  if group then
    for i, ring in ipairs(rings) do
      if i ~= index and ring.group == group then
        table.insert(indices, i)
      end
    end
  end
  return indices
end
local radians
radians = function(deg)
  return deg * pi / 180
end
local default_is_visible
default_is_visible = function(scale)
  return scale and scale.visible ~= false
end
local new_layout
new_layout = function(opts)
  if opts == nil then
    opts = { }
  end
  opts = opts or { }
  local layout = {
    width = opts.width or 0,
    height = opts.height or 0,
    mode = opts.mode or "circular",
    rings = opts.rings or { },
    cursor_angle = opts.cursor_angle or 0,
    global_rotation = opts.global_rotation or 0,
    min_tick_angle = opts.min_tick_angle or 3,
    off_center = opts.off_center or false,
    precise = opts.precise or false,
    is_visible = opts.is_visible or default_is_visible,
    measure_text = opts.measure_text or default_measure_text,
    dragging = nil,
    cx = 0,
    cy = 0,
    outer_radius = 0,
    ring_width = 0,
    last_ring_extra = 0,
    band_width = 0,
    band_height = 0,
    band_height_cap = opts.band_height_cap or 110,
    start_y = 0,
    margin_px = 0,
    bottom_inset = opts.bottom_inset or 0,
    effective_min_tick_angle = opts.min_tick_angle or 3
  }
  layout.resize_circular = function(self)
    local w = layout.width
    local h = max(0, layout.height - layout.bottom_inset)
    if layout.off_center then
      if w >= h then
        layout.cx = w / 2
        layout.cy = h * 3 / 4
        layout.outer_radius = max(0, min(h * 0.75, w / 2 - 8))
      else
        layout.cx = w / 4
        layout.cy = h / 2
        layout.outer_radius = max(0, min(w * 0.75, h / 2 - 8))
      end
    else
      layout.cx = w / 2
      layout.cy = h / 2
      layout.outer_radius = max(0, min(w, h) / 2 - 8)
    end
    local n = #layout.rings
    if n > 0 then
      layout.ring_width = layout.outer_radius / (n * 1.5 + 1)
    else
      layout.ring_width = 0
    end
    local last_ring = layout.rings[1]
    local last_has_both = last_ring and (layout.is_visible(last_ring.outer)) and (layout.is_visible(last_ring.inner))
    local hole_r = layout.outer_radius - n * layout.ring_width
    local min_hole_r = layout.ring_width * 0.6
    if last_has_both then
      layout.last_ring_extra = max(0, min(layout.ring_width * 0.6, hole_r - min_hole_r))
    else
      layout.last_ring_extra = 0
    end
    layout.effective_min_tick_angle = layout.min_tick_angle
  end
  layout.resize_flat = function(self)
    local w = layout.width
    local h = max(0, layout.height - layout.bottom_inset)
    local margin_fraction = 0.045
    if w > 0 then
      layout.band_width = w / (1 + 2 * margin_fraction)
    else
      layout.band_width = 0
    end
    layout.margin_px = margin_fraction * layout.band_width
    if layout.band_width > 0 then
      layout.effective_min_tick_angle = max(layout.min_tick_angle, 3 * 360 / layout.band_width)
    else
      layout.effective_min_tick_angle = layout.min_tick_angle
    end
    local n = #layout.rings
    if n > 0 then
      layout.band_height = min(h / (n * 1.5 + 1), layout.band_height_cap)
    else
      layout.band_height = 0
    end
    layout.start_y = (h - n * layout.band_height) / 2
  end
  layout.resize = function(self, width, height)
    if width then
      layout.width = width
    end
    if height then
      layout.height = height
    end
    if layout.mode == "flat" then
      layout:resize_flat()
    else
      layout:resize_circular()
    end
    return layout
  end
  layout.ring_radii = function(self, index)
    local n = #layout.rings
    if not (index >= 1 and index <= n) then
      return nil
    end
    local outer_r = layout.outer_radius - (n - index) * layout.ring_width
    local extra
    if index == 1 then
      extra = layout.last_ring_extra
    else
      extra = 0
    end
    local inner_r = outer_r - layout.ring_width - extra
    return {
      outer = outer_r,
      inner = inner_r
    }
  end
  layout.band_y_range = function(self, index)
    local top = layout.start_y + (#layout.rings - index) * layout.band_height
    return {
      top = top,
      bottom = top + layout.band_height
    }
  end
  layout.angle_of = function(self, x, y)
    return normalize_angle(atan2(y - layout.cy, x - layout.cx) * 180 / pi + 90)
  end
  layout.radius_of = function(self, x, y)
    local dx = x - layout.cx
    local dy = y - layout.cy
    return sqrt(dx * dx + dy * dy)
  end
  layout.hit_test = function(self, x, y)
    if layout.mode == "flat" then
      for i = 1, #layout.rings do
        local top, bottom
        do
          local _obj_0 = layout:band_y_range(i)
          top, bottom = _obj_0.top, _obj_0.bottom
        end
        if y >= top and y <= bottom then
          return i
        end
      end
    else
      local radius = layout:radius_of(x, y)
      for i = 1, #layout.rings do
        local outer_r, inner_r
        do
          local _obj_0 = layout:ring_radii(i)
          outer_r, inner_r = _obj_0.outer, _obj_0.inner
        end
        if radius >= inner_r and radius <= outer_r then
          return i
        end
      end
    end
  end
  layout.down = function(self, x, y)
    if layout.dragging then
      return nil
    end
    if layout.mode == "flat" then
      return layout:down_flat(x, y)
    else
      return layout:down_circular(x, y)
    end
  end
  layout.down_circular = function(self, x, y)
    local angle = layout:angle_of(x, y)
    local radius = layout:radius_of(x, y)
    for i = 1, #layout.rings do
      local ring = layout.rings[i]
      local outer_r, inner_r
      do
        local _obj_0 = layout:ring_radii(i)
        outer_r, inner_r = _obj_0.outer, _obj_0.inner
      end
      if radius >= inner_r and radius <= outer_r and ring.rotatable then
        local start_rotation = ring.rotation or 0
        local start_rotations = { }
        local _list_0 = linked_indices(layout.rings, i)
        for _index_0 = 1, #_list_0 do
          local j = _list_0[_index_0]
          start_rotations[j] = layout.rings[j].rotation or 0
        end
        layout.dragging = {
          type = "ring",
          index = i,
          start_angle = angle,
          start_rotation = start_rotation,
          start_rotations = start_rotations
        }
        return {
          type = "ring",
          index = i,
          rotation = start_rotation
        }
      end
    end
    if #layout.rings > 0 and radius < layout:ring_radii(1).inner then
      local start_rotation = layout.global_rotation
      layout.dragging = {
        type = "global",
        start_angle = angle,
        start_rotation = start_rotation
      }
      return {
        type = "global",
        rotation = start_rotation
      }
    end
    layout.dragging = {
      type = "cursor",
      start_angle = angle,
      start_rotation = layout.cursor_angle
    }
    layout.cursor_angle = angle
    return {
      type = "cursor",
      angle = angle
    }
  end
  layout.down_flat = function(self, x, y)
    for i = 1, #layout.rings do
      local top, bottom
      do
        local _obj_0 = layout:band_y_range(i)
        top, bottom = _obj_0.top, _obj_0.bottom
      end
      if y >= top and y <= bottom then
        local ring = layout.rings[i]
        if ring.rotatable then
          local start_rotation = ring.rotation or 0
          local start_rotations = { }
          local _list_0 = linked_indices(layout.rings, i)
          for _index_0 = 1, #_list_0 do
            local j = _list_0[_index_0]
            start_rotations[j] = layout.rings[j].rotation or 0
          end
          layout.dragging = {
            type = "ring",
            index = i,
            start_x = x,
            start_rotation = start_rotation,
            start_rotations = start_rotations
          }
          return {
            type = "ring",
            index = i,
            rotation = start_rotation
          }
        end
        local start_rotation = layout.global_rotation
        layout.dragging = {
          type = "global",
          start_x = x,
          start_rotation = start_rotation
        }
        return {
          type = "global",
          rotation = start_rotation
        }
      end
    end
    layout.dragging = {
      type = "cursor",
      start_x = x,
      start_rotation = layout.cursor_angle
    }
    if layout.band_width > 0 then
      layout.cursor_angle = normalize_angle((x - layout.margin_px) / layout.band_width * 360)
    end
    return {
      type = "cursor",
      angle = layout.cursor_angle
    }
  end
  layout.move = function(self, x, y)
    if not (layout.dragging) then
      return nil
    end
    if layout.mode == "flat" then
      return layout:move_flat(x, y)
    else
      return layout:move_circular(x, y)
    end
  end
  layout.move_circular = function(self, x, y)
    local drag = layout.dragging
    local angle = layout:angle_of(x, y)
    local delta = angle - drag.start_angle
    while delta > 180 do
      delta = delta - 360
    end
    while delta < -180 do
      delta = delta + 360
    end
    local speed
    if layout.precise then
      speed = 0.1
    else
      speed = 1
    end
    if drag.type == "ring" then
      for index, start in pairs(drag.start_rotations) do
        layout.rings[index].rotation = normalize_angle(start + delta * speed)
      end
      local ring = layout.rings[drag.index]
      return {
        type = "ring",
        index = drag.index,
        rotation = ring.rotation
      }
    elseif drag.type == "global" then
      layout.global_rotation = normalize_angle(drag.start_rotation + delta * speed)
      return {
        type = "global",
        rotation = layout.global_rotation
      }
    else
      layout.cursor_angle = normalize_angle(drag.start_rotation + delta * speed)
      return {
        type = "cursor",
        angle = layout.cursor_angle
      }
    end
  end
  layout.move_flat = function(self, x, y)
    local drag = layout.dragging
    local speed
    if layout.precise then
      speed = 0.1
    else
      speed = 1
    end
    local deg_delta
    if layout.band_width > 0 then
      deg_delta = (x - drag.start_x) / layout.band_width * 360 * speed
    else
      deg_delta = 0
    end
    if drag.type == "cursor" then
      layout.cursor_angle = normalize_angle(drag.start_rotation + deg_delta)
      return {
        type = "cursor",
        angle = layout.cursor_angle
      }
    elseif drag.type == "ring" then
      for index, start in pairs(drag.start_rotations) do
        layout.rings[index].rotation = normalize_angle(start + deg_delta)
      end
      local ring = layout.rings[drag.index]
      return {
        type = "ring",
        index = drag.index,
        rotation = ring.rotation
      }
    else
      layout.global_rotation = normalize_angle(drag.start_rotation + deg_delta)
      return {
        type = "global",
        rotation = layout.global_rotation
      }
    end
  end
  layout.up = function(self)
    layout.dragging = nil
  end
  layout.primitives = function(self, opts)
    if opts == nil then
      opts = { }
    end
    opts = opts or { }
    local light = opts.light and true or false
    if layout.mode == "flat" then
      return layout:primitives_flat()
    else
      return layout:primitives_circular(light)
    end
  end
  layout.primitives_circular = function(self, light)
    local prims = { }
    local cx = layout.cx
    local cy = layout.cy
    local outer_r = layout.outer_radius
    local n = #layout.rings
    if not (light) then
      table.insert(prims, {
        kind = "circle",
        cx = cx,
        cy = cy,
        r = outer_r + 4,
        w = 0,
        color = colors.disc
      })
    end
    table.insert(prims, {
      kind = "circle",
      cx = cx,
      cy = cy,
      r = outer_r + 4,
      w = 1,
      color = colors.rule
    })
    if not (light) then
      for i = n, 1, -1 do
        local ring = layout.rings[i]
        if ring.rotatable then
          local ring_outer, ring_inner
          do
            local _obj_0 = layout:ring_radii(i)
            ring_outer, ring_inner = _obj_0.outer, _obj_0.inner
          end
          local mid = (ring_outer + ring_inner) / 2
          table.insert(prims, {
            kind = "circle",
            cx = cx,
            cy = cy,
            r = mid,
            w = ring_outer - ring_inner,
            color = colors.shade
          })
        end
      end
    end
    for i = 1, n do
      local ring_outer, ring_inner
      do
        local _obj_0 = layout:ring_radii(i)
        ring_outer, ring_inner = _obj_0.outer, _obj_0.inner
      end
      table.insert(prims, {
        kind = "circle",
        cx = cx,
        cy = cy,
        r = ring_outer,
        w = 1,
        color = colors.rule
      })
      table.insert(prims, {
        kind = "circle",
        cx = cx,
        cy = cy,
        r = ring_inner,
        w = 1,
        color = colors.rule
      })
    end
    for i = 1, n do
      local ring = layout.rings[i]
      local ring_outer, ring_inner
      do
        local _obj_0 = layout:ring_radii(i)
        ring_outer, ring_inner = _obj_0.outer, _obj_0.inner
      end
      local rotation = (ring.rotation or 0) + layout.global_rotation
      local has_both = (layout.is_visible(ring.outer)) and (layout.is_visible(ring.inner))
      local _list_0 = {
        "outer",
        "inner"
      }
      for _index_0 = 1, #_list_0 do
        local _continue_0 = false
        repeat
          local side = _list_0[_index_0]
          local scale = ring[side]
          if not (layout.is_visible(scale)) then
            _continue_0 = true
            break
          end
          if scale.error then
            _continue_0 = true
            break
          end
          layout:draw_scale(prims, scale, ring_outer, ring_inner, rotation, side, i, has_both)
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
    end
    local angle = radians(layout.cursor_angle - 90)
    local r2 = outer_r + 8
    table.insert(prims, {
      kind = "line",
      x1 = cx,
      y1 = cy,
      x2 = cx + r2 * cos(angle),
      y2 = cy + r2 * sin(angle),
      w = 2,
      color = colors.cursor
    })
    table.insert(prims, {
      kind = "circle",
      cx = cx + r2 * cos(angle),
      cy = cy + r2 * sin(angle),
      r = 4,
      w = 0,
      color = colors.cursor
    })
    return prims
  end
  layout.draw_scale = function(self, prims, scale, ring_outer, ring_inner, rotation, side, ring_index, has_both)
    local cx = layout.cx
    local cy = layout.cy
    local is_outer = side == "outer"
    local tick_radius
    if is_outer then
      tick_radius = ring_outer
    else
      tick_radius = ring_inner
    end
    local tick_dir
    if is_outer then
      tick_dir = -1
    else
      tick_dir = 1
    end
    local ring_width = ring_outer - ring_inner
    local budget
    if has_both then
      budget = ring_width / 2
    else
      budget = ring_width
    end
    local ticks = scale:generate_ticks(layout.effective_min_tick_angle)
    local size_factor
    if has_both then
      size_factor = 0.55
    else
      size_factor = 0.32
    end
    local label_font_size = max(9, min(24, budget * size_factor))
    local letter_font_size = label_font_size * (17 / 22)
    local label_gap = label_font_size * 0.3 + 5
    local label_half_height = label_font_size * 0.4
    local max_tick_len = max(6, min(20, budget - label_gap - label_half_height - 2))
    local approx_label_r = tick_radius + tick_dir * (max_tick_len + label_gap)
    local min_label_angle = 0
    local letter_min_angle = 0
    if approx_label_r ~= 0 then
      min_label_angle = (label_font_size * 2 / approx_label_r) * 180 / pi
      letter_min_angle = ((letter_font_size * 0.75 * #scale.label + label_font_size * 2) / 2 / approx_label_r) * 180 / pi
    end
    local label_slot = 2 * (ring_index - 1) + ((function()
      if is_outer then
        return 0
      else
        return 1
      end
    end)())
    local scale_label_offset = letter_min_angle + 2 + label_slot * 12
    local label_offset = scale_label_offset
    local occupied = { }
    local prev_occupied = nil
    local prev_occupied_width = 0
    for _index_0 = 1, #ticks do
      local _continue_0 = false
      repeat
        local tick = ticks[_index_0]
        if not ((tick.level or 1) == 1) then
          _continue_0 = true
          break
        end
        local angle = scale:value_to_angle(tick.value)
        if not (angle) then
          _continue_0 = true
          break
        end
        local width = layout.measure_text(format_tick_label(tick.value, scale, tick.deg_value), label_font_size)
        if prev_occupied then
          local diff = abs(angle - prev_occupied) % 360
          if diff > 180 then
            diff = 360 - diff
          end
          local min_gap = min_label_angle
          if approx_label_r ~= 0 then
            min_gap = max(min_gap, ((prev_occupied_width + width) / 2 + 4) / approx_label_r * 180 / pi)
          end
          if diff < min_gap then
            _continue_0 = true
            break
          end
        end
        prev_occupied = angle
        prev_occupied_width = width
        table.insert(occupied, normalize_angle(angle + rotation))
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    local spread = 0
    while spread <= 60 do
      local candidates
      if spread == 0 then
        candidates = {
          scale_label_offset
        }
      else
        candidates = {
          scale_label_offset + spread,
          scale_label_offset - spread
        }
      end
      local clear_candidate = nil
      for _index_0 = 1, #candidates do
        local candidate = candidates[_index_0]
        local norm = normalize_angle(candidate)
        local clear = true
        for _index_1 = 1, #occupied do
          local occupied_angle = occupied[_index_1]
          local d = abs(norm - occupied_angle) % 360
          if d > 180 then
            d = 360 - d
          end
          if d < letter_min_angle then
            clear = false
            break
          end
        end
        if clear then
          clear_candidate = norm
          break
        end
      end
      if clear_candidate then
        label_offset = clear_candidate
        break
      end
      spread = spread + 3
    end
    local priority_labels = { }
    for _index_0 = 1, #ticks do
      local _continue_0 = false
      repeat
        local tick = ticks[_index_0]
        if not (tick.priority and (tick.level or 1) == 1) then
          _continue_0 = true
          break
        end
        local angle = scale:value_to_angle(tick.value)
        if not (angle) then
          _continue_0 = true
          break
        end
        local width = layout.measure_text(format_tick_label(tick.value, scale, tick.deg_value), label_font_size)
        table.insert(priority_labels, {
          angle = angle,
          width = width
        })
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    local last_label_angle = nil
    local last_label_width = 0
    for _index_0 = 1, #ticks do
      local _continue_0 = false
      repeat
        local tick = ticks[_index_0]
        local angle = scale:value_to_angle(tick.value)
        if not (angle) then
          _continue_0 = true
          break
        end
        local level = tick.level or 1
        local total_angle = angle + rotation - 90
        local is_half = abs((tick.value % 1) - 0.5) < 0.01
        local tick_len = 0
        local line_width = 0
        local font_size = 0
        local show_label = false
        if level == 1 then
          tick_len = max_tick_len
          line_width = 2.5
          font_size = label_font_size
          show_label = true
        elseif level == 2 then
          if is_half then
            tick_len = max_tick_len * 0.88
          else
            tick_len = max_tick_len * 0.65
          end
          if is_half then
            line_width = 2.0
          else
            line_width = 1.2
          end
          font_size = 0
          show_label = false
        else
          tick_len = max_tick_len * 0.4
          line_width = 0.8
          font_size = 0
          show_label = false
        end
        if show_label then
          local width = layout.measure_text(format_tick_label(tick.value, scale, tick.deg_value), font_size)
          if not (tick.priority) then
            if last_label_angle then
              local diff = abs(angle - last_label_angle) % 360
              if diff > 180 then
                diff = 360 - diff
              end
              local min_gap = min_label_angle
              if approx_label_r ~= 0 then
                min_gap = max(min_gap, ((last_label_width + width) / 2 + 4) / approx_label_r * 180 / pi)
              end
              show_label = diff >= min_gap
            end
            if show_label then
              for _index_1 = 1, #priority_labels do
                local placed = priority_labels[_index_1]
                local diff = abs(angle - placed.angle) % 360
                if diff > 180 then
                  diff = 360 - diff
                end
                local min_gap = min_label_angle
                if approx_label_r ~= 0 then
                  min_gap = max(min_gap, ((placed.width + width) / 2 + 4) / approx_label_r * 180 / pi)
                end
                if diff < min_gap then
                  show_label = false
                  break
                end
              end
            end
          end
          if show_label and not tick.priority then
            last_label_angle = angle
            last_label_width = width
          end
        end
        local tick_color
        if is_half then
          tick_color = colors.accent
        elseif level == 1 then
          tick_color = colors.tick_major
        elseif level == 2 then
          tick_color = colors.tick_medium
        else
          tick_color = colors.tick_minor
        end
        local rad = radians(total_angle)
        local r1 = tick_radius
        local r2 = tick_radius + tick_dir * tick_len
        table.insert(prims, {
          kind = "line",
          x1 = cx + r1 * cos(rad),
          y1 = cy + r1 * sin(rad),
          x2 = cx + r2 * cos(rad),
          y2 = cy + r2 * sin(rad),
          w = line_width * TICK_WIDTH_SCALE,
          color = tick_color
        })
        if show_label then
          local label_r = tick_radius + tick_dir * (tick_len + label_gap)
          local angular_offset = 0
          if label_r ~= 0 then
            angular_offset = ((line_width / 2 + 2) / label_r) * (180 / pi)
          end
          local label_total = total_angle + angular_offset
          local label_rad = radians(label_total)
          local lx = cx + label_r * cos(label_rad)
          local ly = cy + label_r * sin(label_rad)
          table.insert(prims, {
            kind = "text",
            x = lx,
            y = ly,
            text = format_tick_label(tick.value, scale, tick.deg_value),
            size = font_size,
            angle = label_total + 90,
            color = tick_color
          })
        end
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    local letter_rad = radians(label_offset - 90)
    local lx = cx + approx_label_r * cos(letter_rad)
    local ly = cy + approx_label_r * sin(letter_rad)
    return table.insert(prims, {
      kind = "text",
      x = lx,
      y = ly,
      text = scale.label,
      size = letter_font_size,
      angle = label_offset,
      color = colors.scale_label
    })
  end
  layout.primitives_flat = function(self)
    local prims = { }
    local n = #layout.rings
    for i = 1, n do
      local ring = layout.rings[i]
      local top, bottom
      do
        local _obj_0 = layout:band_y_range(i)
        top, bottom = _obj_0.top, _obj_0.bottom
      end
      table.insert(prims, {
        kind = "line",
        x1 = 0,
        y1 = top,
        x2 = layout.width,
        y2 = top,
        w = 1,
        color = colors.rule
      })
      table.insert(prims, {
        kind = "line",
        x1 = 0,
        y1 = bottom,
        x2 = layout.width,
        y2 = bottom,
        w = 1,
        color = colors.rule
      })
      local rotation = (ring.rotation or 0) + layout.global_rotation
      local has_both = (layout.is_visible(ring.outer)) and (layout.is_visible(ring.inner))
      local _list_0 = {
        "outer",
        "inner"
      }
      for _index_0 = 1, #_list_0 do
        local _continue_0 = false
        repeat
          local side = _list_0[_index_0]
          local scale = ring[side]
          if not (layout.is_visible(scale)) then
            _continue_0 = true
            break
          end
          if scale.error then
            _continue_0 = true
            break
          end
          layout:draw_scale_flat(prims, scale, top, bottom, rotation, side, has_both)
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
    end
    local cursor_x = normalize_angle(layout.cursor_angle) / 360 * layout.band_width + layout.margin_px
    if n > 0 then
      local first_band = layout:band_y_range(1)
      local last_band = layout:band_y_range(n)
      table.insert(prims, {
        kind = "line",
        x1 = cursor_x,
        y1 = last_band.top,
        x2 = cursor_x,
        y2 = first_band.bottom,
        w = 2,
        color = colors.cursor
      })
      table.insert(prims, {
        kind = "circle",
        cx = cursor_x,
        cy = first_band.bottom - 6,
        r = 4,
        w = 0,
        color = colors.cursor
      })
    end
    return prims
  end
  layout.draw_scale_flat = function(self, prims, scale, top, bottom, rotation, side, has_both)
    if layout.band_width <= 0 then
      return 
    end
    local is_outer = side == "outer"
    local baseline
    if is_outer then
      baseline = top
    else
      baseline = bottom
    end
    local tick_dir
    if is_outer then
      tick_dir = 1
    else
      tick_dir = -1
    end
    local band_height = bottom - top
    local budget
    if has_both then
      budget = band_height / 2
    else
      budget = band_height
    end
    local font_size = max(9, min(20, budget * ((function()
      if has_both then
        return 0.5
      else
        return 0.3
      end
    end)())))
    local max_tick_len = max(6, min(18, budget - font_size - 4))
    local ticks = scale:generate_ticks(layout.effective_min_tick_angle)
    local repeats = ceil(layout.width / layout.band_width) + 2
    local instances = { }
    for _index_0 = 1, #ticks do
      local _continue_0 = false
      repeat
        local tick = ticks[_index_0]
        local angle = scale:value_to_angle(tick.value)
        if not (angle) then
          _continue_0 = true
          break
        end
        local level = tick.level or 1
        local phase = normalize_angle(angle + rotation) / 360 * layout.band_width
        local is_half = abs((tick.value % 1) - 0.5) < 0.01
        local tick_len = 0
        local line_width = 0
        local show_label = false
        if level == 1 then
          tick_len = max_tick_len
          line_width = 2.5
          show_label = true
        elseif level == 2 then
          if is_half then
            tick_len = max_tick_len * 0.88
          else
            tick_len = max_tick_len * 0.65
          end
          if is_half then
            line_width = 2.0
          else
            line_width = 1.2
          end
          show_label = false
        else
          tick_len = max_tick_len * 0.4
          line_width = 0.8
          show_label = false
        end
        for k = -1, repeats do
          local _continue_1 = false
          repeat
            local x = phase + k * layout.band_width + layout.margin_px
            if x < -max_tick_len or x > layout.width + max_tick_len then
              _continue_1 = true
              break
            end
            table.insert(instances, {
              x = x,
              tick_len = tick_len,
              line_width = line_width,
              is_half = is_half,
              show_label = show_label,
              priority = tick.priority,
              value = tick.value,
              deg_value = tick.deg_value
            })
            _continue_1 = true
          until true
          if not _continue_1 then
            break
          end
        end
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    table.sort(instances, function(a, b)
      return a.x < b.x
    end)
    local letter_width = layout.measure_text(scale.label, font_size)
    local last_label_right = 24 + letter_width + 4
    local label_half = font_size * 0.5
    local priority_spans = { }
    for _index_0 = 1, #instances do
      local _continue_0 = false
      repeat
        local inst = instances[_index_0]
        if not (inst.show_label and inst.priority) then
          _continue_0 = true
          break
        end
        local label = format_tick_label(inst.value, scale, inst.deg_value)
        local width = layout.measure_text(label, font_size)
        table.insert(priority_spans, {
          left = inst.x - width / 2,
          right = inst.x + width / 2
        })
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    for _index_0 = 1, #instances do
      local _continue_0 = false
      repeat
        local inst = instances[_index_0]
        local tick_color
        if inst.is_half then
          tick_color = colors.accent
        elseif inst.line_width >= 2 then
          tick_color = colors.tick_major
        elseif inst.line_width >= 1 then
          tick_color = colors.tick_medium
        else
          tick_color = colors.tick_minor
        end
        table.insert(prims, {
          kind = "line",
          x1 = inst.x,
          y1 = baseline,
          x2 = inst.x,
          y2 = baseline + tick_dir * inst.tick_len,
          w = inst.line_width * TICK_WIDTH_SCALE,
          color = tick_color
        })
        if not (inst.show_label) then
          _continue_0 = true
          break
        end
        local label = format_tick_label(inst.value, scale, inst.deg_value)
        local label_width = layout.measure_text(label, font_size)
        local label_left = inst.x - label_width / 2
        local label_right = inst.x + label_width / 2
        if not (inst.priority) then
          if label_left < last_label_right + 2 then
            _continue_0 = true
            break
          end
          local blocked = false
          for _index_1 = 1, #priority_spans do
            local span = priority_spans[_index_1]
            if label_left < span.right + 2 and label_right > span.left - 2 then
              blocked = true
              break
            end
          end
          if blocked then
            _continue_0 = true
            break
          end
        end
        local label_y = baseline + tick_dir * (inst.tick_len + label_half + 3)
        if tick_dir > 0 then
          label_y = min(bottom - label_half, label_y)
        else
          label_y = max(top + label_half, label_y)
        end
        table.insert(prims, {
          kind = "text",
          x = inst.x,
          y = label_y,
          text = label,
          size = font_size,
          angle = 0,
          color = tick_color
        })
        last_label_right = inst.x + label_width / 2
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    local letter_y = baseline + tick_dir * (max_tick_len + font_size)
    if tick_dir > 0 then
      letter_y = min(bottom - font_size / 2, letter_y)
    else
      letter_y = max(top + font_size / 2, letter_y)
    end
    return table.insert(prims, {
      kind = "text",
      x = 24,
      y = letter_y,
      text = scale.label,
      size = font_size,
      angle = 0,
      color = colors.scale_label
    })
  end
  layout:resize(opts.width, opts.height)
  return layout
end
return {
  new_layout = new_layout,
  normalize_angle = normalize_angle,
  colors = colors
}
