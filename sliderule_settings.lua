local MultiInputDialog = require("ui/widget/multiinputdialog")
local InputDialog = require("ui/widget/inputdialog")
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local _
_ = require("sliderule_i18n")._
local show_error
show_error = function(text)
  return UIManager:show(InfoMessage:new({
    text = tostring(text)
  }))
end
local add_scale
add_scale = function(ctx, dialog, on_change)
  local fields = dialog:getFields()
  local label = fields[1]
  local formula = fields[2]
  local min_value = tonumber(fields[3])
  local max_value = tonumber(fields[4])
  local decades = tonumber(fields[5])
  if not (label and #label > 0) then
    show_error(_("The label is required."))
    return 
  end
  if not (min_value and max_value) then
    show_error(_("Minimum and maximum must be numbers."))
    return 
  end
  local opts = {
    label = label,
    formula = formula,
    range = {
      min_value,
      max_value
    }
  }
  if decades and decades > 0 then
    opts.decades = decades
  end
  local model = ctx.get_model()
  local scale, err = model:add_custom_scale(opts)
  if not (scale) then
    show_error(err)
    return 
  end
  if ctx.place_scale then
    ctx.place_scale(scale)
  end
  UIManager:close(dialog)
  ctx.save()
  if on_change then
    return on_change("layout")
  end
end
local show_add_scale_dialog
show_add_scale_dialog = function(ctx, on_change)
  local dialog = nil
  dialog = MultiInputDialog:new({
    title = _("Add a custom scale"),
    fields = {
      {
        description = _("Label"),
        text = ""
      },
      {
        description = _("Formula in x (Lua, math.*)"),
        text = "math.log10(x)"
      },
      {
        description = _("Minimum"),
        input_type = "number",
        text = "1"
      },
      {
        description = _("Maximum"),
        input_type = "number",
        text = "10"
      },
      {
        description = _("Decades (empty: automatic)"),
        input_type = "number",
        text = ""
      }
    },
    buttons = {
      {
        {
          text = _("Cancel"),
          id = "close",
          callback = function()
            return UIManager:close(dialog)
          end
        },
        {
          text = _("Add"),
          callback = function()
            return add_scale(ctx, dialog, on_change)
          end
        }
      }
    }
  })
  UIManager:show(dialog)
  return dialog:onShowKeyboard()
end
local ring_scale_items
ring_scale_items = function(ctx, on_change, ring_index, side)
  local items = { }
  table.insert(items, {
    text = _("None"),
    radio = true,
    checked_func = function()
      local ring = ctx.get_model().rings[ring_index]
      return ring ~= nil and ring[side] == nil
    end,
    callback = function()
      local model = ctx.get_model()
      model:set_ring_scale(ring_index, side, nil)
      ctx.save()
      if on_change then
        return on_change("layout")
      end
    end
  })
  local _list_0 = ctx.get_model():all_scales()
  for _index_0 = 1, #_list_0 do
    local scale = _list_0[_index_0]
    local label = scale.label
    table.insert(items, {
      text = label,
      radio = true,
      checked_func = function()
        local ring = ctx.get_model().rings[ring_index]
        return ring ~= nil and ring[side] ~= nil and ring[side].label == label
      end,
      callback = function()
        local model = ctx.get_model()
        model:set_ring_scale(ring_index, side, label)
        ctx.save()
        if on_change then
          return on_change("layout")
        end
      end
    })
  end
  return items
end
local GROUP_LABELS = {
  A = "Group A",
  B = "Group B",
  C = "Group C",
  D = "Group D"
}
local group_items
group_items = function(ctx, on_change, ring_index)
  local items = { }
  local current
  current = function()
    local ring = ctx.get_model().rings[ring_index]
    return ring and ring.group or nil
  end
  table.insert(items, {
    text = _("None"),
    checked_func = function()
      return current() == nil
    end,
    callback = function()
      local model = ctx.get_model()
      model:set_ring_group(ring_index, nil)
      ctx.save()
      if on_change then
        return on_change("layout")
      end
    end
  })
  local _list_0 = {
    "A",
    "B",
    "C",
    "D"
  }
  for _index_0 = 1, #_list_0 do
    local name = _list_0[_index_0]
    local group_name = name
    table.insert(items, {
      text = _(GROUP_LABELS[group_name]),
      checked_func = function()
        return current() == group_name
      end,
      callback = function()
        local model = ctx.get_model()
        model:set_ring_group(ring_index, group_name)
        ctx.save()
        if on_change then
          return on_change("layout")
        end
      end
    })
  end
  return items
end
local ring_edit_items
ring_edit_items = function(ctx, on_change, ring_index)
  return {
    {
      text = _("Inner scale"),
      sub_item_table_func = function()
        return ring_scale_items(ctx, on_change, ring_index, "inner")
      end
    },
    {
      text = _("Outer scale"),
      sub_item_table_func = function()
        return ring_scale_items(ctx, on_change, ring_index, "outer")
      end
    },
    {
      text = _("Movable"),
      checked_func = function()
        local ring = ctx.get_model().rings[ring_index]
        return ring ~= nil and ring.rotatable
      end,
      callback = function()
        local model = ctx.get_model()
        local ring = model.rings[ring_index]
        if not (ring) then
          return 
        end
        model:set_ring_rotatable(ring_index, not ring.rotatable)
        ctx.save()
        if on_change then
          return on_change("layout")
        end
      end
    },
    {
      text = _("Group"),
      sub_item_table_func = function()
        return group_items(ctx, on_change, ring_index)
      end
    },
    {
      text = _("Remove ring"),
      callback = function()
        local model = ctx.get_model()
        model:remove_ring(ring_index)
        ctx.save()
        if on_change then
          return on_change("layout")
        end
      end
    }
  }
end
local ring_entry
ring_entry = function(ctx, on_change, index)
  return {
    text_func = function()
      local ring = ctx.get_model().rings[index]
      if not (ring) then
        return _("Ring")
      end
      local inner = ring.inner and ring.inner.label or "–"
      local outer = ring.outer and ring.outer.label or "–"
      local state = ring.rotatable and _("movable") or _("fixed")
      if ring.group then
        local title = _("Ring %d: %s / %s (%s, %s)")
        return title:format(index, inner, outer, state, ring.group)
      else
        local title = _("Ring %d: %s / %s (%s)")
        return title:format(index, inner, outer, state)
      end
    end,
    sub_item_table_func = function()
      return ring_edit_items(ctx, on_change, index)
    end
  }
end
local ring_items
ring_items = function(ctx, on_change)
  local items = { }
  local model = ctx.get_model()
  for index = #model.rings, 1, -1 do
    table.insert(items, ring_entry(ctx, on_change, index))
  end
  table.insert(items, {
    text = _("Add a ring"),
    callback = function()
      model = ctx.get_model()
      model:add_ring()
      ctx.save()
      if on_change then
        return on_change("layout")
      end
    end
  })
  return items
end
local remove_items
remove_items = function(ctx, on_change)
  local items = { }
  local model = ctx.get_model()
  local _list_0 = model.custom_scales
  for _index_0 = 1, #_list_0 do
    local scale = _list_0[_index_0]
    local label = scale.label
    table.insert(items, {
      text = label,
      callback = function()
        local current = ctx.get_model()
        current:remove_scale(label)
        ctx.save()
        if on_change then
          return on_change("layout")
        end
      end
    })
  end
  if #items == 0 then
    items = {
      {
        text = _("No custom scale to remove"),
        enabled = false
      }
    }
  end
  return items
end
local ANGLE_UNIT_LABELS = {
  {
    "deg",
    "Degrees"
  },
  {
    "grad",
    "Grads"
  },
  {
    "rad",
    "Radians"
  },
  {
    "mil",
    "Mils"
  }
}
local angle_unit_items
angle_unit_items = function(ctx, on_change)
  local items = { }
  for _index_0 = 1, #ANGLE_UNIT_LABELS do
    local entry = ANGLE_UNIT_LABELS[_index_0]
    local unit = entry[1]
    table.insert(items, {
      text = _(entry[2]),
      checked_func = function()
        return ctx.get_model().angle_unit == unit
      end,
      callback = function()
        local model = ctx.get_model()
        model:set_angle_unit(unit)
        ctx.save()
        if on_change then
          return on_change("layout")
        end
      end
    })
  end
  return items
end
local show_save_preset_dialog
show_save_preset_dialog = function(ctx)
  local dialog = nil
  local commit
  commit = function(name)
    UIManager:close(dialog)
    return ctx.save_preset(name)
  end
  local save
  save = function()
    local name = (dialog:getInputText() or ""):match("^%s*(.-)%s*$")
    if name == "" then
      show_error(_("The label is required."))
      return 
    end
    local exists = false
    local _list_0 = ctx.list_presets()
    for _index_0 = 1, #_list_0 do
      local preset_name = _list_0[_index_0]
      if preset_name == name then
        exists = true
      end
    end
    if exists then
      return UIManager:show(ConfirmBox:new({
        text = _("Overwrite?"),
        ok_callback = function()
          return commit(name)
        end
      }))
    else
      return commit(name)
    end
  end
  dialog = InputDialog:new({
    title = _("Named settings"),
    description = _("Name"),
    input = "",
    buttons = {
      {
        {
          text = _("Cancel"),
          id = "close",
          callback = function()
            return UIManager:close(dialog)
          end
        },
        {
          text = _("Save"),
          is_enter_default = true,
          callback = save
        }
      }
    }
  })
  UIManager:show(dialog)
  return dialog:onShowKeyboard()
end
local named_settings_items
named_settings_items = function(ctx)
  local items = {
    {
      text = _("Save current settings…"),
      callback = function()
        return show_save_preset_dialog(ctx)
      end
    }
  }
  local _list_0 = ctx.list_presets()
  for _index_0 = 1, #_list_0 do
    local name = _list_0[_index_0]
    local preset_name = name
    table.insert(items, {
      text = preset_name,
      sub_item_table_func = function()
        return {
          {
            text = _("Load"),
            callback = function()
              return ctx.load_preset(preset_name)
            end
          },
          {
            text = _("Delete"),
            callback = function()
              return UIManager:show(ConfirmBox:new({
                text = _("Delete this preset?"),
                ok_callback = function()
                  return ctx.delete_preset(preset_name)
                end
              }))
            end
          }
        }
      end
    })
  end
  return items
end
local menu_items
menu_items = function(on_change, ctx)
  if not (on_change) then
    on_change = (function() end)
  end
  return {
    {
      text = _("Reset"),
      callback = function()
        local model = ctx.get_model()
        model:reset()
        ctx.save()
        return on_change("layout")
      end
    },
    {
      text = _("Circular mode"),
      checked_func = function()
        return not (ctx.get_flat())
      end,
      callback = function()
        ctx.set_flat(not (ctx.get_flat()))
        return on_change("layout")
      end
    },
    {
      text = _("Angle unit"),
      sub_item_table_func = function()
        return angle_unit_items(ctx, on_change)
      end
    },
    {
      text = _("Named settings"),
      sub_item_table_func = function()
        return named_settings_items(ctx)
      end
    },
    {
      text = _("Rings"),
      sub_item_table_func = function()
        return ring_items(ctx, on_change)
      end
    },
    {
      text = _("Add a custom scale…"),
      callback = function()
        return show_add_scale_dialog(ctx, on_change)
      end
    },
    {
      text = _("Remove a custom scale"),
      sub_item_table = remove_items(ctx, on_change)
    }
  }
end
return {
  menu_items = menu_items
}
