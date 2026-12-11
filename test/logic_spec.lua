-- logic_spec.lua -- pure-logic tests for sliderule/scales, sliderule/model
-- and sliderule/geometry. Runs under plain luajit: no KOReader, no
-- MoonScript loader, only the committed .lua modules.
package.path = "./?.lua;./?/init.lua;" .. package.path

local scales = require("sliderule.scales")
local models = require("sliderule.model")
local geometry = require("sliderule.geometry")
local raster = require("sliderule.raster")

local failures = 0
local checks = 0

local function check(name, cond, detail)
  checks = checks + 1
  if cond then
    print("OK   " .. name)
  else
    failures = failures + 1
    print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or ""))
  end
end

local function close(a, b, eps)
  eps = eps or 1e-6
  return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= eps
end

local function is_nan(v)
  return type(v) == "number" and v ~= v
end

-- ---------------------------------------------------------------------------
-- scales
-- ---------------------------------------------------------------------------
do
  local D = scales.scale_by_label("D")
  local L = scales.scale_by_label("L")
  check("scales: D(1) is 0 deg", close(D:value_to_angle(1), 0))
  check("scales: D(10) wraps to 0 deg", close(D:value_to_angle(10), 0))
  check("scales: D(sqrt 10) is 180 deg", close(D:value_to_angle(math.sqrt(10)), 180))
  check("scales: L(0.301) aligns with D(2)", close(L:value_to_angle(0.301), D:value_to_angle(2), 1))
  check("scales: D angle round-trips 3.5", close(D:angle_to_value(D:value_to_angle(3.5)), 3.5, 1e-3))
  local A = scales.scale_by_label("A")
  local roundtrip_ok = true
  for _, v in ipairs({ 1, 2.5, 10, 37, 99 }) do
    if not close(A:angle_to_value(A:value_to_angle(v)), v, 0.1) then
      roundtrip_ok = false
    end
  end
  check("scales: A round-trips several values", roundtrip_ok)

  -- invalid formulas are reported, never raised
  local bad = scales.new_scale({ formula = "this is not lua(" })
  check("scales: invalid formula records an error", bad.error ~= nil)
  check("scales: invalid formula evaluates to NaN", is_nan(bad:eval(5)))
  local escaped = scales.new_scale({ formula = "os.exit()" })
  check("scales: sandbox hides os", escaped.error ~= nil)
  local fn, err = scales.compile_formula("math.log10(x) / 2")
  check("scales: custom formula compiles", type(fn) == "function" and err == nil)
  local fn2, err2 = scales.compile_formula("not lua(")
  check("scales: compile_formula returns nil, message", fn2 == nil and type(err2) == "string")
  local custom = scales.new_scale({ formula = "math.log10(x) / 2", range = { 1, 100 } })
  check("scales: custom A-like formula maps 10 to 180", close(custom:value_to_angle(10), 180))

  -- tick generation
  local ticks = D:generate_ticks(3)
  local sorted = true
  local seen = {}
  for i, t in ipairs(ticks) do
    if i > 1 and ticks[i - 1].value > t.value then
      sorted = false
    end
    if t.level == 1 then
      seen[t.value] = true
    end
  end
  local integers = true
  for i = 1, 9 do
    if not seen[i] then
      integers = false
    end
  end
  check("scales: D ticks non-empty", #ticks > 0)
  check("scales: D ticks sorted", sorted)
  check("scales: D ticks have level-1 integers 1..9", integers)
  check("scales: larger min angle gives fewer ticks", #D:generate_ticks(10) < #D:generate_ticks(0.5))
  check("scales: reversed sqrt range still ticks", #scales.scale_by_label("sqrt"):generate_ticks(3) > 0)

  -- The upper bound is only added when its angle differs from the lower
  -- bound's: S and T gain their round angle, decade scales wrap max onto
  -- min and must not duplicate 10/100/1000.
  local function level1_at(scale, value)
    for _, t in ipairs(scale:generate_ticks(3)) do
      if t.level == 1 and close(t.value, value, 1e-9) then return t end
    end
    return nil
  end
  check("scales: D has no max tick", level1_at(D, 10) == nil)
  check("scales: A has no max tick", level1_at(scales.scale_by_label("A"), 100) == nil)
  check("scales: K has no max tick", level1_at(scales.scale_by_label("K"), 1000) == nil)
  check("scales: S has its 90 deg bound at level 1",
    level1_at(scales.scale_by_label("S"), 90) ~= nil)
  check("scales: T has its 45 deg bound at level 1",
    level1_at(scales.scale_by_label("T"), 45) ~= nil)

  -- built-ins
  local labels = {}
  for _, s in ipairs(scales.builtin_scales) do
    labels[#labels + 1] = s.label
  end
  check("scales: builtin labels", table.concat(labels, ",") == "D,C,A,B,K,L,S,T,ST,sqrt")
  local all_ok = true
  for _, s in ipairs(scales.builtin_scales) do
    if s.error then
      all_ok = false
    end
  end
  check("scales: every builtin compiles", all_ok)
  check("scales: S keeps decades=1", scales.scale_by_label("S").decades == 1)
end

-- ---------------------------------------------------------------------------
-- angle units
-- ---------------------------------------------------------------------------
do
  local D = scales.scale_by_label("D")
  local function trig(unit, label)
    for _, s in ipairs(scales.trig_scales(unit)) do
      if s.label == label then return s end
    end
  end
  local S_deg, S_grad, S_rad = trig("deg", "S"), trig("grad", "S"), trig("rad", "S")
  local d5 = D:value_to_angle(5)
  -- S's lower bound is 5.7 deg, not exactly arcsin(0.1), so S(30) sits about
  -- one degree away from D(5): same position to within a degree in each unit.
  check("angle units: S(30 deg) aligns with D(5)", close(S_deg:value_to_angle(30), d5, 1.5))
  check("angle units: S(100/3 gon) aligns with D(5)", close(S_grad:value_to_angle(100 / 3), d5, 1.5))
  check("angle units: S(pi/6 rad) aligns with D(5)", close(S_rad:value_to_angle(math.pi / 6), d5, 1.5))

  -- Radian labels are fractions of π, including the upper bound π/2 kept
  -- as a priority tick.
  local labels = {}
  local pi_half = nil
  for _, t in ipairs(S_rad:generate_ticks(0.5)) do
    labels[scales.format_tick_label(t.value, S_rad, t.deg_value)] = true
    if math.abs(t.deg_value - 90) < 1e-6 then pi_half = t end
  end
  check("angle units: S rad labels are π fractions",
    labels["π/6"] and labels["π/4"] and labels["π/2"] and
      scales.format_tick_label(90 * math.pi / 180, S_rad, 90) == "π/2")
  check("angle units: S rad keeps π/2 at level 1", pi_half ~= nil and pi_half.level == 1)
  local T_rad = trig("rad", "T")
  local pi_quarter = nil
  for _, t in ipairs(T_rad:generate_ticks(0.5)) do
    if math.abs(t.deg_value - 45) < 1e-6 then pi_quarter = t end
  end
  check("angle units: T rad keeps π/4 at level 1",
    pi_quarter ~= nil and pi_quarter.level == 1 and
      scales.format_tick_label(pi_quarter.value, T_rad, pi_quarter.deg_value) == "π/4")

  local no_degree_sign = true
  for _, t in ipairs(S_deg:generate_ticks(3)) do
    if scales.format_tick_label(t.value, S_deg):find("°", 1, true) then
      no_degree_sign = false
    end
  end
  check("angle units: trig labels carry no degree sign", no_degree_sign)

  -- Millièmes (mil OTAN, 6400 par tour) : 90 deg = 1600, 45 deg = 800.
  local S_mil, T_mil = trig("mil", "S"), trig("mil", "T")
  check("angle units: S mil range is [5.7*160/9, 1600]",
    close(S_mil.range[1], 5.7 * 160 / 9) and S_mil.range[2] == 1600,
    S_mil.range[1] .. "," .. S_mil.range[2])
  check("angle units: T mil range ends at 800", T_mil.range[2] == 800, T_mil.range[2])
  local function level1_at(scale, value)
    for _, t in ipairs(scale:generate_ticks(0.5)) do
      if close(t.value, value) and t.level == 1 then return t end
    end
  end
  check("angle units: S mil keeps 1600 at level 1", level1_at(S_mil, 1600) ~= nil)
  check("angle units: T mil keeps 800 at level 1", level1_at(T_mil, 800) ~= nil)
  local d1 = D:value_to_angle(1)
  check("angle units: S mil(1600) aligns with D(1)",
    close(S_mil:value_to_angle(1600), d1, 1.5))
  check("angle units: S mil(1600) matches S deg(90)",
    close(S_mil:value_to_angle(1600), S_deg:value_to_angle(90)))

  -- The "Mils" option label, translated through sliderule_i18n.
  package.loaded.gettext = setmetatable({ current_lang = "fr" }, {
    __call = function(_, msgid) return msgid end,
  })
  local i18n = require("sliderule_i18n")
  check("angle units: Mils is translated to French", i18n._("Mils") == "Millièmes", i18n._("Mils"))
  package.loaded.gettext.current_lang = "C"
  check("angle units: Mils stays English outside French", i18n._("Mils") == "Mils", i18n._("Mils"))
  package.loaded.gettext.current_lang = "fr"

  -- angle_unit survives serialize/restore, and ring slots follow the swap.
  local m = models.new_model()
  m:add_ring()
  m:set_ring_scale(3, "outer", "S")
  m:set_angle_unit("rad")
  local data = m:serialize()
  local m2 = models.new_model():restore(data)
  check("angle units: serialize keeps the unit", data.angle_unit == "rad")
  check("angle units: restore keeps the unit and the ring scale",
    m2.angle_unit == "rad" and m2.rings[3].outer ~= nil and
      m2.rings[3].outer.angle_unit == "rad" and
      m2:scale_by_label("S").angle_unit == "rad")

  -- The model accepts "mil" and serializes it like the other units.
  local mm = models.new_model()
  mm:add_ring()
  mm:set_ring_scale(3, "outer", "S")
  mm:set_angle_unit("mil")
  local mil_data = mm:serialize()
  local mm2 = models.new_model():restore(mil_data)
  check("angle units: model accepts and serializes mil",
    mil_data.angle_unit == "mil" and mm2.angle_unit == "mil" and
      mm2:scale_by_label("S").angle_unit == "mil")
end

-- ---------------------------------------------------------------------------
-- model
-- ---------------------------------------------------------------------------
do
  local m = models.new_model()
  local by_label = {}
  for _, r in ipairs(m:read_at_cursor()) do
    by_label[r.scale.label] = r.value
  end
  check("model: default rings read C=1", close(by_label.C, 1, 1e-3))
  check("model: default rings read D=1", close(by_label.D, 1, 1e-3))

  -- Align C(1) with D(2), put the cursor on C(3): D reads 6.
  local D = scales.scale_by_label("D")
  local C = scales.scale_by_label("C")
  m.rings[2].rotation = D:value_to_angle(2) - C:value_to_angle(1)
  m.cursor_angle = D:value_to_angle(6)
  local values = {}
  for _, r in ipairs(m:read_at_cursor()) do
    values[r.scale.label] = r.value
  end
  check("model: C reads 3 under cursor", close(values.C, 3, 1e-2), values.C)
  check("model: D reads 6 (2x3)", close(values.D, 6, 1e-2), values.D)

  -- Legacy backups: the old "hidden" list no longer hides a scale.
  local m_hidden = models.new_model():restore({ hidden = { "C" } })
  local found_c = false
  for _, r in ipairs(m_hidden:read_at_cursor()) do
    if r.scale.label == "C" then
      found_c = true
    end
  end
  check("model: restore ignores hidden", found_c)

  -- serialization round-trip
  m.cursor_angle = 123
  m.global_rotation = 45
  local added = m:add_custom_scale({ label = "X", formula = "x", range = { 0, 5 }, color = "#abc" })
  check("model: custom scale added", added ~= nil)
  local data = m:serialize()
  check("model: serialize has no hidden list", data.hidden == nil)
  local m2 = models.new_model():restore(data)
  check("model: cursor survives serialization", close(m2.cursor_angle, 123))
  check("model: global rotation survives serialization", close(m2.global_rotation, 45))
  check("model: ring rotation survives serialization", close(m2.rings[2].rotation, m.rings[2].rotation))
  check("model: custom scale survives serialization", m2:scale_by_label("X") ~= nil)
  local read1 = m:read_at_cursor()
  local read2 = m2:read_at_cursor()
  local reads_match = #read1 == #read2
  if reads_match then
    for i = 1, #read1 do
      if read1[i].scale.label ~= read2[i].scale.label or not close(read1[i].value, read2[i].value, 1e-6) then
        reads_match = false
      end
    end
  end
  check("model: reads identical after restore", reads_match)

  -- import/export (plain tables, no JSON encoder)
  local defs = m:export_scales()
  local m3 = models.new_model()
  local count, errs = m3:import_scales(defs)
  check("model: import accepts exported definitions", count == 1 and #errs == 0, count)
  check("model: imported custom scale exists", m3:scale_by_label("X") ~= nil)
  local count2, errs2 = m3:import_scales({ { label = "bad", formula = "not lua(" } })
  check("model: import reports invalid definitions", count2 == 0 and #errs2 == 1)

  -- reset
  m:reset()
  check("model: reset restores cursor", m.cursor_angle == 0)
  check("model: reset restores default rings", #m.rings == 2)
end

-- ---------------------------------------------------------------------------
-- model: dense serialize/restore round-trip
-- ---------------------------------------------------------------------------
do
  local function deep_equal(a, b, path)
    if type(a) ~= type(b) then return false, path end
    if type(a) ~= "table" then
      if a ~= b then return false, path end
      return true
    end
    for k, v in pairs(a) do
      local ok, where = deep_equal(v, b[k], path .. "." .. tostring(k))
      if not ok then return false, where end
    end
    for k in pairs(b) do
      if a[k] == nil then return false, path .. "." .. tostring(k) end
    end
    return true
  end

  -- One model exercising most serialized fields at once: radian trig scales,
  -- rotated rings, a group, a custom scale and every angle. Its serialized
  -- form must come back identical from a fresh model.
  local m = models.new_model()
  m:add_ring()
  m:set_angle_unit("rad")
  m:set_ring_scale(3, "outer", "S")
  m:set_ring_group(2, "C")
  m.rings[2].rotation = 137.5
  m.rings[1].rotation = -42
  m.cursor_angle = 271
  m.global_rotation = 19
  m.min_tick_angle = 2.5
  local added = m:add_custom_scale({
    label = "RT", formula = "math.log10(x) / 2", range = { 1, 100 }, decades = 2,
    color = "#123456",
  })
  local data = m:serialize()
  local again = models.new_model():restore(data):serialize()
  local same, where = deep_equal(data, again, "root")
  check("model: dense serialize/restore round-trip", added ~= nil
    and data.angle_unit == "rad" and same, where)
end

-- ---------------------------------------------------------------------------
-- model: ring editing (add/remove, scale slots, duplicates, persistence)
-- ---------------------------------------------------------------------------
do
  local m = models.new_model()
  check("rings: two defaults, inside-out", #m.rings == 2
    and m.rings[1].outer.label == "D" and m.rings[2].inner.label == "C")

  -- add_ring appends an empty, fixed ring: the outermost one
  local index = m:add_ring()
  check("rings: add returns the new index", index == 3, index)
  check("rings: added ring is outermost and empty", #m.rings == 3
    and m.rings[3].inner == nil and m.rings[3].outer == nil and m.rings[3].rotatable == false)

  -- scale slots: both sides, clearing, and refusals
  check("rings: set inner scale", m:set_ring_scale(3, "inner", "K") == true
    and m.rings[3].inner.label == "K")
  check("rings: set outer scale", m:set_ring_scale(3, "outer", "A") == true
    and m.rings[3].outer.label == "A")
  check("rings: clear a slot with nil", m:set_ring_scale(3, "outer", nil) == true
    and m.rings[3].outer == nil)
  check("rings: unknown label is refused", m:set_ring_scale(3, "outer", "nope") == false
    and m.rings[3].outer == nil)
  check("rings: bad side is refused", m:set_ring_scale(3, "middle", "C") == false)
  check("rings: bad index is refused", m:set_ring_scale(9, "inner", "C") == false)

  -- rotatable flag
  check("rings: movable", m:set_ring_rotatable(3, true) == true and m.rings[3].rotatable == true)
  check("rings: fixed again", m:set_ring_rotatable(3, false) == true and m.rings[3].rotatable == false)
  check("rings: bad index for movable", m:set_ring_rotatable(9, true) == false)

  -- the same scale may sit on several rings: C on ring 2 (default) and ring 3
  m:set_ring_scale(3, "inner", "C")
  local c_rings = 0
  for _, r in ipairs(m.rings) do
    if r.inner and r.inner.label == "C" then c_rings = c_rings + 1 end
  end
  check("rings: duplicate C on two rings", c_rings == 2, c_rings)
  local c_reads = 0
  for _, r in ipairs(m:read_at_cursor()) do
    if r.scale.label == "C" then c_reads = c_reads + 1 end
  end
  check("rings: duplicate C is read twice", c_reads == 2, c_reads)

  -- serialize/restore keeps the duplicates
  local data = m:serialize()
  check("rings: serialize keeps 3 rings", #data.rings == 3, #data.rings)
  local m2 = models.new_model():restore(data)
  check("rings: restore keeps 3 rings", #m2.rings == 3, #m2.rings)
  check("rings: restore keeps duplicate C",
    m2.rings[2].inner and m2.rings[2].inner.label == "C"
    and m2.rings[3].inner and m2.rings[3].inner.label == "C")

  -- remove_ring removes the middle one and shifts the outer ones
  check("rings: remove middle", m:remove_ring(2) == true and #m.rings == 2)
  check("rings: outer ring shifted to index 2", m.rings[2].inner ~= nil
    and m.rings[2].inner.label == "C")
  check("rings: bad remove is refused", m:remove_ring(9) == false and #m.rings == 2)

  -- remove_scale clears the ring slots that used the removed custom scale
  local custom = m:add_custom_scale({ label = "ZZ", formula = "x", range = { 0, 5 } })
  check("rings: custom scale added", custom ~= nil)
  m:set_ring_scale(1, "inner", "ZZ")
  m:remove_scale("ZZ")
  check("rings: removing a custom scale clears its ring slots", m.rings[1].inner == nil)
end

-- ---------------------------------------------------------------------------
-- model: ring groups (linked rings)
-- ---------------------------------------------------------------------------
do
  local m = models.new_model()
  local index = m:add_ring()
  check("groups: rings start ungrouped", m.rings[index].group == nil)

  check("groups: ring joins a group",
    m:set_ring_group(index, "A") == true and m.rings[index].group == "A")
  check("groups: invalid group is refused",
    m:set_ring_group(index, "E") == false and m.rings[index].group == "A")
  check("groups: bad index is refused", m:set_ring_group(9, "A") == false)
  check("groups: empty string detaches",
    m:set_ring_group(index, "") == true and m.rings[index].group == nil)
  check("groups: nil detaches",
    m:set_ring_group(index, nil) == true and m.rings[index].group == nil)

  -- A ring joining an existing group adopts that group's rotatable flag.
  m:set_ring_group(3, "B")
  m:set_ring_rotatable(3, true)
  local fourth = m:add_ring()
  check("groups: new ring is fixed", m.rings[fourth].rotatable == false)
  check("groups: joining adopts the group rotatable",
    m:set_ring_group(fourth, "B") == true and m.rings[fourth].rotatable == true)

  -- set_ring_rotatable applies to every member of the group.
  m:set_ring_rotatable(fourth, false)
  check("groups: rotatable is propagated to the whole group",
    m.rings[3].rotatable == false and m.rings[4].rotatable == false)
  check("groups: non-members keep their own flag", m.rings[2].rotatable == true)
  m:set_ring_rotatable(3, true)
  check("groups: a change from any member reaches the group",
    m.rings[3].rotatable == true and m.rings[4].rotatable == true)

  -- serialize/restore keeps the group, and unknown stored groups are dropped.
  m:set_ring_group(1, "D")
  local data = m:serialize()
  check("groups: serialize keeps the group",
    data.rings[1].group == "D" and data.rings[3].group == "B" and data.rings[2].group == nil)
  local m2 = models.new_model():restore(data)
  check("groups: restore keeps groups",
    m2.rings[1].group == "D" and m2.rings[3].group == "B" and m2.rings[2].group == nil)
  check("groups: restore keeps the shared rotatable",
    m2.rings[3].rotatable == true and m2.rings[4].rotatable == true)
  data.rings[1].group = "Z"
  local m3 = models.new_model():restore(data)
  check("groups: restore drops an unknown group", m3.rings[1].group == nil)
end

-- ---------------------------------------------------------------------------
-- raster
-- ---------------------------------------------------------------------------
do
  -- horizontal: one merged run, thickness 1
  local h = raster.raster_segment(10, 10, 30, 10, 1)
  check("raster: horizontal is a single run", #h == 1, #h)
  check("raster: horizontal bounds", h[1].x == 10 and h[1].y == 10 and h[1].w == 21 and h[1].h == 1)
  -- thickness is centered, so w=3 grows by one pixel on each side
  local h3 = raster.raster_segment(10, 10, 30, 10, 3)
  check("raster: thick horizontal centered",
    #h3 == 1 and h3[1].x == 9 and h3[1].y == 9 and h3[1].w == 23 and h3[1].h == 3)
  -- direction does not change the covered pixels
  local hr = raster.raster_segment(30, 10, 10, 10, 1)
  check("raster: reversed horizontal same run", #hr == 1 and hr[1].x == 10 and hr[1].w == 21)

  -- vertical: runs are grouped by column
  local v = raster.raster_segment(10, 10, 10, 30, 1)
  check("raster: vertical is a single run", #v == 1, #v)
  check("raster: vertical bounds", v[1].x == 10 and v[1].y == 10 and v[1].w == 1 and v[1].h == 21)
  local v2 = raster.raster_segment(10, 10, 10, 30, 2)
  check("raster: thick vertical", #v2 == 1 and v2[1].x == 10 and v2[1].y == 10
    and v2[1].w == 2 and v2[1].h == 22)

  -- 45-degree diagonal: one rect per step, all 1x1, on the line
  local d = raster.raster_segment(0, 0, 10, 10, 1)
  check("raster: diagonal has one rect per step", #d == 11, #d)
  local diagonal_ok = true
  for i, r in ipairs(d) do
    if r.w ~= 1 or r.h ~= 1 or r.x ~= i - 1 or r.y ~= i - 1 then
      diagonal_ok = false
    end
  end
  check("raster: diagonal rects follow the line", diagonal_ok)
  -- thick diagonal: every rect is w x w and the union brackets the line
  local d3 = raster.raster_segment(0, 0, 10, 10, 3)
  local d3_min, d3_max = 1e9, -1e9
  for _, r in ipairs(d3) do
    d3_min = math.min(d3_min, r.x)
    d3_max = math.max(d3_max, r.x + r.w - 1)
  end
  check("raster: thick diagonal spans the line", #d3 == 11 and d3_min == -1 and d3_max == 11,
    ("%d rects, [%s..%s]"):format(#d3, d3_min, d3_max))

  -- shallow line: runs of one or two pixels, union still covers exactly the
  -- 11 Bresenham points
  local shallow = raster.raster_segment(0, 0, 10, 5, 1)
  local area, min_x, max_x, min_y, max_y = 0, 1e9, -1e9, 1e9, -1e9
  for _, r in ipairs(shallow) do
    area = area + r.w * r.h
    min_x = math.min(min_x, r.x)
    max_x = math.max(max_x, r.x + r.w - 1)
    min_y = math.min(min_y, r.y)
    max_y = math.max(max_y, r.y + r.h - 1)
  end
  check("raster: shallow line keeps 11 pixels", area == 11, area)
  check("raster: shallow line stays in bounds",
    min_x == 0 and max_x == 10 and min_y == 0 and max_y == 5,
    ("[%s..%s]x[%s..%s]"):format(min_x, max_x, min_y, max_y))
  check("raster: shallow line merged into runs", #shallow == 6, #shallow)

  -- degenerate segment: a single point is a w x w square
  local p = raster.raster_segment(5, 5, 5, 5, 2)
  check("raster: single point", #p == 1 and p[1].x == 5 and p[1].y == 5 and p[1].w == 2 and p[1].h == 2)

  -- circles: height-1 rows, disjoint rectangles
  local function rows_disjoint(list)
    local rows = {}
    for _, r in ipairs(list) do
      if r.h ~= 1 or r.w < 1 then
        return false, "bad rect"
      end
      rows[r.y] = rows[r.y] or {}
      for _, q in ipairs(rows[r.y]) do
        if r.x <= q.x + q.w - 1 and q.x <= r.x + r.w - 1 then
          return false, "overlap at row " .. r.y
        end
      end
      rows[r.y][#rows[r.y] + 1] = r
    end
    return true
  end

  local disc = raster.raster_disc(100, 100, 50)
  local area = 0
  for _, r in ipairs(disc) do
    area = area + r.w * r.h
  end
  local target = math.pi * 50 * 50
  check("raster: disc area within 2% of pi r^2",
    math.abs(area - target) <= 0.02 * target, area)
  check("raster: disc is one height-1 rect per row", #disc == 101 and rows_disjoint(disc), #disc)

  local ann = raster.raster_annulus(100, 100, 60, 40)
  local hole_empty, inside_outer = true, true
  for _, r in ipairs(ann) do
    for x = r.x, r.x + r.w - 1 do
      local dx, dy = x - 100, r.y - 100
      local d2 = dx * dx + dy * dy
      if d2 < 40 * 40 then hole_empty = false end
      if d2 > 60 * 60 then inside_outer = false end
    end
  end
  check("raster: annulus leaves the hole empty", hole_empty)
  check("raster: annulus stays inside the outer circle", inside_outer)
  check("raster: annulus rects are height-1 and disjoint", rows_disjoint(ann))
  local per_row = {}
  for _, r in ipairs(ann) do
    per_row[r.y] = (per_row[r.y] or 0) + 1
  end
  check("raster: annulus splits rows crossing the hole",
    per_row[100] == 2 and per_row[100 - 55] == 1)
end

-- ---------------------------------------------------------------------------
-- geometry
-- ---------------------------------------------------------------------------
do
  local m = models.new_model()
  local layout = geometry.new_layout({ width = 400, height = 400, rings = m.rings })
  local r1 = layout:ring_radii(1)
  local r2 = layout:ring_radii(2)
  check("geometry: innermost ring is smaller", r1.outer < r2.outer and r1.inner < r2.inner)
  check("geometry: adjacent rings touch", close(r1.outer, r2.inner))
  check("geometry: center hits no ring", layout:hit_test(200, 200) == nil)
  local mid2 = (r2.inner + r2.outer) / 2
  check("geometry: ring 2 hit at its mid radius", layout:hit_test(200, 200 - mid2) == 2)
  check("geometry: angle at top is 0", close(layout:angle_of(200, 100), 0))
  check("geometry: angle at right is 90", close(layout:angle_of(300, 200), 90))

  -- drag on the rotatable ring
  local ev = layout:down(200, 200 - mid2)
  check("geometry: down on rotatable ring claims it", ev ~= nil and ev.type == "ring" and ev.index == 2)
  local ev2 = layout:move(300, 200)
  check("geometry: move rotates the ring", ev2 ~= nil and ev2.type == "ring" and ev2.rotation > 0, ev2 and ev2.rotation)
  layout:up()
  check("geometry: up clears the drag", layout.dragging == nil)

  -- Linked rings: members of one group rotate by the same delta.
  local gm = models.new_model()
  local third = gm:add_ring()
  gm:set_ring_group(2, "A")
  gm:set_ring_group(third, "A")
  gm:set_ring_rotatable(2, true)
  gm.rings[third].rotation = 30
  local gl = geometry.new_layout({ width = 400, height = 400, rings = gm.rings })
  local gr2 = gl:ring_radii(2)
  local gmid2 = (gr2.inner + gr2.outer) / 2
  local gev = gl:down(200, 200 - gmid2)
  check("geometry: group drag starts on the grabbed ring",
    gev ~= nil and gev.type == "ring" and gev.index == 2)
  check("geometry: group drag records every member start",
    gl.dragging ~= nil and gl.dragging.start_rotations[2] == 0
    and gl.dragging.start_rotations[third] == 30,
    gl.dragging and ("%s/%s"):format(tostring(gl.dragging.start_rotations[2]),
      tostring(gl.dragging.start_rotations[third])))
  local gev2 = gl:move(300, 200) -- delta = 90 degrees
  check("geometry: group members rotate by the same delta",
    close(gm.rings[2].rotation, 90) and close(gm.rings[third].rotation, 120),
    ("%s/%s"):format(gm.rings[2].rotation, gm.rings[third].rotation))
  check("geometry: ring outside the group does not move", close(gm.rings[1].rotation, 0))
  check("geometry: group drag returns the grabbed ring",
    gev2 ~= nil and gev2.type == "ring" and gev2.index == 2 and close(gev2.rotation, 90))
  gl:up()

  -- a fixed ring is not draggable: only the empty hub rotates every ring
  local mid1 = (r1.inner + r1.outer) / 2
  local ev3 = layout:down(200, 200 - mid1)
  check("geometry: fixed ring drags the cursor", ev3 ~= nil and ev3.type == "cursor")
  layout:up()
  local ev4 = layout:down(200, 201)
  check("geometry: hub drags globally", ev4 ~= nil and ev4.type == "global")
  layout:up()
  local ev5 = layout:down(200, 5)
  check("geometry: outside drags the cursor", ev5 ~= nil and ev5.type == "cursor")
  layout:up()

  -- drawing primitives
  local prims = layout:primitives()
  local kinds = {}
  local shaped = true
  for _, p in ipairs(prims) do
    kinds[p.kind] = true
    if p.kind == "line" then
      shaped = shaped and p.x1 ~= nil and p.y1 ~= nil and p.x2 ~= nil and p.y2 ~= nil and p.w ~= nil and p.color ~= nil
    elseif p.kind == "text" then
      shaped = shaped and p.x ~= nil and p.y ~= nil and p.text ~= nil and p.size ~= nil and p.angle ~= nil and p.color ~= nil
    elseif p.kind == "circle" then
      shaped = shaped and p.cx ~= nil and p.cy ~= nil and p.r ~= nil and p.w ~= nil and p.color ~= nil
    else
      shaped = false
    end
  end
  check("geometry: primitives produced", #prims > 0)
  check("geometry: primitives have the documented shape", shaped)
  check("geometry: lines, texts and circles are all emitted", kinds.line and kinds.text and kinds.circle)

  -- Light preview used while dragging: it contains every line and every text
  -- of the full render at the same coordinates; only the wide fills
  -- (background disc, ring shading) are left out.
  local light_layout = geometry.new_layout({ width = 1072, height = 1448, rings = models.new_model().rings })
  local full_preview = light_layout:primitives()
  local light_preview = light_layout:primitives({ light = true })
  local function prim_key(p)
    if p.kind == "line" then
      return ("line|%.17g|%.17g|%.17g|%.17g|%.17g|%s"):format(
        p.x1, p.y1, p.x2, p.y2, p.w, tostring(p.color))
    end
    return ("text|%s|%.17g|%.17g|%.17g|%.17g|%s"):format(
      p.text, p.x, p.y, p.size, p.angle, tostring(p.color))
  end
  local function keys_of(list, kind)
    local out = {}
    for _, p in ipairs(list) do
      if p.kind == kind then
        out[#out + 1] = prim_key(p)
      end
    end
    table.sort(out)
    return out
  end
  local full_lines = keys_of(full_preview, "line")
  local light_lines = keys_of(light_preview, "line")
  check("geometry: light preview keeps every line, same coordinates",
    #light_lines > 0 and table.concat(light_lines, "\n") == table.concat(full_lines, "\n"),
    ("light %d lines, full %d lines"):format(#light_lines, #full_lines))
  local full_texts = keys_of(full_preview, "text")
  local light_texts = keys_of(light_preview, "text")
  check("geometry: light preview keeps every text, same coordinates",
    #light_texts > 0 and table.concat(light_texts, "\n") == table.concat(full_texts, "\n"),
    ("light %d texts, full %d texts"):format(#light_texts, #full_texts))
  check("geometry: light preview still drops the wide fills",
    #light_preview < #full_preview,
    ("light %d, full %d"):format(#light_preview, #full_preview))
  local function has_cursor(list)
    for _, p in ipairs(list) do
      if p.color == geometry.colors.cursor then return true end
    end
    return false
  end
  check("geometry: light preview keeps the cursor", has_cursor(light_preview))
  check("geometry: full preview keeps the cursor", has_cursor(full_preview))

  -- Reference layout: ringWidth = outerRadius / (nCircles * 1.5 + 1), the
  -- remainder of the disc being the central hub (kept empty for the
  -- global-rotation drag).
  check("geometry: reference ring width",
    close(layout.ring_width, layout.outer_radius / (#m.rings * 1.5 + 1)),
    ("ring width %s, radius %s"):format(layout.ring_width, layout.outer_radius))
  check("geometry: central hub is kept", r1.inner > layout.ring_width,
    ("ring 1 inner %s, ring width %s"):format(r1.inner, layout.ring_width))
  local banded = geometry.new_layout({ width = 400, height = 400, bottom_inset = 80, rings = m.rings })
  check("geometry: readout band shrinks the circular area",
    close(banded.cy, 160) and banded.outer_radius <= 160 - 8,
    ("cy %s radius %s"):format(banded.cy, banded.outer_radius))

  -- Tick length is proportional to the ring thickness: major > medium >
  -- minor, and even the minor ones stay visible (reference cap: 20 px).
  local longest = {}
  for _, p in ipairs(prims) do
    if p.kind == "line" then
      local len = math.sqrt((p.x2 - p.x1) ^ 2 + (p.y2 - p.y1) ^ 2)
      local key = tostring(p.w)
      longest[key] = math.max(longest[key] or 0, len)
    end
  end
  -- Tick stroke widths are the level widths times TICK_WIDTH_SCALE (1.6,
  -- declared in geometry.moon); multiply here the same way to key the groups.
  local major, medium, minor = longest[tostring(2.5 * 1.6)] or 0,
    longest[tostring(1.2 * 1.6)] or 0, longest[tostring(0.8 * 1.6)] or 0
  check("geometry: circular ticks scale with the ring",
    major > medium and medium > minor and minor >= 8 - 1e-6,
    ("major %s medium %s minor %s"):format(major, medium, minor))
  check("geometry: circular ticks are capped at 20 px", major <= 20 + 1e-6, major)

  -- Each scale's graduations stay inside its own ring and grow toward the
  -- ring interior from their baseline: a scale on the outer edge points
  -- inward (radius decreases), one on the inner edge points outward
  -- (reference _drawScale, tickDir).
  local function radius_at(l, x, y)
    return math.sqrt((x - l.cx) ^ 2 + (y - l.cy) ^ 2)
  end
  local function tick_lines(l)
    local out = {}
    for _, p in ipairs(l:primitives()) do
      if p.kind == "line" and p.color ~= geometry.colors.cursor then
        out[#out + 1] = p
      end
    end
    return out
  end
  local function one_side_layout(side)
    local ring = { rotatable = false, rotation = 0 }
    ring[side] = scales.scale_by_label("D")
    return geometry.new_layout({ width = 1072, height = 1448, rings = { ring } })
  end
  for _, side in ipairs({ "outer", "inner" }) do
    local l = one_side_layout(side)
    local rr = l:ring_radii(1)
    local ok, detail = true, ""
    for _, p in ipairs(tick_lines(l)) do
      local r1 = radius_at(l, p.x1, p.y1)
      local r2 = radius_at(l, p.x2, p.y2)
      local inside = r1 >= rr.inner - 0.5 and r1 <= rr.outer + 0.5
        and r2 >= rr.inner - 0.5 and r2 <= rr.outer + 0.5
      local direction = (side == "outer" and r2 < r1) or (side == "inner" and r2 > r1)
      if not (inside and direction) then
        ok = false
        detail = ("%s: %s -> %s (ring %s..%s)"):format(side, r1, r2, rr.inner, rr.outer)
      end
    end
    check(("geometry: %s-edge ticks stay in the ring and grow into it"):format(side),
      ok, detail)
  end

  -- No two text primitives of the same ring may overlap. Text is centered on
  -- its anchor and never rotated by the painter, so an axis-aligned box of
  -- #text * size * 0.6 by size is a fair approximation.
  local function text_overlap(l)
    local boxes = {}
    for _, p in ipairs(l:primitives()) do
      if p.kind == "text" then
        local half_w = #p.text * p.size * 0.6 / 2
        local half_h = p.size / 2
        local r = radius_at(l, p.x, p.y)
        local ring = 0
        for i = 1, #l.rings do
          local rr = l:ring_radii(i)
          if r >= rr.inner - 1 and r <= rr.outer + 1 then
            ring = i
            break
          end
        end
        boxes[#boxes + 1] = {
          ring = ring,
          x0 = p.x - half_w, x1 = p.x + half_w,
          y0 = p.y - half_h, y1 = p.y + half_h,
          text = p.text,
        }
      end
    end
    for i = 1, #boxes do
      for j = i + 1, #boxes do
        local a, b = boxes[i], boxes[j]
        if a.ring == b.ring then
          local ox = math.min(a.x1, b.x1) - math.max(a.x0, b.x0)
          local oy = math.min(a.y1, b.y1) - math.max(a.y0, b.y0)
          if ox > 1 and oy > 1 then
            return ("ring %d: %q overlaps %q"):format(a.ring, a.text, b.text)
          end
        end
      end
    end
    return nil
  end
  local overlap = text_overlap(geometry.new_layout({
    width = 1072, height = 1448, bottom_inset = 40, rings = models.new_model().rings,
  }))
  check("geometry: texts of one ring never overlap", overlap == nil, overlap)
  -- Same with both scales sharing one ring (the tightest case: half budget).
  local dense_ring = {
    outer = scales.scale_by_label("D"),
    inner = scales.scale_by_label("C"),
    rotatable = true,
    rotation = 37,
  }
  local dense_overlap = text_overlap(geometry.new_layout({
    width = 1072, height = 1448, rings = { dense_ring },
  }))
  check("geometry: two scales on one ring keep their texts apart",
    dense_overlap == nil, dense_overlap)

  -- flat mode
  local flat = geometry.new_layout({ width = 400, height = 400, mode = "flat", rings = m.rings })
  local b1 = flat:band_y_range(1)
  local b2 = flat:band_y_range(2)
  check("geometry flat: bands stack", close(b2.bottom, b1.top))
  check("geometry flat: innermost ring is the bottom band", b1.top > b2.top,
    ("band 1 top %s, band 2 top %s"):format(b1.top, b2.top))
  check("geometry flat: bands are centered",
    close(b2.top, 400 - b1.bottom) and close(b2.top + (b1.bottom - b2.top) / 2, 200),
    ("top %s bottom %s"):format(b2.top, b1.bottom))
  check("geometry flat: band height follows the reference ratio",
    close(b1.bottom - b1.top, 400 / (#m.rings * 1.5 + 1)))
  local tall = geometry.new_layout({ width = 400, height = 2000, mode = "flat", rings = m.rings })
  local t1 = tall:band_y_range(1)
  local t2 = tall:band_y_range(2)
  check("geometry flat: band height is capped at 110", close(t1.bottom - t1.top, 110))
  check("geometry flat: tall screen keeps the stack centered",
    close(t2.top, (2000 - (t1.bottom - t2.top)) / 2))
  local inset = geometry.new_layout({
    width = 400, height = 440, bottom_inset = 40, mode = "flat", rings = m.rings,
  })
  local i1 = inset:band_y_range(1)
  local i2 = inset:band_y_range(2)
  check("geometry flat: stack is centered above the readout band",
    close(i2.top, (400 - (i1.bottom - i2.top)) / 2))
  local scaled = geometry.new_layout({
    width = 400, height = 2000, mode = "flat", rings = m.rings, band_height_cap = 300,
  })
  check("geometry flat: caller can scale the cap",
    close(scaled:band_y_range(1).bottom - scaled:band_y_range(1).top, 300))
  local fev = flat:down(100, (b2.top + b2.bottom) / 2)
  check("geometry flat: down in rotatable band", fev ~= nil and fev.type == "ring" and fev.index == 2)
  local fev2 = flat:move(150, (b2.top + b2.bottom) / 2)
  check("geometry flat: move rotates the band", fev2 ~= nil and fev2.rotation > 0)
  flat:up()

  -- Linked bands: same group deltas in flat mode.
  local gfm = models.new_model()
  local fthird = gfm:add_ring()
  gfm:set_ring_group(2, "A")
  gfm:set_ring_group(fthird, "A")
  gfm:set_ring_rotatable(2, true)
  gfm.rings[fthird].rotation = 45
  local gfl = geometry.new_layout({ width = 400, height = 400, mode = "flat", rings = gfm.rings })
  local fb2 = gfl:band_y_range(2)
  local fby = (fb2.top + fb2.bottom) / 2
  local fdown = gfl:down(100, fby)
  check("geometry flat: group drag starts on the grabbed band",
    fdown ~= nil and fdown.type == "ring" and fdown.index == 2)
  check("geometry flat: group drag records every member start",
    gfl.dragging ~= nil and gfl.dragging.start_rotations[2] == 0
    and gfl.dragging.start_rotations[fthird] == 45)
  local fmove = gfl:move(100 + gfl.band_width / 4, fby) -- delta = 90 degrees
  check("geometry flat: group members rotate by the same delta",
    close(gfm.rings[2].rotation, 90) and close(gfm.rings[fthird].rotation, 135),
    ("%s/%s"):format(gfm.rings[2].rotation, gfm.rings[fthird].rotation))
  check("geometry flat: ring outside the group does not move", close(gfm.rings[1].rotation, 0))
  check("geometry flat: group drag returns the grabbed band",
    fmove ~= nil and fmove.type == "ring" and fmove.index == 2 and close(fmove.rotation, 90))
  gfl:up()

  local flat_prims = flat:primitives()
  check("geometry flat: primitives produced", #flat_prims > 0)

  -- Flat mode has no wide fills, so the light preview is the full render:
  -- every line and text, same coordinates.
  local flat_light = flat:primitives({ light = true })
  local flat_full_lines = keys_of(flat_prims, "line")
  local flat_light_lines = keys_of(flat_light, "line")
  check("geometry flat: light preview keeps every line, same coordinates",
    #flat_light_lines > 0 and table.concat(flat_light_lines, "\n") == table.concat(flat_full_lines, "\n"),
    ("light %d lines, full %d lines"):format(#flat_light_lines, #flat_full_lines))
  local flat_texts = keys_of(flat_prims, "text")
  local flat_light_texts = keys_of(flat_light, "text")
  check("geometry flat: light preview keeps every text, same coordinates",
    #flat_light_texts > 0 and table.concat(flat_light_texts, "\n") == table.concat(flat_texts, "\n"),
    ("light %d texts, full %d texts"):format(#flat_light_texts, #flat_texts))

  -- The cursor is a vertical line spanning only the bands, not the whole
  -- screen (it used to cross the title bar and the readout band).
  local cursor_line = nil
  for _, p in ipairs(flat_prims) do
    if p.kind == "line" and p.x1 == p.x2 and math.abs(p.y2 - p.y1) > 100 then
      cursor_line = p
    end
  end
  check("geometry flat: cursor stays inside the bands",
    cursor_line ~= nil and close(cursor_line.y1, b2.top) and close(cursor_line.y2, b1.bottom))

  -- Numerals must sit past the tick ends, never on the graduations. Outer
  -- scales start on the top edge and point down, inner scales on the bottom
  -- edge and point up.
  local function max_ticks(band)
    local outer, inner = 0, 0
    for _, p in ipairs(flat_prims) do
      if p.kind == "line" and p.x1 == p.x2 and math.abs(p.y2 - p.y1) <= 100 then
        local len = math.abs(p.y2 - p.y1)
        if close(p.y1, band.top) then outer = math.max(outer, len) end
        if close(p.y1, band.bottom) then inner = math.max(inner, len) end
      end
    end
    return outer, inner
  end
  local labels_clear, label_detail = true, ""
  for i, band in ipairs({ b1, b2 }) do
    local outer, inner = max_ticks(band)
    for _, p in ipairs(flat_prims) do
      if p.kind == "text" and p.y > band.top and p.y < band.bottom then
        local clear_outer = outer == 0 or p.y >= band.top + outer
        local clear_inner = inner == 0 or p.y <= band.bottom - inner
        local ok
        if outer > 0 and inner > 0 then
          ok = clear_outer or clear_inner
        elseif outer > 0 then
          ok = clear_outer
        elseif inner > 0 then
          ok = clear_inner
        else
          ok = true
        end
        if not ok then
          labels_clear = false
          label_detail = ("band %d text at %s (outer %s, inner %s)"):format(i, p.y, outer, inner)
        end
      end
    end
  end
  check("geometry flat: labels stay clear of the ticks", labels_clear, label_detail)

  -- With the default rings (D on the outer side of band 1, C on the inner
  -- side of band 2), band 1 sits at the bottom and band 2 on top, sharing
  -- their frontier: D's graduations point down into band 1, C's up into
  -- band 2, so they touch back to back like a real rule.
  local frontier = geometry.new_layout({
    width = 400, height = 400, mode = "flat", rings = models.new_model().rings,
  })
  local f1 = frontier:band_y_range(1)
  local f2 = frontier:band_y_range(2)
  local frontier_y = f1.top
  local d_down, c_up, d_count, c_count = true, true, 0, 0
  for _, p in ipairs(frontier:primitives()) do
    if p.kind == "line" and p.x1 == p.x2 and p.color ~= geometry.colors.cursor
      and close(p.y1, frontier_y) then
      if p.y2 > p.y1 then
        d_count = d_count + 1
        d_down = d_down and p.y2 <= f1.bottom + 0.5
      elseif p.y2 < p.y1 then
        c_count = c_count + 1
        c_up = c_up and p.y2 >= f2.top - 0.5
      end
    end
  end
  check("geometry flat: D and C partagent la frontière, D vers le bas, C vers le haut",
    d_count > 0 and c_count > 0 and d_down and c_up and close(f1.top, f2.bottom),
    ("D %d vers le bas %s, C %d vers le haut %s, frontière %s/%s"):format(
      d_count, tostring(d_down), c_count, tostring(c_up), f1.top, f2.bottom))
end

-- ---------------------------------------------------------------------------
-- geometry: étiquettes denses mesurées avec des métriques larges
-- ---------------------------------------------------------------------------
do
  -- 20 px par caractère UTF-8, quelle que soit la taille : bien plus large
  -- que l'estimation par nombre d'octets. Toute étiquette conservée alors
  -- qu'elle chevaucherait sa voisine selon cette mesure trahit un filtre qui
  -- n'a pas utilisé la largeur mesurée.
  local function wide_measure(text, size)
    local chars = 0
    for _ in text:gmatch("[^\128-\191]") do
      chars = chars + 1
    end
    return chars * 20
  end

  -- Une échelle par anneau : tous les textes d'un anneau appartiennent alors
  -- à la même échelle, sans ambiguïté d'attribution.
  local function one_scale_ring(label)
    return { rotatable = true, rotation = 0, outer = scales.scale_by_label(label) }
  end
  local dense_rings = { one_scale_ring("K"), one_scale_ring("A"), one_scale_ring("S") }

  local function radius_at(l, p)
    return math.sqrt((p.x - l.cx) ^ 2 + (p.y - l.cy) ^ 2)
  end
  -- Angle de graduation (0 = haut, sens horaire), celui que compare le
  -- filtre séquentiel : le tri par angle écran mettrait la paire de
  -- recouvrement (dernière, première) côte à côte, alors qu'elle n'est
  -- jamais comparée.
  local function tick_angle(l, p)
    return (math.deg(math.atan2(p.y - l.cy, p.x - l.cx)) + 90) % 360
  end
  local function text_count(l)
    local n = 0
    for _, p in ipairs(l:primitives()) do
      if p.kind == "text" then n = n + 1 end
    end
    return n
  end

  -- Numéros d'un anneau (la lettre d'échelle a son propre créneau réservé,
  -- elle n'est pas placée par le filtre d'espacement des niveaux 1).
  local function ring_numerals(l, prims)
    local by_ring = {}
    for i = 1, #l.rings do by_ring[i] = {} end
    for _, p in ipairs(prims) do
      if p.kind == "text" then
        local r = radius_at(l, p)
        for i = 1, #l.rings do
          local rr = l:ring_radii(i)
          if r >= rr.inner - 1 and r <= rr.outer + 1 then
            local scale = l.rings[i].outer or l.rings[i].inner
            if p.text ~= scale.label then
              by_ring[i][#by_ring[i] + 1] = p
            end
            break
          end
        end
      end
    end
    return by_ring
  end

  -- Circulaire : deux numéros consécutifs d'un même anneau, en angle, ne se
  -- chevauchent pas le long de l'arc.
  local circular = geometry.new_layout({
    width = 400, height = 400, rings = dense_rings, measure_text = wide_measure,
  })
  local circ_ok, circ_detail, circ_pairs = true, nil, 0
  for i, texts in ipairs(ring_numerals(circular, circular:primitives())) do
    table.sort(texts, function(a, b) return tick_angle(circular, a) < tick_angle(circular, b) end)
    for k = 2, #texts do
      local a, b = texts[k - 1], texts[k]
      local gap = math.rad(tick_angle(circular, b) - tick_angle(circular, a))
      local arc = gap * (radius_at(circular, a) + radius_at(circular, b)) / 2
      local need = (wide_measure(a.text, a.size) + wide_measure(b.text, b.size)) / 2
      circ_pairs = circ_pairs + 1
      if arc < need - 1e-6 then
        circ_ok = false
        circ_detail = ("ring %d: %q et %q, arc %.1f < %.1f"):format(i, a.text, b.text, arc, need)
      end
    end
  end
  check("geometry: numéros circulaires espacés selon la largeur mesurée",
    circ_ok and circ_pairs > 0, circ_detail or ("%d paires"):format(circ_pairs))

  -- Plat : deux numéros consécutifs d'une même bande, en x, ne se chevauchent
  -- pas horizontalement.
  local flat = geometry.new_layout({
    width = 400, height = 400, mode = "flat", rings = dense_rings,
    measure_text = wide_measure,
  })
  local flat_prims = flat:primitives()
  local flat_ok, flat_detail, flat_pairs = true, nil, 0
  for i = 1, #flat.rings do
    local band = flat:band_y_range(i)
    local texts = {}
    for _, p in ipairs(flat_prims) do
      if p.kind == "text" and p.y > band.top and p.y < band.bottom then
        local scale = flat.rings[i].outer or flat.rings[i].inner
        if p.text ~= scale.label then texts[#texts + 1] = p end
      end
    end
    table.sort(texts, function(a, b) return a.x < b.x end)
    for k = 2, #texts do
      local a, b = texts[k - 1], texts[k]
      local need = (wide_measure(a.text, a.size) + wide_measure(b.text, b.size)) / 2
      flat_pairs = flat_pairs + 1
      if b.x - a.x < need - 1e-6 then
        flat_ok = false
        flat_detail = ("bande %d: %q et %q, écart %.1f < %.1f"):format(
          i, a.text, b.text, b.x - a.x, need)
      end
    end
  end
  check("geometry flat: numéros espacés selon la largeur mesurée",
    flat_ok and flat_pairs > 0, flat_detail or ("%d paires"):format(flat_pairs))

  -- Le test n'est pas vide : ces métriques larges font bien disparaître des
  -- étiquettes par rapport à l'estimation par défaut.
  local default_circular = geometry.new_layout({ width = 400, height = 400, rings = dense_rings })
  check("geometry: les métriques larges éliminent des étiquettes",
    text_count(circular) < text_count(default_circular),
    ("large %d, défaut %d"):format(text_count(circular), text_count(default_circular)))

  -- S en radians : la borne π/2 est prioritaire. Elle reste affichée et
  -- aucune voisine ne la chevauche, même avec des métriques larges. À ce
  -- rayon, 4π/9 (80°) serait sinon affiché et chevaucherait π/2 : c'est
  -- bien l'ordinaire qui cède.
  local S_rad
  for _, s in ipairs(scales.trig_scales("rad")) do
    if s.label == "S" then S_rad = s end
  end
  local function has_label(texts, text)
    for _, p in ipairs(texts) do
      if p.text == text then return true end
    end
    return false
  end
  local function circular_gap(a, b)
    local d = math.abs(a - b) % 360
    if d > 180 then d = 360 - d end
    return d
  end
  local rad_rings = { { rotatable = true, rotation = 0, outer = S_rad } }
  local circ_rad = geometry.new_layout({
    width = 2000, height = 2000, rings = rad_rings, measure_text = wide_measure,
  })
  local rad_texts = ring_numerals(circ_rad, circ_rad:primitives())[1]
  local pi2 = nil
  for _, p in ipairs(rad_texts) do
    if p.text == "π/2" then pi2 = p end
  end
  local circ_rad_ok = pi2 ~= nil
  local would_overlap = false
  if pi2 then
    local r = radius_at(circ_rad, pi2)
    local a80 = S_rad:value_to_angle(80 * math.pi / 180)
    local a90 = S_rad:value_to_angle(90 * math.pi / 180)
    would_overlap = math.rad(circular_gap(a80, a90)) * r <
      (wide_measure("4π/9", pi2.size) + wide_measure("π/2", pi2.size)) / 2
    for _, p in ipairs(rad_texts) do
      if p ~= pi2 then
        local arc = math.rad(circular_gap(tick_angle(circ_rad, p), tick_angle(circ_rad, pi2)))
          * (radius_at(circ_rad, p) + r) / 2
        local need = (wide_measure(p.text, p.size) + wide_measure(pi2.text, pi2.size)) / 2
        if arc < need - 1e-6 then circ_rad_ok = false end
      end
    end
  end
  check("geometry: π/2 prioritaire reste affiché quand 4π/9 le chevaucherait",
    circ_rad_ok and would_overlap and not has_label(rad_texts, "4π/9"))

  local flat_rad = geometry.new_layout({
    width = 400, height = 400, mode = "flat", rings = rad_rings,
    measure_text = wide_measure,
  })
  local rad_band = flat_rad:band_y_range(1)
  local pi2s, rad_others = {}, {}
  for _, p in ipairs(flat_rad:primitives()) do
    if p.kind == "text" and p.y > rad_band.top and p.y < rad_band.bottom and p.text ~= "S" then
      if p.text == "π/2" then pi2s[#pi2s + 1] = p else rad_others[#rad_others + 1] = p end
    end
  end
  local flat_rad_ok = #pi2s > 0 and not has_label(rad_others, "4π/9")
  for _, a in ipairs(pi2s) do
    for _, b in ipairs(rad_others) do
      local need = (wide_measure(a.text, a.size) + wide_measure(b.text, b.size)) / 2
      if math.abs(a.x - b.x) < need - 1e-6 then flat_rad_ok = false end
    end
  end
  check("geometry flat: π/2 prioritaire reste affiché sans chevauchement", flat_rad_ok)
end

-- ---------------------------------------------------------------------------
-- light_paint_tick : décision pure (sliderule_main, chargé sans KOReader)
-- ---------------------------------------------------------------------------
do
  -- Le shell KOReader dépend de tout le frontend : ses modules sont remplacés
  -- par des fantômes, seule la décision pure « repeindre / attendre /
  -- terminer » de light_paint_tick est testée.
  local Dummy
  Dummy = setmetatable({}, {
    __index = function() return Dummy end,
    __newindex = function() end,
    __call = function() return Dummy end,
  })
  -- extend doit rendre une vraie table : la fonction testée est attachée à la
  -- classe renvoyée par sliderule_main.
  local function class_stub()
    local class = {}
    function class:extend(fields)
      local c = {}
      for k, v in pairs(fields) do c[k] = v end
      c.__index = c
      return c
    end
    return class
  end
  local stubbed = {
    "ffi/blitbuffer", "ui/widget/container/centercontainer", "datastorage",
    "device", "dispatcher", "ui/font", "ui/geometry", "ui/gesturerange",
    "luasettings", "ui/rendertext", "sliderule_settings", "ui/widget/textwidget",
    "ui/time", "ui/widget/touchmenu", "ui/uimanager", "sliderule_i18n",
    "sliderule.model", "sliderule.geometry", "sliderule.koreader_painter",
  }
  for _, module_name in ipairs(stubbed) do
    local name = module_name
    package.preload[name] = function() return Dummy end
  end
  package.preload["ui/widget/container/inputcontainer"] = class_stub
  package.preload["ui/widget/container/widgetcontainer"] = class_stub

  local shell = require("sliderule_main")
  local decide = shell.decide_light_paint
  check("light_paint_tick: décision exposée", type(decide) == "function")
  if type(decide) == "function" then
    local timeout = 0.5
    check("light_paint_tick: un pan nouveau repeint", decide(true, 0.01, timeout) == "paint")
    check("light_paint_tick: sans pan nouveau, pas de repeint", decide(false, 0.1, timeout) == "wait")
    check("light_paint_tick: inactivité > délai termine", decide(false, 0.6, timeout) == "finish")
    check("light_paint_tick: pan ancien termine aussi", decide(true, 0.6, timeout) == "finish")
    check("light_paint_tick: aucune activité connue attend", decide(false, nil, timeout) == "wait")
    check("light_paint_tick: délai par défaut", decide(false, 0.6) == "finish")
    -- Sans pan nouveau, les ticks successifs finissent par expirer : aucun
    -- repeint ne repousse last_paint_end (le défaut corrigé).
    local paints, actions = 0, {}
    local idle = 0
    while idle < 1 do
      local action = decide(false, idle, timeout)
      actions[#actions + 1] = action
      if action == "paint" then paints = paints + 1 end
      idle = idle + 0.08
    end
    check("light_paint_tick: aucun repeint sans pan, puis fin", paints == 0
      and actions[#actions] == "finish", table.concat(actions, ","))
  end
end

if failures > 0 then
  print(string.format("%d/%d checks failed", failures, checks))
  os.exit(1)
end
print(string.format("OK: %d checks passed", checks))
