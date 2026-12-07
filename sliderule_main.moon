-- sliderule_main.moon -- KOReader shell of the slide rule plugin: menu
-- entry, full-screen widget, gestures, dialogs and persistence. Every scale
-- and geometry computation lives in sliderule/; this file only wires the pure
-- model and layout to KOReader widgets.

Blitbuffer = require "ffi/blitbuffer"
ButtonDialog = require "ui/widget/buttondialog"
DataStorage = require "datastorage"
Device = require "device"
Dispatcher = require "dispatcher"
Font = require "ui/font"
Geom = require "ui/geometry"
GestureRange = require "ui/gesturerange"
InfoMessage = require "ui/widget/infomessage"
InputContainer = require "ui/widget/container/inputcontainer"
LuaSettings = require "luasettings"
MultiInputDialog = require "ui/widget/multiinputdialog"
RenderText = require "ui/rendertext"
UIManager = require "ui/uimanager"
WidgetContainer = require "ui/widget/container/widgetcontainer"
_ = require "gettext"

import floor, max from math
import new_model from require "sliderule.model"
import new_layout from require "sliderule.geometry"
import paint from require "sliderule.koreader_painter"

Screen = Device.screen
SETTINGS_NAME = "sliderule.lua"

settings_path = -> DataStorage\getSettingsDir! .. "/" .. SETTINGS_NAME

load_state = ->
  settings = LuaSettings\open settings_path!
  {
    model_data: settings\readSetting "model"
    flat: settings\readSetting("flat") == true
  }

save_state = (model, flat) ->
  settings = LuaSettings\open settings_path!
  settings\saveSetting "model", model\serialize!
  settings\saveSetting "flat", flat and true or false
  settings\flush!

