-- scales.moon -- graduated-scale factory, ported from the reference web
-- slide rule (src/scales.coffee). Pure Lua: no KOReader dependency.
--
-- A scale is a plain table with closures. `formula_text` keeps the source
-- expression for display and persistence; `fn` is the Lua function actually
-- evaluated: built-in scales pass a Lua function directly, while custom
-- scales give an expression in `x` compiled by load() in a sandbox that only
-- exposes `math` (with a portable `log10`).

import abs, ceil, floor, huge, log, pi, pow, sin, sqrt, tan from math

NAN = 0 / 0

-- Angle helpers: `deg` converts degrees to radians (used inside the trig
-- formulas), `rad_to_deg` goes back for the radian scale's tick generation.
deg = (x) -> x * pi / 180
rad_to_deg = (x) -> x * 180 / pi

log10 = (v) ->
  if math.log10 then math.log10(v) else log(v) / log(10)

is_finite = (v) ->
  type(v) == "number" and v == v and v ~= huge and v ~= -huge

-- Only `math` is reachable from a custom formula; the table is a copy so a
-- formula cannot mutate the real math library.
sandbox_math = ->
  env_math = {}
  for k, v in pairs(math)
    env_math[k] = v
  env_math.log10 = log10
  env_math

-- Compile a custom formula expression. Returns fn on success, or nil and a
-- human-readable message: bad user input never raises.
compile_formula = (expr) ->
  return nil, "empty formula" unless type(expr) == "string" and #expr > 0
  env = { math: sandbox_math! }
  code = "return function(x) return " .. expr .. " end"
  if loadstring
    chunk, err = loadstring code, "=scale"
    return nil, err unless chunk
    setfenv chunk, env
    chunk!, nil
  else
    chunk, err = load code, "=scale", "t", env
    return nil, err unless chunk
    chunk!, nil

