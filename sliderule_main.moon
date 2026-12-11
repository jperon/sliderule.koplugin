-- sliderule_main.moon -- KOReader shell of the slide rule plugin: menu
-- entry, full-screen widget, gestures, dialogs and persistence. Every scale
-- and geometry computation lives in sliderule/; this file only wires the pure
-- model and layout to KOReader widgets.

Blitbuffer = require "ffi/blitbuffer"
CenterContainer = require "ui/widget/container/centercontainer"
DataStorage = require "datastorage"
Device = require "device"
Dispatcher = require "dispatcher"
Font = require "ui/font"
Geom = require "ui/geometry"
GestureRange = require "ui/gesturerange"
InputContainer = require "ui/widget/container/inputcontainer"
LuaSettings = require "luasettings"
RenderText = require "ui/rendertext"
Settings = require "sliderule_settings"
TextWidget = require "ui/widget/textwidget"
Time = require "ui/time"
TouchMenu = require "ui/widget/touchmenu"
UIManager = require "ui/uimanager"
WidgetContainer = require "ui/widget/container/widgetcontainer"

import _ from require "sliderule_i18n"
import ceil, floor, max, min from math
import new_model from require "sliderule.model"
import new_layout from require "sliderule.geometry"
import paint from require "sliderule.koreader_painter"

Screen = Device.screen
SETTINGS_NAME = "sliderule.lua"

DEFAULT_MENU_ZONE = {x: 0, y: 0, w: 1, h: 1 / 8}
DEFAULT_MENU_ZONE_EXT = {x: 1 / 4, y: 0, w: 2 / 4, h: 1 / 5}

-- While a drag is active, pan events only update the layout state: at most one
-- light repaint is queued per LIGHT_REPAINT_INTERVAL seconds (UIManager:scheduleIn
-- takes seconds). The release cancels it and paints the full rule once.
LIGHT_REPAINT_INTERVAL = 0.08

-- A quick pan ends as a swipe instead of a pan_release (gesturedetector.lua,
-- Contact:handleSwipe), and a device may lose the release event entirely.
-- Without a net, layout.dragging would stay set and only the light preview
-- would ever be painted: after this many seconds without a pan event, the
-- drag is finished so the full rule is rendered.
DRAG_STALE_TIMEOUT = 0.5

-- Decision for one light repaint tick, kept pure so it can be unit-tested
-- without KOReader: "finish" when the drag has been idle for longer than
-- stale_timeout (the release was lost), "paint" when a pan moved the drag
-- since the last light repaint, "wait" otherwise. idle is the number of
-- seconds since the last activity (pan or paint), or nil when none is known.
decide_light_paint = (pan_since_paint, idle, stale_timeout = DRAG_STALE_TIMEOUT) ->
  return "finish" if idle and idle > stale_timeout
  return "paint" if pan_since_paint
  "wait"

-- KOReader's own menu tap zones, as ratios of the screen. They are read from
-- G_defaults at runtime so a user who customised them in "Advanced settings"
-- gets the same reach as in the reader. The fallbacks are KOReader's defaults.
read_menu_zone = (key, fallback) ->
  defaults = _G.G_defaults
  if type(defaults) == "table" and type(defaults.readSetting) == "function"
    zone = defaults\readSetting key
    return zone if type(zone) == "table" and zone.x and zone.y and zone.w and zone.h
  -- Host-side tests (and older frontends without luadefaults) use the plain
  -- defaults table; the runtime plugin always has G_defaults from reader.lua.
  ok, builtin = pcall require, "defaults"
  return builtin[key] if ok and type(builtin) == "table" and type(builtin[key]) == "table"
  fallback

menu_zones = ->
  {
    read_menu_zone "DTAP_ZONE_MENU", DEFAULT_MENU_ZONE
    read_menu_zone "DTAP_ZONE_MENU_EXT", DEFAULT_MENU_ZONE_EXT
  }

