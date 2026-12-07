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

  scale.generate_ticks = (min_angle = 1.5) =>
    return scale.ticks if type(scale.ticks) == "table"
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

deg = (x) -> x * pi / 180

-- Same formulas, ranges, sides and explicit decades as the reference
-- BUILTIN_SCALES. Decades are derived from the range unless given.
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
    label: "S"
    formula: (x) -> log10 sin deg x
    formula_text: "math.log10(math.sin(x * math.pi / 180))"
    range: { 5.7, 90 }
    decades: 1
    color: "#888"
    side: "outer"
  }
  {
    label: "T"
    formula: (x) -> log10 tan deg x
    formula_text: "math.log10(math.tan(x * math.pi / 180))"
    range: { 5.7, 45 }
    decades: 1
    color: "#888"
    side: "inner"
  }
  {
    label: "ST"
    formula: (x) -> log10 sin deg x
    formula_text: "math.log10(math.sin(x * math.pi / 180))"
    range: { 0.57, 5.7 }
    decades: 1
    color: "#888"
    side: "inner"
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

builtin_scales = [new_scale(def) for def in *BUILTIN_DEFS]

scale_by_label = (label, list = builtin_scales) ->
  for s in *list
    return s if s.label == label
  nil

trim_zeros = (s) ->
  if s\find "%."
    s = s\gsub "0+$", ""
    s = s\gsub "%.$", ""
  s

-- Mirrors formatTickLabel from the reference ruler: trig labels carry a
-- degree sign, log labels drop trailing zeros, others keep only significant
-- decimals.
format_tick_label = (value, scale) ->
  text = scale.formula_text or ""
  is_trig = (text\find "sin", 1, true) or (text\find "tan", 1, true)
  is_log = (text\find "log10", 1, true) or (text\find "log(", 1, true)
  if is_trig
    if value < 1
      string.format("%.2f", value) .. "°"
    elseif value < 10
      string.format("%.1f", value) .. "°"
    else
      string.format("%d", floor(value + 0.5)) .. "°"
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
  :scale_by_label
}
