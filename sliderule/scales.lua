local abs, ceil, floor, huge, log, pi, pow, sin, sqrt, tan
do
  local _obj_0 = math
  abs, ceil, floor, huge, log, pi, pow, sin, sqrt, tan = _obj_0.abs, _obj_0.ceil, _obj_0.floor, _obj_0.huge, _obj_0.log, _obj_0.pi, _obj_0.pow, _obj_0.sin, _obj_0.sqrt, _obj_0.tan
end
local NAN = 0 / 0
local deg
deg = function(x)
  return x * pi / 180
end
local rad_to_deg
rad_to_deg = function(x)
  return x * 180 / pi
end
local log10
log10 = function(v)
  if math.log10 then
    return math.log10(v)
  else
    return log(v) / log(10)
  end
end
local is_finite
is_finite = function(v)
  return type(v) == "number" and v == v and v ~= huge and v ~= -huge
end
local sandbox_math
sandbox_math = function()
  local env_math = { }
  for k, v in pairs(math) do
    env_math[k] = v
  end
  env_math.log10 = log10
  return env_math
end
local compile_formula
compile_formula = function(expr)
  if not (type(expr) == "string" and #expr > 0) then
    return nil, "empty formula"
  end
  local env = {
    math = sandbox_math()
  }
  local code = "return function(x) return " .. expr .. " end"
  if loadstring then
    local chunk, err = loadstring(code, "=scale")
    if not (chunk) then
      return nil, err
    end
    setfenv(chunk, env)
    return chunk(), nil
  else
    local chunk, err = load(code, "=scale", "t", env)
    if not (chunk) then
      return nil, err
    end
    return chunk(), nil
  end
end
local new_scale
new_scale = function(opts)
  if opts == nil then
    opts = { }
  end
  opts = opts or { }
  local input_range = opts.range or {
    1,
    10
  }
  local scale = {
    label = opts.label or "?",
    formula = opts.formula or "math.log10(x)",
    formula_text = opts.formula_text,
    range = {
      input_range[1],
      input_range[2]
    },
    decades = opts.decades,
    color = opts.color or "#e0e0e0",
    side = opts.side or "outer",
    ticks = opts.ticks or "auto",
    builtin = opts.builtin or false,
    angle_unit = opts.angle_unit,
    decades_auto = opts.decades == nil,
    error = nil,
    fn = nil
  }
  if not (scale.formula_text) then
    if type(scale.formula) == "string" then
      scale.formula_text = scale.formula
    else
      scale.formula_text = "?"
    end
  end
  scale.eval = function(self, x)
    if not (scale.fn) then
      return NAN
    end
    local ok, val = pcall(scale.fn, x)
    if not (ok) then
      return NAN
    end
    if type(val) == "number" then
      return val
    else
      return NAN
    end
  end
  scale.compile = function(self)
    scale.error = nil
    if type(scale.formula) == "function" then
      scale.fn = scale.formula
      return true
    end
    local fn, err = compile_formula(scale.formula)
    if not (fn) then
      scale.error = err or "invalid formula"
      scale.fn = nil
      return false
    end
    scale.fn = fn
    return true
  end
  scale.value_to_angle = function(self, x)
    local pos = scale:eval(x)
    if not (is_finite(pos)) then
      return nil
    end
    local base_pos = scale:eval(scale.range[1])
    if not (is_finite(base_pos)) then
      return nil
    end
    local raw = 360 * (pos - base_pos) / scale.decades
    if not (is_finite(raw)) then
      return nil
    end
    return ((raw % 360) + 360) % 360
  end
  scale.angle_to_value = function(self, angle)
    if not (scale.fn) then
      return nil
    end
    local base_pos = scale:eval(scale.range[1])
    if not (is_finite(base_pos)) then
      return nil
    end
    local target_pos = base_pos + angle * scale.decades / 360
    local lo = scale.range[1]
    local hi = scale.range[2]
    for _ = 0, 60 do
      local mid = (lo + hi) / 2
      local val = scale:eval(mid)
      if not (is_finite(val)) then
        return nil
      end
      if val < target_pos then
        lo = mid
      else
        hi = mid
      end
    end
    return (lo + hi) / 2
  end
  scale.subdiv_count = function(self, angle, min_angle)
    local _list_0 = {
      10,
      5,
      2
    }
    for _index_0 = 1, #_list_0 do
      local n = _list_0[_index_0]
      if angle / n >= min_angle * 0.9 then
        return n
      end
    end
    return 0
  end
  scale.log_ticks = function(self, min_v, max_v, min_angle)
    if min_angle == nil then
      min_angle = 1.5
    end
    if min_v > max_v then
      min_v, max_v = max_v, min_v
    end
    local ticks = { }
    local start_dec = floor(log10(min_v))
    local end_dec = ceil(log10(max_v)) - 1
    if not (is_finite(start_dec) and is_finite(end_dec)) then
      return ticks
    end
    local d = start_dec
    local step
    if start_dec <= end_dec then
      step = 1
    else
      step = -1
    end
    while (step > 0 and d <= end_dec) or (step < 0 and d >= end_dec) do
      local base = pow(10, d)
      for i = 1, 9 do
        local _continue_0 = false
        repeat
          local val = base * i
          local next_val
          if i == 9 then
            next_val = base * 10
          else
            next_val = base * (i + 1)
          end
          if val >= max_v then
            _continue_0 = true
            break
          end
          if val >= min_v then
            table.insert(ticks, {
              value = val,
              level = 1
            })
          end
          local a1 = scale:value_to_angle(val)
          local a2 = scale:value_to_angle(next_val)
          local seg_angle = abs((a2 or 0) - (a1 or 0))
          if seg_angle > 180 then
            seg_angle = 360 - seg_angle
          end
          local l2_count = scale:subdiv_count(seg_angle, min_angle)
          if not (l2_count > 0) then
            _continue_0 = true
            break
          end
          local l2_positions = {
            val
          }
          for j = 1, l2_count - 1 do
            local l2_val = base * (i + j / l2_count)
            table.insert(l2_positions, l2_val)
            if l2_val >= min_v and l2_val < max_v then
              table.insert(ticks, {
                value = l2_val,
                level = 2
              })
            end
          end
          table.insert(l2_positions, next_val)
          local sub_angle = seg_angle / l2_count
          local l3_count = scale:subdiv_count(sub_angle, min_angle)
          if l3_count > 0 then
            for seg = 0, l2_count - 1 do
              local seg_start = l2_positions[seg + 1]
              local seg_end = l2_positions[seg + 2]
              for k = 1, l3_count - 1 do
                local l3_val = seg_start + (seg_end - seg_start) * k / l3_count
                if l3_val >= min_v and l3_val < max_v then
                  table.insert(ticks, {
                    value = l3_val,
                    level = 3
                  })
                end
              end
            end
          end
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
      d = d + step
    end
    local has_max = false
    for _index_0 = 1, #ticks do
      local t = ticks[_index_0]
      if t.value == max_v then
        has_max = true
      end
    end
    if not (has_max) then
      local a_min = scale:value_to_angle(min_v)
      local a_max = scale:value_to_angle(max_v)
      if a_min and a_max then
        local diff = abs(a_max - a_min) % 360
        if diff > 180 then
          diff = 360 - diff
        end
        if diff > 0.01 then
          table.insert(ticks, {
            value = max_v,
            level = 1,
            priority = true
          })
        end
      end
    end
    table.sort(ticks, function(a, b)
      return a.value < b.value
    end)
    return ticks
  end
  scale.linear_ticks = function(self, min_v, max_v, min_angle)
    if min_angle == nil then
      min_angle = 1.5
    end
    if min_v > max_v then
      min_v, max_v = max_v, min_v
    end
    local ticks = { }
    local span = max_v - min_v
    local step
    if span <= 1 then
      step = 0.1
    elseif span <= 10 then
      step = 1
    elseif span <= 100 then
      step = 10
    else
      step = pow(10, floor(log(span) / log(10)))
    end
    local step_angle = 360 * step / (span * scale.decades)
    local l2_count = scale:subdiv_count(step_angle, min_angle)
    local l3_count
    if l2_count > 0 then
      l3_count = scale:subdiv_count(step_angle / l2_count, min_angle)
    else
      l3_count = 0
    end
    local val = ceil(min_v / step) * step
    while val < max_v - 1e-9 do
      table.insert(ticks, {
        value = val,
        level = 1
      })
      if l2_count > 0 then
        for j = 1, l2_count - 1 do
          local l2_val = val + step * j / l2_count
          if l2_val < max_v then
            table.insert(ticks, {
              value = l2_val,
              level = 2
            })
          end
          if l3_count > 0 then
            local seg_start = val + step * (j - 1) / l2_count
            local seg_end = l2_val
            for k = 1, l3_count - 1 do
              local l3_val = seg_start + (seg_end - seg_start) * k / l3_count
              if l3_val < max_v then
                table.insert(ticks, {
                  value = l3_val,
                  level = 3
                })
              end
            end
          end
        end
      end
      val = val + step
    end
    return ticks
  end
  scale.auto_ticks = function(self, min_angle)
    if min_angle == nil then
      min_angle = 1.5
    end
    local text = scale.formula_text or ""
    if (text:find("log10", 1, true)) or (text:find("log(", 1, true)) then
      return scale:log_ticks(scale.range[1], scale.range[2], min_angle)
    else
      return scale:linear_ticks(scale.range[1], scale.range[2], min_angle)
    end
  end
  scale.degree_ticks = function(self, min_angle)
    local is_tan = (scale.formula_text or ""):find("tan", 1, true)
    local formula
    formula = function(x)
      return log10(sin(deg(x)))
    end
    if is_tan then
      formula = function(x)
        return log10(tan(deg(x)))
      end
    end
    local deg_scale = new_scale({
      formula = formula,
      formula_text = "math.log10(x)",
      range = {
        rad_to_deg(scale.range[1]),
        rad_to_deg(scale.range[2])
      },
      decades = scale.decades
    })
    return deg_scale:generate_ticks(min_angle)
  end
  scale.generate_ticks = function(self, min_angle)
    if min_angle == nil then
      min_angle = 1.5
    end
    if type(scale.ticks) == "table" then
      return scale.ticks
    end
    if scale.angle_unit == "rad" then
      local ticks = scale:degree_ticks(min_angle)
      for _index_0 = 1, #ticks do
        local tick = ticks[_index_0]
        tick.deg_value = tick.value
        tick.value = tick.value * pi / 180
      end
      return ticks
    end
    return scale:auto_ticks(min_angle)
  end
  scale.to_json = function(self)
    return {
      label = scale.label,
      formula = scale.formula_text,
      range = {
        scale.range[1],
        scale.range[2]
      },
      decades = scale.decades,
      color = scale.color,
      side = scale.side,
      ticks = scale.ticks,
      builtin = scale.builtin
    }
  end
  scale:compile()
  if scale.fn then
    local test_val = scale:eval(scale.range[1])
    if not (is_finite(test_val)) then
      local mid = (scale.range[1] + scale.range[2]) / 2
      test_val = scale:eval(mid)
    end
    if not (is_finite(test_val)) then
      scale.error = "Formula produces no finite values in range"
    end
  end
  if scale.decades_auto then
    local derived = abs(scale:eval(scale.range[2]) - scale:eval(scale.range[1]))
    if is_finite(derived) and derived > 0 then
      scale.decades = derived
    else
      scale.decades = 1
    end
  end
  return scale
end
local trig_scales
trig_scales = function(unit)
  if unit == nil then
    unit = "deg"
  end
  if not (unit == "grad" or unit == "rad" or unit == "mil") then
    unit = "deg"
  end
  local factor = 1
  local to_rad = deg
  local arg_text = "x * math.pi / 180"
  if unit == "grad" then
    factor = 10 / 9
    to_rad = function(x)
      return x * pi / 200
    end
    arg_text = "x * math.pi / 200"
  elseif unit == "rad" then
    factor = pi / 180
    to_rad = function(x)
      return x
    end
    arg_text = "x"
  elseif unit == "mil" then
    factor = 160 / 9
    to_rad = function(x)
      return x * pi / 3200
    end
    arg_text = "x * math.pi / 3200"
  end
  local defs = {
    {
      label = "S",
      formula = function(x)
        return log10(sin(to_rad(x)))
      end,
      formula_text = "math.log10(math.sin(" .. arg_text .. "))",
      range = {
        5.7 * factor,
        90 * factor
      },
      decades = 1,
      color = "#888",
      side = "outer",
      angle_unit = unit
    },
    {
      label = "T",
      formula = function(x)
        return log10(tan(to_rad(x)))
      end,
      formula_text = "math.log10(math.tan(" .. arg_text .. "))",
      range = {
        5.7 * factor,
        45 * factor
      },
      decades = 1,
      color = "#888",
      side = "inner",
      angle_unit = unit
    },
    {
      label = "ST",
      formula = function(x)
        return log10(sin(to_rad(x)))
      end,
      formula_text = "math.log10(math.sin(" .. arg_text .. "))",
      range = {
        0.57 * factor,
        5.7 * factor
      },
      decades = 1,
      color = "#888",
      side = "inner",
      angle_unit = unit
    }
  }
  local _accum_0 = { }
  local _len_0 = 1
  for _index_0 = 1, #defs do
    local def = defs[_index_0]
    _accum_0[_len_0] = new_scale(def)
    _len_0 = _len_0 + 1
  end
  return _accum_0
end
local BUILTIN_DEFS = {
  {
    label = "D",
    formula = function(x)
      return log10(x)
    end,
    formula_text = "math.log10(x)",
    range = {
      1,
      10
    },
    color = "#111",
    side = "outer"
  },
  {
    label = "C",
    formula = function(x)
      return log10(x)
    end,
    formula_text = "math.log10(x)",
    range = {
      1,
      10
    },
    color = "#111",
    side = "inner"
  },
  {
    label = "A",
    formula = function(x)
      return log10(x) / 2
    end,
    formula_text = "math.log10(x) / 2",
    range = {
      1,
      100
    },
    color = "#444",
    side = "inner"
  },
  {
    label = "B",
    formula = function(x)
      return log10(x) / 2
    end,
    formula_text = "math.log10(x) / 2",
    range = {
      1,
      100
    },
    color = "#444",
    side = "outer"
  },
  {
    label = "K",
    formula = function(x)
      return log10(x) / 3
    end,
    formula_text = "math.log10(x) / 3",
    range = {
      1,
      1000
    },
    color = "#666",
    side = "inner"
  },
  {
    label = "L",
    formula = function(x)
      return x
    end,
    formula_text = "x",
    range = {
      0,
      1
    },
    color = "#666",
    side = "outer"
  },
  {
    label = "sqrt",
    formula = function(x)
      return log10(sqrt(1 - 0.01 * x * x))
    end,
    formula_text = "math.log10(math.sqrt(1 - 0.01 * x * x))",
    range = {
      sqrt(99),
      0.1
    },
    color = "#c44",
    side = "outer"
  }
}
local builtin_scales = { }
for _index_0 = 1, #BUILTIN_DEFS do
  local def = BUILTIN_DEFS[_index_0]
  if def.label == "sqrt" then
    local _list_0 = trig_scales("deg")
    for _index_1 = 1, #_list_0 do
      local s = _list_0[_index_1]
      table.insert(builtin_scales, s)
    end
  end
  table.insert(builtin_scales, new_scale(def))
end
local scale_by_label
scale_by_label = function(label, list)
  if list == nil then
    list = builtin_scales
  end
  for _index_0 = 1, #list do
    local s = list[_index_0]
    if s.label == label then
      return s
    end
  end
  return nil
end
local trim_zeros
trim_zeros = function(s)
  if s:find("%.") then
    s = s:gsub("0+$", "")
    s = s:gsub("%.$", "")
  end
  return s
end
local gcd
gcd = function(a, b)
  while b ~= 0 do
    a, b = b, a % b
  end
  return a
end
local pi_fraction
pi_fraction = function(d)
  d = tonumber(d) or 0
  local p = 0
  local mult = 1
  while p < 3 and abs(d * mult - floor(d * mult + 0.5)) > 1e-9 do
    p = p + 1
    mult = pow(10, p)
  end
  local k = floor(d * mult + 0.5)
  local n = 180 * mult
  local g = gcd(k, n)
  k = k / g
  n = n / g
  if k == 0 then
    return "0"
  end
  if k == n then
    return "π"
  end
  if k == 1 then
    return "π/" .. n
  end
  return k .. "π/" .. n
end
local format_tick_label
format_tick_label = function(value, scale, deg_value)
  local text = scale.formula_text or ""
  local is_trig = (text:find("sin", 1, true)) or (text:find("tan", 1, true))
  local is_log = (text:find("log10", 1, true)) or (text:find("log(", 1, true))
  if is_trig and scale.angle_unit == "rad" and deg_value ~= nil then
    return pi_fraction(deg_value)
  elseif is_trig then
    if value < 1 then
      return string.format("%.2f", value)
    elseif value < 10 then
      return string.format("%.1f", value)
    else
      return string.format("%d", floor(value + 0.5))
    end
  elseif is_log then
    if value >= 1 then
      return string.format("%d", floor(value + 0.5))
    else
      return string.format("%.1f", value)
    end
  else
    if value >= 100 then
      return string.format("%d", floor(value + 0.5))
    elseif value >= 10 then
      return string.format("%.0f", value)
    elseif value >= 1 then
      return trim_zeros(string.format("%.1f", value))
    else
      return trim_zeros(string.format("%.2f", value))
    end
  end
end
return {
  new_scale = new_scale,
  compile_formula = compile_formula,
  format_tick_label = format_tick_label,
  is_finite = is_finite,
  log10 = log10,
  builtin_scales = builtin_scales,
  trig_scales = trig_scales,
  scale_by_label = scale_by_label
}
