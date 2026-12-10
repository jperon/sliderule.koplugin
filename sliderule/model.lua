local new_scale, builtin_scales, trig_scales, is_finite
do
  local _obj_0 = require("sliderule.scales")
  new_scale, builtin_scales, trig_scales, is_finite = _obj_0.new_scale, _obj_0.builtin_scales, _obj_0.trig_scales, _obj_0.is_finite
end
local ANGLE_UNITS = {
  "deg",
  "grad",
  "rad",
  "mil"
}
local DEFAULT_RING_SPECS = {
  {
    inner = nil,
    outer = "D",
    rotatable = false,
    rotation = 0
  },
  {
    inner = "C",
    outer = nil,
    rotatable = true,
    rotation = 0
  }
}
local normalize_angle
normalize_angle = function(angle)
  return ((angle % 360) + 360) % 360
end
local GROUP_NAMES = {
  "A",
  "B",
  "C",
  "D"
}
local valid_group
valid_group = function(group)
  for _index_0 = 1, #GROUP_NAMES do
    local name = GROUP_NAMES[_index_0]
    if group == name then
      return name
    end
  end
  return nil
end
local builtin_label
builtin_label = function(label, list)
  if list == nil then
    list = builtin_scales
  end
  local _list_0 = (list or builtin_scales)
  for _index_0 = 1, #_list_0 do
    local s = _list_0[_index_0]
    if s.label == label then
      return true
    end
  end
  return false
end
local valid_angle_unit
valid_angle_unit = function(unit)
  for _index_0 = 1, #ANGLE_UNITS do
    local name = ANGLE_UNITS[_index_0]
    if unit == name then
      return name
    end
  end
  return "deg"
