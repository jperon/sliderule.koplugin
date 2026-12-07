local MultiInputDialog = require("ui/widget/multiinputdialog")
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
local visibility_items
visibility_items = function(ctx, on_change)
  local items = { }
  local model = ctx.get_model()
  local _list_0 = model:all_scales()
  for _index_0 = 1, #_list_0 do
    local scale = _list_0[_index_0]
    local label = scale.label
    table.insert(items, {
      text = label,
      checked_func = function()
        local current = ctx.get_model()
        return current:visible(label)
      end,
      callback = function()
        local current = ctx.get_model()
        current:set_visible(label, not current:visible(label))
        ctx.save()
        if on_change then
          return on_change("layout")
        end
      end
    })
  end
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
      text = _("Visible scales"),
      sub_item_table = visibility_items(ctx, on_change)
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