new_scale = (opts = {}) ->
  opts = opts or {}
  input_range = opts.range or { 1, 10 }
  scale = {
    label: opts.label or "?"
    formula: opts.formula or "math.log10(x)"
    formula_text: opts.formula_text
    range: { input_range[1], input_range[2] }
    decades: opts.decades
    color: opts.color or "#e0e0e0"
    side: opts.side or "outer"
    ticks: opts.ticks or "auto"
    builtin: opts.builtin or false
    angle_unit: opts.angle_unit
    decades_auto: opts.decades == nil
    error: nil
    fn: nil
  }
  unless scale.formula_text
    scale.formula_text = if type(scale.formula) == "string" then scale.formula else "?"

  scale.eval = (x) =>
    return NAN unless scale.fn
    ok, val = pcall scale.fn, x
    return NAN unless ok
    if type(val) == "number" then val else NAN

  scale.compile = =>
    scale.error = nil
    if type(scale.formula) == "function"
      scale.fn = scale.formula
      return true
    fn, err = compile_formula scale.formula
    unless fn
      scale.error = err or "invalid formula"
      scale.fn = nil
      return false
    scale.fn = fn
    true

  scale.value_to_angle = (x) =>
    pos = scale\eval x
    return nil unless is_finite pos
    base_pos = scale\eval scale.range[1]
    return nil unless is_finite base_pos
    raw = 360 * (pos - base_pos) / scale.decades
    return nil unless is_finite raw
    ((raw % 360) + 360) % 360

  -- Inverse by bisection, exactly like the reference: the bracket is the
  -- scale range, which may be reversed (sqrt scale).
  scale.angle_to_value = (angle) =>
    return nil unless scale.fn
    base_pos = scale\eval scale.range[1]
    return nil unless is_finite base_pos
    target_pos = base_pos + angle * scale.decades / 360
    lo = scale.range[1]
    hi = scale.range[2]
    for _ = 0, 60
      mid = (lo + hi) / 2
      val = scale\eval mid
      return nil unless is_finite val
      if val < target_pos
        lo = mid
      else
        hi = mid
    (lo + hi) / 2

  -- Largest subdivision count in {10, 5, 2} whose ticks stay >= minAngle
  -- apart. The 10% tolerance matches the reference: minAngle is a
  -- readability target, not a hard limit.
  scale.subdiv_count = (angle, min_angle) =>
    for n in *{ 10, 5, 2 }
      return n if angle / n >= min_angle * 0.9
    0

  scale.log_ticks = (min_v, max_v, min_angle = 1.5) =>
    if min_v > max_v
      min_v, max_v = max_v, min_v
    ticks = {}
    start_dec = floor(log10 min_v)
    end_dec = ceil(log10 max_v) - 1
    -- A non-positive bound (custom log scale) would make the decade loop
    -- infinite: bail out instead.
    return ticks unless is_finite(start_dec) and is_finite(end_dec)
    d = start_dec
    step = if start_dec <= end_dec then 1 else -1
    while (step > 0 and d <= end_dec) or (step < 0 and d >= end_dec)
      base = pow 10, d
      for i = 1, 9
        val = base * i
        next_val = if i == 9 then base * 10 else base * (i + 1)
        continue if val >= max_v
        table.insert ticks, { value: val, level: 1 } if val >= min_v
        a1 = scale\value_to_angle val
        a2 = scale\value_to_angle next_val
        -- The reference computes Math.abs(a2 - a1); a missing angle is JS
        -- null there, which coerces to 0. Mirror it so tick density matches.
        seg_angle = abs((a2 or 0) - (a1 or 0))
        seg_angle = 360 - seg_angle if seg_angle > 180
        l2_count = scale\subdiv_count seg_angle, min_angle
        continue unless l2_count > 0
        l2_positions = { val }
        for j = 1, l2_count - 1
          l2_val = base * (i + j / l2_count)
          table.insert l2_positions, l2_val
          if l2_val >= min_v and l2_val < max_v
            table.insert ticks, { value: l2_val, level: 2 }
        table.insert l2_positions, next_val
        sub_angle = seg_angle / l2_count
        l3_count = scale\subdiv_count sub_angle, min_angle
        if l3_count > 0
          for seg = 0, l2_count - 1
            seg_start = l2_positions[seg + 1]
            seg_end = l2_positions[seg + 2]
            for k = 1, l3_count - 1
              l3_val = seg_start + (seg_end - seg_start) * k / l3_count
              if l3_val >= min_v and l3_val < max_v
                table.insert ticks, { value: l3_val, level: 3 }
      d += step
    -- Keep the upper bound as a graduation when it lands at a different
    -- angle from the lower bound: the trig scales need their round angle
    -- (S: 90 deg, T: 45 deg). On decade scales (D [1, 10], A, K, C...) the
    -- max wraps back onto the min and must not be duplicated.
    has_max = false
    for t in *ticks
      has_max = true if t.value == max_v
    unless has_max
      a_min = scale\value_to_angle min_v
      a_max = scale\value_to_angle max_v
      if a_min and a_max
        diff = abs(a_max - a_min) % 360
        diff = 360 - diff if diff > 180
        table.insert ticks, { value: max_v, level: 1, priority: true } if diff > 0.01
    table.sort ticks, (a, b) -> a.value < b.value
    ticks

  scale.linear_ticks = (min_v, max_v, min_angle = 1.5) =>
    if min_v > max_v
      min_v, max_v = max_v, min_v
    ticks = {}
    span = max_v - min_v
    step = if span <= 1
      0.1
    elseif span <= 10
      1
    elseif span <= 100
      10
    else
      pow 10, floor(log(span) / log(10))
    step_angle = 360 * step / (span * scale.decades)
    l2_count = scale\subdiv_count step_angle, min_angle
    l3_count = if l2_count > 0 then scale\subdiv_count(step_angle / l2_count, min_angle) else 0
    val = ceil(min_v / step) * step
    -- Epsilon guards against float accumulation (0.1 * 10 < 1).
    while val < max_v - 1e-9
      table.insert ticks, { value: val, level: 1 }
      if l2_count > 0
        for j = 1, l2_count - 1
          l2_val = val + step * j / l2_count
          table.insert ticks, { value: l2_val, level: 2 } if l2_val < max_v
          if l3_count > 0
            seg_start = val + step * (j - 1) / l2_count
            seg_end = l2_val
            for k = 1, l3_count - 1
              l3_val = seg_start + (seg_end - seg_start) * k / l3_count
              table.insert ticks, { value: l3_val, level: 3 } if l3_val < max_v
      val += step
    ticks

  scale.auto_ticks = (min_angle = 1.5) =>
    text = scale.formula_text or ""
    if (text\find "log10", 1, true) or (text\find "log(", 1, true)
      scale\log_ticks scale.range[1], scale.range[2], min_angle
    else
      scale\linear_ticks scale.range[1], scale.range[2], min_angle

  -- A radian trig scale is graduated like its degree equivalent (same
  -- positions), then each value is converted to radians. `deg_value` keeps
  -- the degree value so labels can be written as fractions of π.
  scale.degree_ticks = (min_angle) =>
    is_tan = (scale.formula_text or "")\find "tan", 1, true
    formula = (x) -> log10 sin deg x
    if is_tan
      formula = (x) -> log10 tan deg x
    deg_scale = new_scale {
      formula: formula
      formula_text: "math.log10(x)"
      range: { rad_to_deg(scale.range[1]), rad_to_deg(scale.range[2]) }
      decades: scale.decades
    }
    deg_scale\generate_ticks min_angle

  scale.generate_ticks = (min_angle = 1.5) =>
    return scale.ticks if type(scale.ticks) == "table"
    if scale.angle_unit == "rad"
      ticks = scale\degree_ticks min_angle
      for tick in *ticks
        tick.deg_value = tick.value
        tick.value = tick.value * pi / 180
      return ticks
    scale\auto_ticks min_angle

  scale.to_json = =>
    {
      label: scale.label
      formula: scale.formula_text
      range: { scale.range[1], scale.range[2] }
      decades: scale.decades
      color: scale.color
      side: scale.side
      ticks: scale.ticks
      builtin: scale.builtin
    }

  scale\compile!
  if scale.fn
    test_val = scale\eval scale.range[1]
    unless is_finite test_val
      mid = (scale.range[1] + scale.range[2]) / 2
      test_val = scale\eval mid
    unless is_finite test_val
      scale.error = "Formula produces no finite values in range"
  if scale.decades_auto
    derived = abs(scale\eval(scale.range[2]) - scale\eval(scale.range[1]))
    scale.decades = if is_finite(derived) and derived > 0 then derived else 1
  scale

