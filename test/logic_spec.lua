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

if failures > 0 then
  print(string.format("%d/%d checks failed", failures, checks))
  os.exit(1)
end
print(string.format("OK: %d checks passed", checks))