-- Full-screen slide rule. InputContainer gives us the gesture dispatch
-- (ges_events / on* handlers); painting is done directly on the Blitbuffer.
SlideRuleWidget = InputContainer\extend {
  covers_fullscreen: true
  button_height: 48

  init: =>
    @dimen = Geom\new x: 0, y: 0, w: Screen\getWidth!, h: Screen\getHeight!
    @model = new_model!
    @model\restore @model_data if type(@model_data) == "table"
    @flat = @flat == true
    model = @model
    @layout = new_layout{
      width: Screen\getWidth!
      height: Screen\getHeight!
      mode: @mode!
      rings: model.rings
      cursor_angle: model.cursor_angle
      global_rotation: model.global_rotation
      min_tick_angle: model.min_tick_angle
      is_visible: (scale) -> scale ~= nil and model\visible scale.label
    }
    @button_height = Screen\scaleBySize 48
    if Device\isTouchDevice!
      range = Geom\new x: 0, y: 0, w: Screen\getWidth!, h: Screen\getHeight!
      @ges_events = {
        Pan: { GestureRange\new ges: "pan", range: range }
        HoldPan: { GestureRange\new ges: "hold_pan", range: range }
        PanRelease: { GestureRange\new ges: "pan_release", range: range }
        HoldRelease: { GestureRange\new ges: "hold_release", range: range }
        Tap: { GestureRange\new ges: "tap", range: range }
      }
    if Device\hasKeys!
      @key_events.Close = { { Device.input.group.Back } }

  mode: => if @flat then "flat" else "circular"

  -- --- painting ---------------------------------------------------------

  paintTo: (bb, x, y) =>
    width = bb\getWidth!
    height = bb\getHeight!
    @dimen = Geom\new x: x or 0, y: y or 0, w: width, h: height
    if @layout.width ~= width or @layout.height ~= height
      @layout.width = width
      @layout.height = height
      @layout\resize!
    bb\fill Blitbuffer.COLOR_WHITE
    paint bb, @layout\primitives!
    @paint_buttons bb
    @paint_readout bb

  paint_buttons: (bb) =>
    face = Font\getFace "cfont", 16
    baseline = floor(@button_height / 2) + 6
    RenderText\renderUtf8Text bb, 12, baseline, face, _("Menu"), true, false, Blitbuffer.COLOR_BLACK
    close_text = _("Close")
    size = RenderText\sizeUtf8Text 0, bb\getWidth!, face, close_text, true, false
    RenderText\renderUtf8Text bb, bb\getWidth! - size.x - 12, baseline, face,
      close_text, true, false, Blitbuffer.COLOR_BLACK
    bb\paintRect 0, @button_height, bb\getWidth!, 1, Blitbuffer.COLOR_LIGHT_GRAY

  -- Values read under the cursor, as a small panel at the bottom.
  paint_readout: (bb) =>
    reads = @model\read_at_cursor!
    return if #reads == 0
    face = Font\getFace "cfont", 14
    line_h = 20
    pad = 8
    panel_h = #reads * line_h + 2 * pad
    panel_y = bb\getHeight! - panel_h - 4
    panel_w = bb\getWidth! - 8
    bb\paintRect 4, panel_y, panel_w, panel_h, Blitbuffer.COLOR_WHITE
    bb\paintRect 4, panel_y, panel_w, 1, Blitbuffer.COLOR_BLACK
    for i, entry in ipairs reads
      text = ("%s = %.4g")\format entry.scale.label, entry.value
      baseline = panel_y + pad + i * line_h - 5
      RenderText\renderUtf8Text bb, 12, baseline, face, text, true, false, Blitbuffer.COLOR_BLACK

  -- --- gestures ---------------------------------------------------------

  drag: (x, y) =>
    unless @layout.dragging
      @layout\down x, y
    @layout\move x, y
    @pull_state!
    -- One "ui" refresh per pan event at most: the queue collapses repeated
    -- events anyway, and "ui" is the cheap e-ink waveform for this.
    UIManager\setDirty @, "ui"

  finish_drag: =>
    @layout\up!
    @pull_state!
    UIManager\setDirty @, "partial"

  -- The layout mutates ring tables in place (shared with the model); the
  -- cursor and global rotation live on both objects, so copy them back.
  pull_state: =>
    @model.cursor_angle = @layout.cursor_angle
    @model.global_rotation = @layout.global_rotation

  onPan: (arg, ges) =>
    @drag ges.pos.x, ges.pos.y
    true

  onHoldPan: (arg, ges) =>
    @drag ges.pos.x, ges.pos.y
    true

  onPanRelease: (arg, ges) =>
    @finish_drag!
    true

  onHoldRelease: (arg, ges) =>
    @finish_drag!
    true

  onTap: (arg, ges) =>
    x, y = ges.pos.x, ges.pos.y
    if @in_close_zone x, y
      UIManager\close @
    elseif @in_menu_zone x, y
      @open_menu!
    else
      @layout\down x, y
      @layout\up!
      @pull_state!
      UIManager\setDirty @, "partial"
    true

  in_menu_zone: (x, y) => x <= @dimen.w / 4 and y <= @button_height
  in_close_zone: (x, y) => x >= @dimen.w * 3 / 4 and y <= @button_height

  onShow: =>
    UIManager\setDirty @, "full"

  onClose: =>
    UIManager\close @
    true

  -- UIManager:close sends FlushSettings first: persist on every close path
  -- (our Close button, the Back key, leaving the app...).
  onFlushSettings: =>
    @save!

  save: =>
    save_state @model, @flat

  -- --- menus ------------------------------------------------------------

  open_menu: =>
    @close_menu!
    buttons = {
      { { text: _("Reset"), callback: -> @reset! } }
      { { text: @flat and _("Switch to circular mode") or _("Switch to flat mode"),
          callback: -> @toggle_mode! } }
      { { text: _("Show/hide a scale"), callback: -> @open_visibility_menu! } }
      { { text: _("Add a custom scale"), callback: -> @open_add_scale_dialog! } }
      { { text: _("Remove a custom scale"), callback: -> @open_remove_scale_menu! } }
    }
    @show_menu_dialog _("Slide rule"), buttons

  show_menu_dialog: (title, buttons) =>
    @menu_dialog = ButtonDialog\new{
      title: title
      buttons: buttons
      tap_close_callback: -> @menu_dialog = nil
    }
    UIManager\show @menu_dialog

  close_menu: =>
    if @menu_dialog
      UIManager\close @menu_dialog
      @menu_dialog = nil

  reset: =>
    @close_menu!
    @model\reset!
    @sync_layout!
    @save!
    UIManager\setDirty @, "partial"

  toggle_mode: =>
    @close_menu!
    @flat = not @flat
    @sync_layout!
    @save!
    UIManager\setDirty @, "partial"

  -- Re-point the layout at the model after a structural change (reset,
  -- restore, mode switch) and recompute its dimensions.
  sync_layout: =>
    @layout.mode = @mode!
    @layout.rings = @model.rings
    @layout.cursor_angle = @model.cursor_angle
    @layout.global_rotation = @model.global_rotation
    @layout.min_tick_angle = @model.min_tick_angle
    @layout\resize!

  open_visibility_menu: =>
    @close_menu!
    buttons = {}
    for scale in *@model\all_scales!
      visible = @model\visible scale.label
      label = scale.label
      text = (if visible then "[x] " else "[ ] ") .. label
      buttons[#buttons + 1] = { { text: text, callback: -> @toggle_visible label } }
    buttons[#buttons + 1] = { { text: _("Back"), callback: -> @open_menu! } }
    @show_menu_dialog _("Visible scales"), buttons

  toggle_visible: (label) =>
    @model\set_visible label, not @model\visible label
    @save!
    UIManager\setDirty @, "partial"
    @open_visibility_menu!

  open_add_scale_dialog: =>
    @close_menu!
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
          { text: _("Add"), callback: -> @add_scale dialog }
        }
      }
    }
    UIManager\show dialog
    dialog\onShowKeyboard!

  add_scale: (dialog) =>
    fields = dialog\getFields!
    label = fields[1]
    formula = fields[2]
    min_value = tonumber fields[3]
    max_value = tonumber fields[4]
    decades = tonumber fields[5]
    unless label and #label > 0
      UIManager\show InfoMessage\new{ text: _("The label is required.") }
      return
    unless min_value and max_value
      UIManager\show InfoMessage\new{ text: _("Minimum and maximum must be numbers.") }
      return
    opts = { label: label, formula: formula, range: { min_value, max_value } }
    opts.decades = decades if decades and decades > 0
    scale, err = @model\add_custom_scale opts
    unless scale
      UIManager\show InfoMessage\new{ text: tostring(err) }
      return
    @place_scale scale
    UIManager\close dialog
    @save!
    UIManager\setDirty @, "partial"

  -- Put a new custom scale on the first free ring edge so it is immediately
  -- drawn; ring editing itself is out of this UI's scope.
  place_scale: (scale) =>
    for ring in *@model.rings
      for side in *{ "outer", "inner" }
        unless ring[side]
          ring[side] = scale
          return true
    false

  open_remove_scale_menu: =>
    @close_menu!
    customs = @model.custom_scales
    unless #customs > 0
      UIManager\show InfoMessage\new{ text: _("No custom scale to remove.") }
      return
    buttons = {}
    for scale in *customs
      label = scale.label
      buttons[#buttons + 1] = { { text: label, callback: -> @remove_scale label } }
    buttons[#buttons + 1] = { { text: _("Back"), callback: -> @open_menu! } }
    @show_menu_dialog _("Remove a custom scale"), buttons

  remove_scale: (label) =>
    @model\remove_scale label
    @close_menu!
    @save!
    UIManager\setDirty @, "partial"
}

-- --- plugin ---------------------------------------------------------------

SlideRule = WidgetContainer\extend {
  name: "sliderule"
  is_doc_only: false

  init: =>
    Dispatcher\registerAction "sliderule_open",
      category: "none"
      event: "OpenSlideRule"
      title: _("Slide rule")
      filemanager: true
    @ui.menu\registerToMainMenu @

  addToMainMenu: (menu_items) =>
    menu_items.sliderule = {
      text: _("Slide rule")
      sorting_hint: "tools"
      callback: -> @open_rule!
    }

  open_rule: =>
    if @rule_widget
      @rule_widget\save!
      UIManager\close @rule_widget
      @rule_widget = nil
    state = load_state!
    @rule_widget = SlideRuleWidget\new{
      model_data: state.model_data
      flat: state.flat
    }
    UIManager\show @rule_widget

  onOpenSlideRule: =>
    @open_rule!
    true
}

SlideRule