-- Put a new custom scale on the first free ring edge so it is immediately
-- drawn; the ring menu can move it afterwards.
place_first_free = (model, scale) ->
  for ring in *model.rings
    for side in *{ "outer", "inner" }
      unless ring[side]
        ring[side] = scale
        return true
  false

settings_path = -> DataStorage\getSettingsDir! .. "/" .. SETTINGS_NAME

load_state = ->
  settings = LuaSettings\open settings_path!
  presets = settings\readSetting "presets"
  {
    model_data: settings\readSetting "model"
    flat: settings\readSetting("flat") == true
    -- Named settings: presets[name] = { model: <serialized model>, flat: <bool> }.
    presets: type(presets) == "table" and presets or {}
  }

save_state = (model, flat, presets) ->
  settings = LuaSettings\open settings_path!
  settings\saveSetting "model", model\serialize!
  settings\saveSetting "flat", flat and true or false
  settings\saveSetting "presets", presets if presets ~= nil
  settings\flush!

-- --- orientation helpers ---------------------------------------------------

-- Some Android e-readers ignore the requested orientation (the system forces
-- NOSENSOR): the native path changes nothing and Screen:getRotationMode never
-- moves. On those, rotate the blitbuffer ourselves like KOReader does on Linux
-- e-ink devices.
force_software_rotation = ->
  return false unless Device\isAndroid!
  ok, android = pcall require, "android"
  return false unless ok and android and android.hasNativeRotation
  ok, native = pcall android.hasNativeRotation
  ok and native == true

rotate_screen = (mode) ->
  if force_software_rotation!
    -- framebuffer_android:setRotationMode would ask the system again. Call
    -- the generic framebuffer method it falls back to without native
    -- rotation: Screen.parent is the Android framebuffer itself, so reach
    -- the generic class directly.
    require("ffi/framebuffer").setRotationMode Screen, mode
  else
    Screen\setRotationMode mode
  mode

-- Rotation used by the layout and the touch translation. On Android the
-- native orientation can stay 0 even after a successful request, so read the
-- software rotation (cur_rotation_mode) instead of getRotationMode.
software_rotation = ->
  mode = Screen.cur_rotation_mode
  if mode == nil then Screen\getRotationMode! else mode