-- Trigonometric scales S, T and ST for one angle unit. The degree ranges
-- are converted to the unit (grades: ×10/9, radians: ×π/180, millièmes:
-- ×160/9) and the formula converts the input to radians first. `angle_unit`
-- travels with the scale so the tick labels can follow the unit.
trig_scales = (unit = "deg") ->
  unit = "deg" unless unit == "grad" or unit == "rad" or unit == "mil"
  factor = 1
  to_rad = deg
  arg_text = "x * math.pi / 180"
  if unit == "grad"
    factor = 10 / 9
    to_rad = (x) -> x * pi / 200
    arg_text = "x * math.pi / 200"
  elseif unit == "rad"
    factor = pi / 180
    to_rad = (x) -> x
    arg_text = "x"
  elseif unit == "mil"
    factor = 160 / 9
    to_rad = (x) -> x * pi / 3200
    arg_text = "x * math.pi / 3200"
  defs = {
    {
      label: "S"
      formula: (x) -> log10 sin to_rad x
      formula_text: "math.log10(math.sin(" .. arg_text .. "))"
      range: { 5.7 * factor, 90 * factor }
      decades: 1
      color: "#888"
      side: "outer"
      angle_unit: unit
    }
    {
      label: "T"
      formula: (x) -> log10 tan to_rad x
      formula_text: "math.log10(math.tan(" .. arg_text .. "))"
      range: { 5.7 * factor, 45 * factor }
      decades: 1
      color: "#888"
      side: "inner"
      angle_unit: unit
    }
    {
      label: "ST"
      formula: (x) -> log10 sin to_rad x
      formula_text: "math.log10(math.sin(" .. arg_text .. "))"
      range: { 0.57 * factor, 5.7 * factor }
      decades: 1
      color: "#888"
      side: "inner"
      angle_unit: unit
    }
  }
  [new_scale(def) for def in *defs]