end
local new_model
new_model = function(opts)
  if opts == nil then
    opts = { }
  end
  opts = opts or { }
  local model = {
    rings = { },
    cursor_angle = 0,
    global_rotation = 0,
    custom_scales = { },
    min_tick_angle = opts.min_tick_angle or 3,
    angle_unit = "deg",
    builtin_scales = { }
  }
  for _index_0 = 1, #builtin_scales do
    local s = builtin_scales[_index_0]
    table.insert(model.builtin_scales, s)
  end
  model.all_scales = function(self)
    local list = { }
    local _list_0 = model.builtin_scales
    for _index_0 = 1, #_list_0 do
      local s = _list_0[_index_0]
      table.insert(list, s)
    end
    local _list_1 = model.custom_scales
    for _index_0 = 1, #_list_1 do
      local s = _list_1[_index_0]
      table.insert(list, s)
    end
    return list
  end
  model.scale_by_label = function(self, label)
    local _list_0 = model:all_scales()
    for _index_0 = 1, #_list_0 do
      local s = _list_0[_index_0]
      if s.label == label then
        return s
      end
    end
    return nil
  end
  model.make_ring = function(self, spec)
    return {
      inner = spec.inner and model:scale_by_label(spec.inner),
      outer = spec.outer and model:scale_by_label(spec.outer),
      rotatable = spec.rotatable and true or false,
      rotation = spec.rotation or 0,
      group = valid_group(spec.group)
    }
  end
  model.set_angle_unit = function(self, unit)
    unit = valid_angle_unit(unit)
    local new_trig = { }
    local _list_0 = trig_scales(unit)
    for _index_0 = 1, #_list_0 do
      local s = _list_0[_index_0]
      new_trig[s.label] = s
    end
    local old_trig = { }
    local _list_1 = model.builtin_scales
    for _index_0 = 1, #_list_1 do
      local s = _list_1[_index_0]
      if new_trig[s.label] then
        old_trig[s.label] = s
      end
    end
    local swapped = { }
    local _list_2 = model.builtin_scales
    for _index_0 = 1, #_list_2 do
      local s = _list_2[_index_0]
      local entry = new_trig[s.label] or s
      table.insert(swapped, entry)
    end
    model.builtin_scales = swapped
    model.angle_unit = unit
    local _list_3 = model.rings
    for _index_0 = 1, #_list_3 do
      local ring = _list_3[_index_0]
      local _list_4 = {
        "inner",
        "outer"
      }
      for _index_1 = 1, #_list_4 do
        local side = _list_4[_index_1]
        local scale = ring[side]
        if scale and old_trig[scale.label] == scale then
          ring[side] = new_trig[scale.label]
        end
      end
    end
    return unit
  end
  model.reset = function(self)
    model.rings = { }
    for _index_0 = 1, #DEFAULT_RING_SPECS do
      local spec = DEFAULT_RING_SPECS[_index_0]
      table.insert(model.rings, model:make_ring(spec))
    end
    model.cursor_angle = 0
    model.global_rotation = 0
    return model
  end
  model.add_ring = function(self)
    table.insert(model.rings, {
      inner = nil,
      outer = nil,
      rotatable = false,
      rotation = 0
    })
    return #model.rings
  end
  model.remove_ring = function(self, index)
    if not (type(index) == "number" and model.rings[index]) then
      return false
    end
    table.remove(model.rings, index)
    return true
  end
  model.set_ring_scale = function(self, index, side, label)
    local ring = model.rings[index]
    if not (ring) then
      return false
    end
    if not (side == "inner" or side == "outer") then
      return false
    end
    if label == nil or label == "" then
      ring[side] = nil
      return true
    end
    local scale = model:scale_by_label(label)
    if not (scale) then
      return false
    end
    ring[side] = scale
    return true
  end
  model.set_ring_rotatable = function(self, index, rotatable)
    local ring = model.rings[index]
    if not (ring) then
      return false
    end
    local value = rotatable and true or false
    ring.rotatable = value
    if ring.group then
      local _list_0 = model.rings
      for _index_0 = 1, #_list_0 do
        local other = _list_0[_index_0]
        if other.group == ring.group then
          other.rotatable = value
        end
      end
    end
    return true
  end
  model.set_ring_group = function(self, index, group)
    local ring = model.rings[index]
    if not (ring) then
      return false
    end
    if group == nil or group == "" then
      ring.group = nil
      return true
    end
    local name = valid_group(group)
    if not (name) then
      return false
    end
    for i, other in ipairs(model.rings) do
      if i ~= index and other.group == name then
        ring.rotatable = other.rotatable
        break
      end
    end
    ring.group = name
    return true
  end
  model.read_at_cursor = function(self)
    local results = { }
    for ring_index, ring in ipairs(model.rings) do
      local ring_rotation = ring.rotation or 0
      local _list_0 = {
        "outer",
        "inner"
      }
      for _index_0 = 1, #_list_0 do
        local _continue_0 = false
        repeat
          local side = _list_0[_index_0]
          local scale = ring[side]
          if not (scale) then
            _continue_0 = true
            break
          end
          if scale.error then
            _continue_0 = true
            break
          end
          local rel_angle = normalize_angle(model.cursor_angle - ring_rotation - model.global_rotation)
          local value = scale:angle_to_value(rel_angle)
          if value and is_finite(value) then
            table.insert(results, {
              scale = scale,
              value = value,
              ring = ring_index,
              side = side
            })
          end
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
    end
    return results
  end
  model.serialize = function(self)
    local rings = { }
    local _list_0 = model.rings
    for _index_0 = 1, #_list_0 do
      local ring = _list_0[_index_0]
      table.insert(rings, {
        inner = ring.inner and ring.inner.label,
        outer = ring.outer and ring.outer.label,
        rotatable = ring.rotatable and true or false,
        rotation = ring.rotation or 0,
        group = ring.group
      })
    end
    local custom = { }
    local _list_1 = model.custom_scales
    for _index_0 = 1, #_list_1 do
      local s = _list_1[_index_0]
      table.insert(custom, s:to_json())
    end
    return {
      rings = rings,
      cursor_angle = model.cursor_angle,
      global_rotation = model.global_rotation,
      custom_scales = custom,
      min_tick_angle = model.min_tick_angle,
      angle_unit = model.angle_unit
    }
  end
  model.restore = function(self, data)
    if not (type(data) == "table") then
      return model
    end
    if data.angle_unit ~= nil then
      model:set_angle_unit(data.angle_unit)
    end
    model.custom_scales = { }
    if type(data.custom_scales) == "table" then
      local _list_0 = data.custom_scales
      for _index_0 = 1, #_list_0 do
        local def = _list_0[_index_0]
        if type(def) == "table" then
          local scale = new_scale(def)
          if not (scale.error) then
            table.insert(model.custom_scales, scale)
          end
        end
      end
    end
    if type(data.rings) == "table" and #data.rings > 0 then
      model.rings = { }
      local _list_0 = data.rings
      for _index_0 = 1, #_list_0 do
        local spec = _list_0[_index_0]
        if type(spec) == "table" then
          table.insert(model.rings, model:make_ring(spec))
        end
      end
    end
    if type(data.cursor_angle) == "number" then
      model.cursor_angle = normalize_angle(data.cursor_angle)
    end
    if type(data.global_rotation) == "number" then
      model.global_rotation = normalize_angle(data.global_rotation)
    end
    if type(data.min_tick_angle) == "number" then
      model.min_tick_angle = data.min_tick_angle
    end
    return model
  end
  model.export_scales = function(self)
    local defs = { }
    local _list_0 = model:all_scales()
    for _index_0 = 1, #_list_0 do
      local s = _list_0[_index_0]
      table.insert(defs, s:to_json())
    end
    return defs
  end
  model.import_scales = function(self, defs)
    if not (type(defs) == "table") then
      return 0, {
        {
          label = "?",
          message = "expected a table of scale definitions"
        }
      }
    end
    local imported = { }
    local errors = { }
    for _index_0 = 1, #defs do
      local def = defs[_index_0]
      if type(def) == "table" then
        local scale = new_scale(def)
        if scale.error then
          table.insert(errors, {
            label = def.label or "?",
            message = scale.error
          })
        elseif not builtin_label(scale.label, model.builtin_scales) then
          table.insert(imported, scale)
        end
      else
        table.insert(errors, {
          label = "?",
          message = "definition is not a table"
        })
      end
    end
    if #imported == 0 then
      return 0, errors
    end
    model.custom_scales = imported
    local _list_0 = model.rings
    for _index_0 = 1, #_list_0 do
      local ring = _list_0[_index_0]
      local _list_1 = {
        "inner",
        "outer"
      }
      for _index_1 = 1, #_list_1 do
        local side = _list_1[_index_1]
        local scale = ring[side]
        if scale and not scale.builtin then
          ring[side] = model:scale_by_label(scale.label)
        end
      end
    end
    return #imported, errors
  end
  model.add_custom_scale = function(self, opts)
    local scale = new_scale(opts)
    if scale.error then
      return nil, scale.error
    end
    table.insert(model.custom_scales, scale)
    return scale, nil
  end
  model.remove_scale = function(self, label)
    local kept = { }
    local _list_0 = model.custom_scales
    for _index_0 = 1, #_list_0 do
      local s = _list_0[_index_0]
      if not (s.label == label) then
        table.insert(kept, s)
      end
    end
    model.custom_scales = kept
    local _list_1 = model.rings
    for _index_0 = 1, #_list_1 do
      local ring = _list_1[_index_0]
      local _list_2 = {
        "inner",
        "outer"
      }
      for _index_1 = 1, #_list_2 do
        local side = _list_2[_index_1]
        local scale = ring[side]
        if scale and not scale.builtin and scale.label == label then
          ring[side] = nil
        end
      end
    end
    return true
  end
  model:reset()
  return model
end
return {
  new_model = new_model,
  normalize_angle = normalize_angle,
  DEFAULT_RING_SPECS = DEFAULT_RING_SPECS
}
