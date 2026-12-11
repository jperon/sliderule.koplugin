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
InputDialog = require "ui/widget/inputdialog"
ConfirmBox = require "ui/widget/confirmbox"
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

-- One radio entry per scale (built-ins and custom ones), plus "None", for
-- one edge of one ring. Rings reference a scale by its label, so the same
-- scale may sit on several rings at once.
ring_scale_items = (ctx, on_change, ring_index, side) ->
  items = {}
  table.insert items, {
    text: _("None")
    radio: true
    checked_func: ->
      ring = ctx.get_model!.rings[ring_index]
      ring ~= nil and ring[side] == nil
    callback: ->
      model = ctx.get_model!
      model\set_ring_scale ring_index, side, nil
      ctx.save!
      on_change "layout" if on_change
  }
  for scale in *ctx.get_model!\all_scales!
    label = scale.label
    table.insert items, {
      text: label
      radio: true
      checked_func: ->
        ring = ctx.get_model!.rings[ring_index]
        ring ~= nil and ring[side] ~= nil and ring[side].label == label
      callback: ->
        model = ctx.get_model!
        model\set_ring_scale ring_index, side, label
        ctx.save!
        on_change "layout" if on_change
    }
  items

-- Group menu labels, kept as static msgids for translation.
GROUP_LABELS = { A: "Group A", B: "Group B", C: "Group C", D: "Group D" }

-- Sub-menu of one ring's group: "None" detaches it, A..D attaches it.
-- Members of a group share a single rotatable flag.
group_items = (ctx, on_change, ring_index) ->
  items = {}
  current = ->
    ring = ctx.get_model!.rings[ring_index]
    ring and ring.group or nil
  table.insert items, {
    text: _("None")
    checked_func: -> current() == nil
    callback: ->
      model = ctx.get_model!
      model\set_ring_group ring_index, nil
      ctx.save!
      on_change "layout" if on_change
  }
  for name in *{ "A", "B", "C", "D" }
    group_name = name
    table.insert items, {
      text: _(GROUP_LABELS[group_name])
      checked_func: -> current() == group_name
      callback: ->
        model = ctx.get_model!
        model\set_ring_group ring_index, group_name
        ctx.save!
        on_change "layout" if on_change
    }
  items

-- Sub-menu of one ring: its two scale slots, its rotatable flag and its
-- removal. The scale lists are rebuilt each time the sub-menu opens, so a
-- just-added custom scale shows up without closing the menu.
ring_edit_items = (ctx, on_change, ring_index) ->
  {
    {
      text: _("Inner scale")
      sub_item_table_func: -> ring_scale_items ctx, on_change, ring_index, "inner"
    }
    {
      text: _("Outer scale")
      sub_item_table_func: -> ring_scale_items ctx, on_change, ring_index, "outer"
    }
    {
      text: _("Movable")
      checked_func: ->
        ring = ctx.get_model!.rings[ring_index]
        ring ~= nil and ring.rotatable
      callback: ->
        model = ctx.get_model!
        ring = model.rings[ring_index]
        return unless ring
        model\set_ring_rotatable ring_index, not ring.rotatable
        ctx.save!
        on_change "layout" if on_change
    }
    {
      text: _("Group")
      sub_item_table_func: -> group_items ctx, on_change, ring_index
    }
    {
      text: _("Remove ring")
      callback: ->
        model = ctx.get_model!
        model\remove_ring ring_index
        ctx.save!
        on_change "layout" if on_change
    }
  }

-- Rings are listed outside-in, the way they are drawn, while the model
-- stores them inside-out: walk it backwards. Titles go through text_func so
-- they follow the model while the menu stays open.
ring_entry = (ctx, on_change, index) ->
  {
    text_func: ->
      ring = ctx.get_model!.rings[index]
      return _("Ring") unless ring
      inner = ring.inner and ring.inner.label or "–"
      outer = ring.outer and ring.outer.label or "–"
      state = ring.rotatable and _("movable") or _("fixed")
      if ring.group
        title = _("Ring %d: %s / %s (%s, %s)")
        title\format index, inner, outer, state, ring.group
      else
        title = _("Ring %d: %s / %s (%s)")
        title\format index, inner, outer, state
    sub_item_table_func: -> ring_edit_items ctx, on_change, index
  }

ring_items = (ctx, on_change) ->
  items = {}
  model = ctx.get_model!
  for index = #model.rings, 1, -1
    table.insert items, ring_entry ctx, on_change, index
  table.insert items, {
    text: _("Add a ring")
    callback: ->
      model = ctx.get_model!
      model\add_ring!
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

-- Angle unit of the trig scales: one checkable entry per unit.
ANGLE_UNIT_LABELS = { { "deg", "Degrees" }, { "grad", "Grads" }, { "rad", "Radians" }, { "mil", "Mils" } }

angle_unit_items = (ctx, on_change) ->
  items = {}
  for entry in *ANGLE_UNIT_LABELS
    unit = entry[1]
    table.insert items, {
      text: _(entry[2])
      checked_func: -> ctx.get_model!.angle_unit == unit
      callback: ->
        model = ctx.get_model!
        model\set_angle_unit unit
        ctx.save!
        on_change "layout" if on_change
    }
  items

-- Ask for a preset name and store the current state under it. The name is
-- trimmed and must not be empty; an existing name is only replaced after a
-- confirmation.
show_save_preset_dialog = (ctx) ->
  dialog = nil
  commit = (name) ->
    UIManager\close dialog
    ctx.save_preset name
  save = ->
    name = (dialog\getInputText! or "")\match "^%s*(.-)%s*$"
    if name == ""
      show_error _("The label is required.")
      return
    exists = false
    for preset_name in *ctx.list_presets!
      exists = true if preset_name == name
    if exists
      UIManager\show ConfirmBox\new{
        text: _("Overwrite?")
        ok_callback: -> commit name
      }
    else
      commit name
  dialog = InputDialog\new{
    title: _("Named settings")
    description: _("Name")
    input: ""
    buttons: {
      {
        { text: _("Cancel"), id: "close", callback: -> UIManager\close dialog }
        { text: _("Save"), is_enter_default: true, callback: save }
      }
    }
  }
  UIManager\show dialog
  dialog\onShowKeyboard!

-- Named settings sub-menu: save the current state, then one entry per preset
-- (alphabetical) offering Load or Delete. sub_item_table_func rebuilds it each
-- time it opens, so the list always reflects the saved presets.
named_settings_items = (ctx) ->
  items = {
    {
      text: _("Save current settings…")
      callback: -> show_save_preset_dialog ctx
    }
  }
  for name in *ctx.list_presets!
    preset_name = name
    table.insert items, {
      text: preset_name
      sub_item_table_func: ->
        {
          {
            text: _("Load")
            callback: -> ctx.load_preset preset_name
          }
          {
            text: _("Delete")
            callback: ->
              UIManager\show ConfirmBox\new{
                text: _("Delete this preset?")
                ok_callback: -> ctx.delete_preset preset_name
              }
          }
        }
    }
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
      text: _("Angle unit")
      sub_item_table_func: -> angle_unit_items ctx, on_change
    }
    {
      text: _("Named settings")
      sub_item_table_func: -> named_settings_items ctx
    }
    {
      text: _("Rings")
      sub_item_table_func: -> ring_items ctx, on_change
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