-- Same formulas, ranges, sides and explicit decades as the reference
-- BUILTIN_SCALES. Decades are derived from the range unless given. The
-- trigonometric scales come from trig_scales, in their reference position.
BUILTIN_DEFS = {
  {
    label: "D"
    formula: (x) -> log10 x
    formula_text: "math.log10(x)"
    range: { 1, 10 }
    color: "#111"
    side: "outer"
  }
  {
    label: "C"
    formula: (x) -> log10 x
    formula_text: "math.log10(x)"
    range: { 1, 10 }
    color: "#111"
    side: "inner"
  }
  {
    label: "A"
    formula: (x) -> log10(x) / 2
    formula_text: "math.log10(x) / 2"
    range: { 1, 100 }
    color: "#444"
    side: "inner"
  }
  {
    label: "B"
    formula: (x) -> log10(x) / 2
    formula_text: "math.log10(x) / 2"
    range: { 1, 100 }
    color: "#444"
    side: "outer"
  }
  {
    label: "K"
    formula: (x) -> log10(x) / 3
    formula_text: "math.log10(x) / 3"
    range: { 1, 1000 }
    color: "#666"
    side: "inner"
  }
  {
    label: "L"
    formula: (x) -> x
    formula_text: "x"
    range: { 0, 1 }
    color: "#666"
    side: "outer"
  }
  {
    label: "sqrt"
    formula: (x) -> log10 sqrt(1 - 0.01 * x * x)
    formula_text: "math.log10(math.sqrt(1 - 0.01 * x * x))"
    range: { sqrt(99), 0.1 }
    color: "#c44"
    side: "outer"
  }
}

builtin_scales = {}
for def in *BUILTIN_DEFS
  if def.label == "sqrt"
    for s in *trig_scales "deg"
      table.insert builtin_scales, s
  table.insert builtin_scales, new_scale(def)

scale_by_label = (label, list = builtin_scales) ->
  for s in *list
    return s if s.label == label
  nil

trim_zeros = (s) ->
  if s\find "%."
    s = s\gsub "0+$", ""
    s = s\gsub "%.$", ""
  s

gcd = (a, b) ->
  while b ~= 0
    a, b = b, a % b
  a

-- Reduced fraction of π for a degree value: π/n, kπ/n, or π itself. The
-- degree value is made integral (at most three decimals) before reducing.
pi_fraction = (d) ->
  d = tonumber(d) or 0
  p = 0
  mult = 1
  while p < 3 and abs(d * mult - floor(d * mult + 0.5)) > 1e-9
    p += 1
    mult = pow 10, p
  k = floor(d * mult + 0.5)
  n = 180 * mult
  g = gcd k, n
  k = k / g
  n = n / g
  return "0" if k == 0
  return "π" if k == n
  return "π/" .. n if k == 1
  k .. "π/" .. n

-- Mirrors formatTickLabel from the reference ruler: log labels drop trailing
-- zeros, others keep only significant decimals. Trig labels carry no unit;
-- in radians, a degree value turns them into a fraction of π.
format_tick_label = (value, scale, deg_value) ->
  text = scale.formula_text or ""
  is_trig = (text\find "sin", 1, true) or (text\find "tan", 1, true)
  is_log = (text\find "log10", 1, true) or (text\find "log(", 1, true)
  if is_trig and scale.angle_unit == "rad" and deg_value ~= nil
    pi_fraction deg_value
  elseif is_trig
    if value < 1
      string.format("%.2f", value)
    elseif value < 10
      string.format("%.1f", value)
    else
      string.format("%d", floor(value + 0.5))
  elseif is_log
    if value >= 1
      string.format("%d", floor(value + 0.5))
    else
      string.format("%.1f", value)
  else
    if value >= 100
      string.format("%d", floor(value + 0.5))
    elseif value >= 10
      string.format("%.0f", value)
    elseif value >= 1
      trim_zeros string.format("%.1f", value)
    else
      trim_zeros string.format("%.2f", value)

return {
  :new_scale
  :compile_formula
  :format_tick_label
  :is_finite
  :log10
  :builtin_scales
  :trig_scales
  :scale_by_label
}
