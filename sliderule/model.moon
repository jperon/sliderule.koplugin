-- model.moon -- pure state of the slide rule: rings, cursor and custom
-- scales. No KOReader dependency.
--
-- Rings are stored inside-out: index 1 is the innermost ring, matching the
-- reference's conceptual numbering (AGENTS.md: "ring 0 = innermost (D)").
-- The reference config array is outside-in, so DEFAULT_RING_SPECS is its
-- reverse: the innermost ring carries D on its outer edge (fixed), the next
-- one carries C on its inner edge (rotatable).

import new_scale, builtin_scales, trig_scales, is_finite from require "sliderule.scales"

ANGLE_UNITS = { "deg", "grad", "rad", "mil" }

DEFAULT_RING_SPECS = {
  { inner: nil, outer: "D", rotatable: false, rotation: 0 }
  { inner: "C", outer: nil, rotatable: true, rotation: 0 }
}

normalize_angle = (angle) ->
  ((angle % 360) + 360) % 360

-- Ring groups: rings sharing a non-nil group letter rotate together (the
-- reference app's `group` field, null or 'A'..'D').
GROUP_NAMES = { "A", "B", "C", "D" }

valid_group = (group) ->
  for name in *GROUP_NAMES
    return name if group == name
  nil

-- A model carries its own built-in list: the trig scales S/T/ST are swapped
-- when the angle unit changes, without touching the shared module list.
builtin_label = (label, list = builtin_scales) ->
  for s in *(list or builtin_scales)
    return true if s.label == label
  false

valid_angle_unit = (unit) ->
  for name in *ANGLE_UNITS
    return name if unit == name
  "deg"

new_model = (opts = {}) ->
  opts = opts or {}
  model = {
    rings: {}
    cursor_angle: 0
    global_rotation: 0
    custom_scales: {}
    min_tick_angle: opts.min_tick_angle or 3
    angle_unit: "deg"
    builtin_scales: {}
  }
  for s in *builtin_scales
    table.insert model.builtin_scales, s

  model.all_scales = =>
    list = {}
    for s in *model.builtin_scales
      table.insert list, s
    for s in *model.custom_scales
      table.insert list, s
    list

  model.scale_by_label = (label) =>
    for s in *model\all_scales!
      return s if s.label == label
    nil

  model.make_ring = (spec) =>
    {
      inner: spec.inner and model\scale_by_label spec.inner
      outer: spec.outer and model\scale_by_label spec.outer
      rotatable: spec.rotatable and true or false
      rotation: spec.rotation or 0
      group: valid_group spec.group
    }

  -- Swap S/T/ST for the chosen angle unit. Ring slots that pointed at the
  -- old trig scales follow by identity (their labels do not change).
  model.set_angle_unit = (unit) =>
    unit = valid_angle_unit unit
    new_trig = {}
    for s in *trig_scales unit
      new_trig[s.label] = s
    old_trig = {}
    for s in *model.builtin_scales
      old_trig[s.label] = s if new_trig[s.label]
    swapped = {}
    for s in *model.builtin_scales
      entry = new_trig[s.label] or s
      table.insert swapped, entry
    model.builtin_scales = swapped
    model.angle_unit = unit
    for ring in *model.rings
      for side in *{ "inner", "outer" }
        scale = ring[side]
        if scale and old_trig[scale.label] == scale
          ring[side] = new_trig[scale.label]
    unit

  model.reset = =>
    model.rings = {}
    for spec in *DEFAULT_RING_SPECS
      table.insert model.rings, model\make_ring spec
    model.cursor_angle = 0
    model.global_rotation = 0
    model

  -- Ring editing (reference app.coffee _addRing/_removeRing/_setRingScale/
  -- _toggleRingRotatable). Rings are inside-out, so a new ring goes at the
  -- end of the list: it is the outermost one. Returns its index.
  model.add_ring = =>
    table.insert model.rings, {
      inner: nil
      outer: nil
      rotatable: false
      rotation: 0
    }
    #model.rings

  model.remove_ring = (index) =>
    unless type(index) == "number" and model.rings[index]
      return false
    table.remove model.rings, index
    true

  -- side is "inner" or "outer"; label nil clears the slot. A label may be
  -- used by several rings at once (duplicates are allowed by design).
  model.set_ring_scale = (index, side, label) =>
    ring = model.rings[index]
    return false unless ring
    return false unless side == "inner" or side == "outer"
    if label == nil or label == ""
      ring[side] = nil
      return true
    scale = model\scale_by_label label
    return false unless scale
    ring[side] = scale
    true

  model.set_ring_rotatable = (index, rotatable) =>
    ring = model.rings[index]
    return false unless ring
    value = rotatable and true or false
    ring.rotatable = value
    -- A group is fixed or movable as a whole: the flag applies to every
    -- member (the reference app links rings by group).
    if ring.group
      for other in *model.rings
        other.rotatable = value if other.group == ring.group
    true

  -- nil or "" detaches the ring; "A".."D" attaches it (any other value is
  -- refused). Joining a group that already has a ring adopts that group's
  -- rotatable flag, so all members keep a single shared value.
  model.set_ring_group = (index, group) =>
    ring = model.rings[index]
    return false unless ring
    if group == nil or group == ""
      ring.group = nil
      return true
    name = valid_group group
    return false unless name
    for i, other in ipairs model.rings
      if i ~= index and other.group == name
        ring.rotatable = other.rotatable
        break
    ring.group = name
    true

  -- Equivalent of the reference readAtCursor: the cursor angle in each
  -- scale's own frame, then the inverse formula.
  model.read_at_cursor = =>
    results = {}
    for ring_index, ring in ipairs model.rings
      ring_rotation = ring.rotation or 0
      for side in *{ "outer", "inner" }
        scale = ring[side]
        continue unless scale
        continue if scale.error
        rel_angle = normalize_angle model.cursor_angle - ring_rotation - model.global_rotation
        value = scale\angle_to_value rel_angle
        if value and is_finite value
          table.insert results, { scale: scale, value: value, ring: ring_index, side: side }
    results

  -- Plain Lua table, ready for any future persistence backend.
  model.serialize = =>
    rings = {}
    for ring in *model.rings
      table.insert rings, {
        inner: ring.inner and ring.inner.label
        outer: ring.outer and ring.outer.label
        rotatable: ring.rotatable and true or false
        rotation: ring.rotation or 0
        group: ring.group
      }
    custom = {}
    for s in *model.custom_scales
      table.insert custom, s\to_json!
    {
      rings: rings
      cursor_angle: model.cursor_angle
      global_rotation: model.global_rotation
      custom_scales: custom
      min_tick_angle: model.min_tick_angle
      angle_unit: model.angle_unit
    }

  model.restore = (data) =>
    return model unless type(data) == "table"
    -- Restore the unit before the rings: their slots resolve scales by label.
    if data.angle_unit ~= nil
      model\set_angle_unit data.angle_unit
    model.custom_scales = {}
    -- Old backups carried a "hidden" list; visibility is gone, so it is
    -- ignored on restore (and never written back by serialize).
    if type(data.custom_scales) == "table"
      for def in *data.custom_scales
        if type(def) == "table"
          scale = new_scale def
          table.insert model.custom_scales, scale unless scale.error
    if type(data.rings) == "table" and #data.rings > 0
      model.rings = {}
      for spec in *data.rings
        if type(spec) == "table"
          table.insert model.rings, model\make_ring spec
    if type(data.cursor_angle) == "number"
      model.cursor_angle = normalize_angle data.cursor_angle
    if type(data.global_rotation) == "number"
      model.global_rotation = normalize_angle data.global_rotation
    if type(data.min_tick_angle) == "number"
      model.min_tick_angle = data.min_tick_angle
    model

  -- JSON-compatible export: plain tables only, no encoder here.
  model.export_scales = =>
    defs = {}
    for s in *model\all_scales!
      table.insert defs, s\to_json!
    defs

  -- Import decoded definitions (a Lua array of tables). Built-ins are kept,
  -- custom scales are replaced by the valid imported set. Returns the number
  -- imported and a list of {label, message} errors.
  model.import_scales = (defs) =>
    unless type(defs) == "table"
      return 0, { { label: "?", message: "expected a table of scale definitions" } }
    imported = {}
    errors = {}
    for def in *defs
      if type(def) == "table"
        scale = new_scale def
        if scale.error
          table.insert errors, { label: def.label or "?", message: scale.error }
        elseif not builtin_label scale.label, model.builtin_scales
          table.insert imported, scale
      else
        table.insert errors, { label: "?", message: "definition is not a table" }
    if #imported == 0
      return 0, errors
    model.custom_scales = imported
    -- Ring slots that pointed at a replaced or removed custom scale are
    -- re-resolved by label; slots with no remaining scale are cleared.
    for ring in *model.rings
      for side in *{ "inner", "outer" }
        scale = ring[side]
        if scale and not scale.builtin
          ring[side] = model\scale_by_label scale.label
    return #imported, errors

  model.add_custom_scale = (opts) =>
    scale = new_scale opts
    if scale.error
      return nil, scale.error
    table.insert model.custom_scales, scale
    scale, nil

  model.remove_scale = (label) =>
    kept = {}
    for s in *model.custom_scales
      table.insert kept, s unless s.label == label
    model.custom_scales = kept
    for ring in *model.rings
      for side in *{ "inner", "outer" }
        scale = ring[side]
        if scale and not scale.builtin and scale.label == label
          ring[side] = nil
    true

  model\reset!
  model

return {
  :new_model
  :normalize_angle
  :DEFAULT_RING_SPECS
}