-- Full-screen slide rule. InputContainer gives us the gesture dispatch
-- (ges_events / on* handlers); painting is done directly on the Blitbuffer.
SlideRuleWidget = InputContainer\extend {
  covers_fullscreen: true

  init: =>
    @dimen = Geom\new x: 0, y: 0, w: Screen\getWidth!, h: Screen\getHeight!
    -- The landscape toggle is temporary: remember the current rotation so
    -- closing the rule puts the screen back the way it was found.
    @original_rotation = software_rotation!
    @rotation_restored = false
    @menu_zones = menu_zones!
    @top_menu = nil
    @top_menu_container = nil
    @last_top_tab = 1
    @light_paint_pending = false
    @last_light_paint = nil
    @last_paint_end = nil
    @pan_since_paint = false
    -- UIManager calls scheduled actions as plain functions: keep one stable
    -- wrapper per widget so unschedule can find it again.
    @light_paint_task = -> @light_paint_tick!
    @model = new_model!
    @model\restore @model_data if type(@model_data) == "table"
    @flat = @flat == true
    @presets = type(@presets) == "table" and @presets or {}
    model = @model
    @layout = new_layout{
      width: Screen\getWidth!
      height: Screen\getHeight!
      mode: @mode!
      rings: model.rings
      cursor_angle: model.cursor_angle
      global_rotation: model.global_rotation
      min_tick_angle: model.min_tick_angle
      -- The reference caps flat bands at 110 CSS px; scale that to this
      -- screen's size instead of a fixed pixel count.
      band_height_cap: Screen\scaleBySize 110
      -- Real glyph widths: the painter draws with Font\getFace sized by the
      -- screen density, so counting characters would badly under-estimate
      -- the labels on the device.
      measure_text: (text, size) ->
        face = Font\getFace "cfont", max(8, floor(size))
        RenderText\sizeUtf8Text(0, Screen\getWidth!, face, text, true, false).x
    }
    @sync_gestures!
    if Device\hasKeys!
      @key_events = {
        Close: { { Device.input.group.Back } }
      }
      menu_group = Device.input.group.Menu
      @key_events.Menu = { { menu_group } } if menu_group

  mode: => if @flat then "flat" else "circular"

  -- --- painting ---------------------------------------------------------

  paintTo: (bb, x, y) =>
    width = bb\getWidth!
    height = bb\getHeight!
    @dimen = Geom\new x: x or 0, y: y or 0, w: width, h: height
    -- Reserve the readout band at the bottom before laying the rule out, so
    -- the rings or the flat bands use the remaining height instead of being
    -- painted over by the panel.
    band = @readout_band_height width, height
    if @layout.width ~= width or @layout.height ~= height or @layout.bottom_inset ~= band
      @layout.width = width
      @layout.height = height
      @layout.bottom_inset = band
      @layout\resize!
    bb\fill Blitbuffer.COLOR_WHITE
    -- During a drag only the fast preview is painted; the release triggers
    -- one full render with the final position.
    paint bb, @layout\primitives{ light: @layout.dragging and true or false }
    @paint_readout bb
    -- Stamped after the paint, not before: while it runs, no event is handled,
    -- so the pans received meanwhile are only delivered once it ends.
    @last_paint_end = Time.now!

  -- --- readout ----------------------------------------------------------

  -- Real line height and baseline of the readout font, measured through
  -- TextWidget (RenderText only gives glyph extents, not the line box).
  readout_line_metrics: =>
    unless @readout_line_h
      face = Font\getFace "cfont", 14
      probe = TextWidget\new{ text: "D = 0.000", face: face }
      @readout_line_h = probe\getSize!.h
      @readout_baseline = probe\getBaseline!
      probe\free!
    @readout_line_h, @readout_baseline

  -- Text of one readout entry, shared by the width measurement and the paint.
  readout_text: (entry) => ("%s = %.4g")\format entry.scale.label, entry.value

  -- Panel layout for the values read under the cursor: as many reads per
  -- line as the width allows, and more columns when the lines would not fit.
  readout_geometry: (width, height) =>
    reads = @model\read_at_cursor!
    return nil if #reads == 0
    line_h, baseline = @readout_line_metrics!
    face = Font\getFace "cfont", 14
    pad = 8
    gap = 16
    panel_w = width - 8
    text_max_w = 0
    for entry in *reads
      text_w = RenderText\sizeUtf8Text(0, panel_w - 2 * pad, face, @readout_text(entry), true, false).x
      text_max_w = max text_max_w, text_w
    -- Never let the readout eat more than 40 % of the screen.
    max_lines = max 1, floor((height * 0.4 - 2 * pad) / line_h)
    columns = max 1, min(#reads, floor((panel_w - 2 * pad + gap) / (text_max_w + gap)))
    lines = ceil #reads / columns
    while lines > max_lines
      columns += 1
      lines = ceil #reads / columns
    {
      reads: reads
      line_h: line_h
      baseline: baseline
      lines: lines
      columns: columns
      pad: pad
      panel_w: panel_w
      panel_h: lines * line_h + 2 * pad
      panel_y: height - (lines * line_h + 2 * pad) - 4
      column_w: (panel_w - 2 * pad) / columns
    }

  readout_band_height: (width, height) =>
    geom = @readout_geometry width, height
    if geom then geom.panel_h + 4 else 0

  -- Values read under the cursor, as a small panel at the bottom.
  paint_readout: (bb) =>
    geom = @readout_geometry bb\getWidth!, bb\getHeight!
    return unless geom
    face = Font\getFace "cfont", 14
    bb\paintRect 4, geom.panel_y, geom.panel_w, geom.panel_h, Blitbuffer.COLOR_WHITE
    bb\paintRect 4, geom.panel_y, geom.panel_w, 1, Blitbuffer.COLOR_BLACK
    for i, entry in ipairs geom.reads
      row = floor (i - 1) / geom.columns
      column = (i - 1) % geom.columns
      x = 4 + geom.pad + column * geom.column_w
      y = geom.panel_y + geom.pad + row * geom.line_h + geom.baseline
      RenderText\renderUtf8Text bb, x, y, face, @readout_text(entry), true, false,
        Blitbuffer.COLOR_BLACK, floor geom.column_w
    true

  -- --- gestures ---------------------------------------------------------

  -- Gesture ranges cover the whole screen: rebuild them after a rotation so
  -- the rule stays fully reachable in the new orientation.
  sync_gestures: =>
    return unless Device\isTouchDevice!
    range = Geom\new x: 0, y: 0, w: @dimen.w, h: @dimen.h
    @ges_events = {
      Pan: { GestureRange\new ges: "pan", range: range }
      HoldPan: { GestureRange\new ges: "hold_pan", range: range }
      PanRelease: { GestureRange\new ges: "pan_release", range: range }
      HoldRelease: { GestureRange\new ges: "hold_release", range: range }
      Swipe: { GestureRange\new ges: "swipe", range: range }
      Tap: { GestureRange\new ges: "tap", range: range }
    }

  drag: (x, y) =>
    unless @layout.dragging
      return if @ignore_pan
      -- The top strip belongs to KOReader's menu: a pan starting there does
      -- not rotate anything (until it is released).
      if @in_menu_zone x, y
        @ignore_pan = true
        return
      @layout\down x, y
      -- A fresh gesture paints its first preview immediately.
      @last_light_paint = nil
    -- Remember when a pan last moved the drag: light_paint_tick uses it to
    -- spot a drag whose release event never arrived.
    @layout.dragging.last_pan = Time.now!
    @layout\move x, y
    -- A pan really moved the drag: the next light tick may repaint once.
    @pan_since_paint = true
    @pull_state!
    -- A pan event is cheap state only: the pending light repaint, at most one
    -- per LIGHT_REPAINT_INTERVAL, reads the latest position when it runs.
    @request_light_paint!

  -- Coalesce pan events into one queued light repaint. UIManager tasks are
  -- scheduled in seconds; Time.now() is KOReader's monotonic clock
  -- (frontend/ui/time.lua:300) and Time.to_s() converts an fts back to seconds.
  request_light_paint: =>
    return if @light_paint_pending
    delay = 0
    if @last_light_paint
      elapsed = Time.to_s(Time.since(@last_light_paint))
      delay = max 0, LIGHT_REPAINT_INTERVAL - elapsed
    @light_paint_pending = true
    UIManager\scheduleIn delay, @light_paint_task

  light_paint_tick: =>
    @light_paint_pending = false
    @last_light_paint = Time.now!
    -- Released meanwhile: the release repaint is already a full render.
    return unless @layout.dragging
    -- Safety net: no pan event for too long means the release was lost (or
    -- became a swipe): finish the drag to guarantee the full render.
    drag = @layout.dragging
    last_activity = drag.last_pan
    -- A repaint blocks the event loop, so the pans received meanwhile are only
    -- delivered after it, however long it took. Measure the inactivity from
    -- the end of the last paint as well, or a slow repaint (landscape) makes
    -- every pan look stale and the drag never moves the rule.
    if @last_paint_end and (not last_activity or @last_paint_end > last_activity)
      last_activity = @last_paint_end
    idle = if last_activity then Time.to_s Time.since last_activity else nil
    action = decide_light_paint @pan_since_paint, idle
    if action == "finish"
      @finish_drag!
      return
    if action == "paint"
      -- Repaint only for a pan not painted yet: a repaint on every tick would
      -- refresh last_paint_end forever and the stale timeout would never
      -- expire if the release is lost.
      @pan_since_paint = false
      UIManager\setDirty @, "ui"
    -- Keep the tick scheduled while the drag is active so the stale check
    -- runs even if no further pan event arrives. With no new pan nothing
    -- repaints, so last_paint_end stops advancing and the timeout can expire.
    @request_light_paint!

  cancel_light_paint: =>
    if @light_paint_pending
      UIManager\unschedule @light_paint_task
      @light_paint_pending = false

  -- The finger is up: stop at its release position, drop any queued preview
  -- and render the full rule exactly once.
  finish_drag: (x, y) =>
    if @layout.dragging and x ~= nil and y ~= nil
      @layout\move x, y
    @ignore_pan = false
    @layout\up!
    @pan_since_paint = false
    @pull_state!
    @cancel_light_paint!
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
    @finish_drag ges.pos.x, ges.pos.y
    true

  onHoldRelease: (arg, ges) =>
    @finish_drag ges.pos.x, ges.pos.y
    true

  -- A quick pan ends as a swipe, not a pan_release (gesturedetector.lua,
  -- Contact:handleSwipe): close any drag here. For a swipe, ges.pos is the
  -- *start* point; the lift point is ges.end_pos.
  onSwipe: (arg, ges) =>
    if @layout.dragging
      end_pos = ges.end_pos
      if end_pos
        @finish_drag end_pos.x, end_pos.y
      else
        @finish_drag!
      return true
    -- Isolated swipe: nothing to finish, only clear the gesture state. Swallow
    -- it so it does not reach the widget underneath; a swipe from the top
    -- strip still belongs to KOReader's menu and passes through.
    @ignore_pan = false
    return false if @in_menu_zone ges.pos.x, ges.pos.y
    true

  onTap: (arg, ges) =>
    x, y = ges.pos.x, ges.pos.y
    if @in_menu_zone x, y
      @show_top_menu!
    else
      @layout\down x, y
      @layout\up!
      @pull_state!
      UIManager\setDirty @, "partial"
    true

  -- KOReader's menu tap zones, in screen ratios: the wide top band and the
  -- taller central extension, as customised in "Advanced settings".
  in_menu_zone: (x, y) =>
    return false unless x ~= nil and y ~= nil
    for zone in *@menu_zones
      left = zone.x * @dimen.w
      top = zone.y * @dimen.h
      right = left + zone.w * @dimen.w
      bottom = top + zone.h * @dimen.h
      return true if x >= left and x < right and y >= top and y < bottom
    false

  onShow: =>
    UIManager\setDirty @, "full"

  onClose: =>
    UIManager\close @
    true

  onMenu: =>
    @show_top_menu!
    true

  onCloseWidget: =>
    @cancel_light_paint!
    @restore_rotation!
    @close_top_menu! if @top_menu
    @on_closed! if @on_closed

  -- UIManager:close sends FlushSettings first: persist on every close path
  -- (the Close menu entry, the Back key, leaving the app...).
  onFlushSettings: =>
    @save!

  save: =>
    save_state @model, @flat, @presets

  -- --- menus ------------------------------------------------------------

  -- Small interface used by sliderule_settings.menu_items: it reads and
  -- updates the model without knowing anything about scales or geometry.
  -- Named presets are part of it: list, save, load (a full relayout like a
  -- mode change) and delete, all persisted through save.
  settings_context: =>
    widget = @
    {
      get_model: -> widget.model
      get_flat: -> widget.flat
      set_flat: (flat) ->
        widget.flat = flat and true or false
        widget\sync_layout!
      save: ->
        widget\save!
      place_scale: (scale) ->
        place_first_free widget.model, scale
      list_presets: ->
        names = {}
        for name in pairs widget.presets
          table.insert names, name
        table.sort names
        names
      save_preset: (name) ->
        widget.presets[name] = {
          model: widget.model\serialize!
          flat: widget.flat and true or false
        }
        widget\save!
      load_preset: (name) ->
        preset = widget.presets[name]
        return false unless type(preset) == "table"
        widget.model\restore preset.model
        widget.flat = preset.flat == true
        widget\sync_layout!
        widget\save!
        UIManager\setDirty widget, "full"
        true
      delete_preset: (name) ->
        return false unless widget.presets[name]
        widget.presets[name] = nil
        widget\save!
        true
    }

  -- A setting changed from the top menu: re-point the layout after a
  -- structural change and repaint.
  on_settings_changed: (reason) =>
    @sync_layout! if reason == "layout"
    @save!
    UIManager\setDirty @, "partial"

  -- Re-point the layout at the model after a structural change (reset,
  -- restore, mode switch, rotation) and recompute it for the current screen.
  sync_layout: =>
    @layout.mode = @mode!
    @layout.rings = @model.rings
    @layout.cursor_angle = @model.cursor_angle
    @layout.global_rotation = @model.global_rotation
    @layout.min_tick_angle = @model.min_tick_angle
    -- After a rotation the screen dimensions changed: the geometry must be
    -- recomputed from the new width/height, not from the ones captured at
    -- widget creation.
    @layout.width = @dimen.w
    @layout.height = @dimen.h
    @layout.bottom_inset = @readout_band_height @dimen.w, @dimen.h
    @layout\resize!

  -- --- orientation -------------------------------------------------------

  -- KOReader's rotation constants follow LinuxFB: even modes are portrait,
  -- odd ones landscape (framebuffer.lua, getScreenOrientation). Read the
  -- software rotation: Android's native one may never change on some devices.
  is_landscape: => software_rotation! % 2 == 1

  -- Rotate the rule between portrait and landscape. The screen size is read
  -- again once rotated, so the layout uses the new width and height, and the
  -- full repaint clears the old orientation.
  set_landscape: (landscape) =>
    mode = landscape and Screen.DEVICE_ROTATED_CLOCKWISE or Screen.DEVICE_ROTATED_UPRIGHT
    return false if software_rotation! == mode
    rotate_screen mode
    @dimen = Screen\getSize!
    @sync_gestures!
    @sync_layout!
    UIManager\setDirty nil, "full"
    true

  toggle_landscape: => @set_landscape not @is_landscape!

  -- A rotation can also arrive from the system as a resize: refresh the
  -- cached dimensions and everything derived from them, then repaint.
  onScreenResize: (dimen) =>
    @dimen = dimen or Screen\getSize!
    @sync_gestures!
    @sync_layout!
    UIManager\setDirty nil, "full"
    true

  -- Leave KOReader in the orientation it had before the rule opened: a
  -- landscape rule must not keep the whole reader sideways.
  restore_rotation: =>
    return false unless @original_rotation
    return false if @rotation_restored
    return false if software_rotation! == @original_rotation
    @rotation_restored = true
    rotate_screen @original_rotation
    @dimen = Screen\getSize!
    UIManager\setDirty nil, "full"
    true

  -- KOReader's own "main" tab, from the UI that opened the viewer. FileManager
  -- and ReaderUI register their history/collection widgets with `ui = self`;
  -- passing the real UI along keeps History/Favorites/Exit functional.
  main_menu_tab: =>
    ui = @parent_ui
    return nil unless ui and ui.menu
    menu = ui.menu
    menu\setUpdateItemTable! unless menu.tab_item_table
    for tab in *menu.tab_item_table
      return tab if tab.id == "main"
    nil

  -- Same top menu as the other KOReader readers: a TouchMenu with icon tabs,
  -- made of KOReader's own widgets. Slide rule settings on the left, the file
  -- browser as in ReaderMenu, and KOReader's general menu on the right.
  show_top_menu: =>
    return true if @top_menu
    viewer = @
    settings_tab = {
      icon: "appbar.settings"
      text: _("Slide rule")
    }
    on_change = (reason) -> viewer\on_settings_changed reason
    items = Settings.menu_items on_change, @settings_context!
    -- The orientation toggle is specific to the open viewer (it rotates the
    -- screen and restores the original orientation on close), so it is not
    -- part of the shared Tools settings. It sits right after "Circular mode"
    -- (Reset is the first entry), and closes the menu: a rotation invalidates
    -- the menu's geometry.
    table.insert items, 3, {
      text: _("Landscape orientation")
      checked_func: -> viewer\is_landscape!
      check_callback_closes_menu: true
      callback: (menu) ->
        viewer\toggle_landscape!
        menu\closeMenu! if menu
    }
    for item in *items
      table.insert settings_tab, item
    table.insert settings_tab, {
      text: _("Close")
      callback: -> viewer\close_top_menu!
    }
    tab_item_table = {
      settings_tab
      {
        icon: "appbar.filebrowser"
        text: _("File manager")
        remember: false
        callback: -> viewer\on_file_browser!
      }
    }
    main_tab = @main_menu_tab!
    table.insert tab_item_table, main_tab if main_tab
    -- Shown after the viewer, so it is above it in the stack and gets taps
    -- and the Back key first. Like the viewer, it must not be modal:
    -- submenus (History, Favorites…) are plain menus and would otherwise be
    -- inserted underneath it.
    container = CenterContainer\new
      covers_header: true
      ignore: "height"
      dimen: Screen\getSize!
    menu = TouchMenu\new
      width: Screen\getWidth!
      last_index: @last_top_tab
      tab_item_table: tab_item_table
      show_parent: container
    menu.close_callback = -> viewer\close_top_menu!
    container[1] = menu
    @top_menu = menu
    @top_menu_container = container
    UIManager\show container
    true

  close_top_menu: =>
    return false unless @top_menu
    menu = @top_menu
    container = @top_menu_container
    @last_top_tab = menu.last_index if menu.last_index
    @top_menu = nil
    @top_menu_container = nil
    UIManager\close container if container
    UIManager\setDirty @, "full"
    true

  on_file_browser: =>
    @close_top_menu!
    @onClose!
    ReaderUI = require "apps/reader/readerui"
    ReaderUI\showFileManager!
    true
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

  -- Context for the Tools entry: the open viewer when there is one,
  -- otherwise a model rebuilt from the saved state (every change is saved).
  main_menu_context: =>
    return @rule_widget\settings_context! if @rule_widget
    state = load_state!
    model = new_model!
    model\restore state.model_data if type(state.model_data) == "table"
    flat = state.flat
    presets = state.presets
    {
      get_model: -> model
      get_flat: -> flat
      set_flat: (value) ->
        flat = value and true or false
        save_state model, flat, presets
      save: ->
        save_state model, flat, presets
      place_scale: (scale) ->
        place_first_free model, scale
      list_presets: ->
        names = {}
        for name in pairs presets
          table.insert names, name
        table.sort names
        names
      save_preset: (name) ->
        presets[name] = {
          model: model\serialize!
          flat: flat and true or false
        }
        save_state model, flat, presets
      load_preset: (name) ->
        preset = presets[name]
        return false unless type(preset) == "table"
        model\restore preset.model
        flat = preset.flat == true
        save_state model, flat, presets
        true
      delete_preset: (name) ->
        return false unless presets[name]
        presets[name] = nil
        save_state model, flat, presets
        true
    }

  addToMainMenu: (menu_items) =>
    settings = Settings.menu_items nil, @main_menu_context!
    menu_items.sliderule = {
      text: _("Slide rule")
      sorting_hint: "tools"
      sub_item_table: {
        { text: _("Open"), callback: -> @open_rule! }
        { text: _("Settings"), sub_item_table: settings }
      }
    }

  -- Drop the reference once the viewer is really gone, so the Tools entry
  -- never acts on a closed widget.
  forget_rule: (widget) =>
    @rule_widget = nil if @rule_widget == widget

  open_rule: =>
    if @rule_widget
      @rule_widget\save!
      UIManager\close @rule_widget
      @rule_widget = nil
    state = load_state!
    plugin = @
    widget = nil
    widget = SlideRuleWidget\new{
      model_data: state.model_data
      flat: state.flat
      presets: state.presets
      parent_ui: @ui
      on_closed: -> plugin\forget_rule widget
    }
    @rule_widget = widget
    UIManager\show widget

  onOpenSlideRule: =>
    @open_rule!
    true
}

-- Pure decision used by light_paint_tick, exposed for the unit tests
-- (test/logic_spec.lua) that run without KOReader.
SlideRule.decide_light_paint = decide_light_paint

SlideRule
