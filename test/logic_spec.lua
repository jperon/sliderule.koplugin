-- logic_spec.lua -- pure-logic tests for sliderule/scales, sliderule/model
-- and sliderule/geometry. Runs under plain luajit: no KOReader, no
-- MoonScript loader, only the committed .lua modules.
package.path = "./?.lua;./?/init.lua;" .. package.path

local scales = require("sliderule.scales")
local models = require("sliderule.model")
local geometry = require("sliderule.geometry")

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

  -- visibility
  m:set_visible("D", false)
  local found_d = false
  for _, r in ipairs(m:read_at_cursor()) do
    if r.scale.label == "D" then
      found_d = true
    end
  end
  check("model: hidden scale is not read", not found_d)
  m:set_visible("D", true)

  -- serialization round-trip
  m.cursor_angle = 123
  m.global_rotation = 45
  local added = m:add_custom_scale({ label = "X", formula = "x", range = { 0, 5 }, color = "#abc" })
  check("model: custom scale added", added ~= nil)
  local data = m:serialize()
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

  -- flat mode
  local flat = geometry.new_layout({ width = 400, height = 400, mode = "flat", rings = m.rings })
  local b1 = flat:band_y_range(1)
  local b2 = flat:band_y_range(2)
  check("geometry flat: bands stack", close(b1.bottom, b2.top))
  local fev = flat:down(100, (b2.top + b2.bottom) / 2)
  check("geometry flat: down in rotatable band", fev ~= nil and fev.type == "ring" and fev.index == 2)
  local fev2 = flat:move(150, (b2.top + b2.bottom) / 2)
  check("geometry flat: move rotates the band", fev2 ~= nil and fev2.rotation > 0)
  flat:up()
  check("geometry flat: primitives produced", #flat:primitives() > 0)
end

if failures > 0 then
  print(string.format("%d/%d checks failed", failures, checks))
  os.exit(1)
end
print(string.format("OK: %d checks passed", checks))
