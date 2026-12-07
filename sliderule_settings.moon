-- sliderule_settings.moon -- TouchMenu entries for every slide rule setting,
-- shared by the plugin's Tools entry and the viewer's top menu. All actions go
-- through a small context interface provided by the caller:
--
--   ctx.get_model() -> model
--   ctx.get_flat() -> boolean
--   ctx.set_flat(flat)
--   ctx.save()                  -- persist the current state
--   ctx.place_scale(scale)      -- optional: put a new scale on a ring
--
-- No scale formula nor geometry computation happens here.

MultiInputDialog = require "ui/widget/multiinputdialog"
InfoMessage = require "ui/widget/infomessage"
UIManager = require "ui/uimanager"

import _ from require "sliderule_i18n"

show_error = (text) ->
  UIManager\show InfoMessage\new{ text: tostring text }

add_scale = (ctx, dialog, on_change) ->
  fields = dialog\getFields!
  label = fields[1]
  formula = fields[2]
  min_value = tonumber fields[3]
  max_value = tonumber fields[4]
  decades = tonumber fields[5]
  unless label and #label > 0
    show_error _("The label is required.")
    return
  unless min_value and max_value
    show_error _("Minimum and maximum must be numbers.")
    return
  opts = { label: label, formula: formula, range: { min_value, max_value } }
  opts.decades = decades if decades and decades > 0
  model = ctx.get_model!
  scale, err = model\add_custom_scale opts
  unless scale
    show_error err
    return
  ctx.place_scale scale if ctx.place_scale
  UIManager\close dialog
  ctx.save!
  on_change "layout" if on_change

show_add_scale_dialog = (ctx, on_change) ->
  dialog = nil
  dialog = MultiInputDialog\new{
    title: _("Add a custom scale")
    fields: {
      { description: _("Label"), text: "" }
      { description: _("Formula in x (Lua, math.*)"), text: "math.log10(x)" }
      { description: _("Minimum"), input_type: "number", text: "1" }
      { description: _("Maximum"), input_type: "number", text: "10" }
      { description: _("Decades (empty: automatic)"), input_type: "number", text: "" }
    }
    buttons: {
      {
        { text: _("Cancel"), id: "close", callback: -> UIManager\close dialog }
        { text: _("Add"), callback: -> add_scale ctx, dialog, on_change }
      }
    }
  }
  UIManager\show dialog
  dialog\onShowKeyboard!

-- One checkbox per known scale (built-ins and custom ones), reading the live
-- model so the checkmark always matches the current visibility.
visibility_items = (ctx, on_change) ->
  items = {}
  model = ctx.get_model!
  for scale in *model\all_scales!
    label = scale.label
    table.insert items, {
      text: label
      checked_func: ->
        current = ctx.get_model!
        current\visible label
      callback: ->
        current = ctx.get_model!
        current\set_visible label, not current\visible label
        ctx.save!
        on_change "layout" if on_change
    }
  items

remove_items = (ctx, on_change) ->
  items = {}
  model = ctx.get_model!
  for scale in *model.custom_scales
    label = scale.label
    table.insert items, {
      text: label
      callback: ->
        current = ctx.get_model!
        current\remove_scale label
        ctx.save!
        on_change "layout" if on_change
    }
  if #items == 0
    items = { { text: _("No custom scale to remove"), enabled: false } }
  items

-- Every label goes through sliderule_i18n as an English msgid: the module
-- supplies the French text when KOReader runs in French, otherwise gettext's
-- catalog (or the msgid itself) is shown. Never hardcode a French label here.

menu_items = (on_change, ctx) ->
  on_change = (->) unless on_change
  {
    {
      text: _("Reset")
      callback: ->
        model = ctx.get_model!
        model\reset!
        ctx.save!
        on_change "layout"
    }
    {
      text: _("Circular mode")
      checked_func: -> not (ctx.get_flat!)
      callback: ->
        ctx.set_flat not (ctx.get_flat!)
        on_change "layout"
    }
    {
      text: _("Visible scales")
      sub_item_table: visibility_items ctx, on_change
    }
    {
      text: _("Add a custom scale…")
      callback: -> show_add_scale_dialog ctx, on_change
    }
    {
      text: _("Remove a custom scale")
      sub_item_table: remove_items ctx, on_change
    }
  }

return {
  :menu_items
}
