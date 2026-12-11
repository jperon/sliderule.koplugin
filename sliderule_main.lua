local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local LuaSettings = require("luasettings")
local RenderText = require("ui/rendertext")
local Settings = require("sliderule_settings")
local TextWidget = require("ui/widget/textwidget")
local Time = require("ui/time")
local TouchMenu = require("ui/widget/touchmenu")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _
_ = require("sliderule_i18n")._
local ceil, floor, max, min
do
  local _obj_0 = math
  ceil, floor, max, min = _obj_0.ceil, _obj_0.floor, _obj_0.max, _obj_0.min
end
local new_model
new_model = require("sliderule.model").new_model
local new_layout
new_layout = require("sliderule.geometry").new_layout
local paint
paint = require("sliderule.koreader_painter").paint
local Screen = Device.screen
local SETTINGS_NAME = "sliderule.lua"
local DEFAULT_MENU_ZONE = {
  x = 0,
  y = 0,
  w = 1,
  h = 1 / 8
}
local DEFAULT_MENU_ZONE_EXT = {
  x = 1 / 4,
  y = 0,
  w = 2 / 4,
  h = 1 / 5
}
local LIGHT_REPAINT_INTERVAL = 0.08
local DRAG_STALE_TIMEOUT = 0.5
local decide_light_paint
decide_light_paint = function(pan_since_paint, idle, stale_timeout)
  if stale_timeout == nil then
    stale_timeout = DRAG_STALE_TIMEOUT
  end
  if idle and idle > stale_timeout then
    return "finish"
  end
  if pan_since_paint then
    return "paint"
  end
  return "wait"
end
local read_menu_zone
read_menu_zone = function(key, fallback)
  local defaults = _G.G_defaults
  if type(defaults) == "table" and type(defaults.readSetting) == "function" then
    local zone = defaults:readSetting(key)
    if type(zone) == "table" and zone.x and zone.y and zone.w and zone.h then
      return zone
    end
  end
  local ok, builtin = pcall(require, "defaults")
  if ok and type(builtin) == "table" and type(builtin[key]) == "table" then
    return builtin[key]
  end
  return fallback
end
local menu_zones
menu_zones = function()
  return {
    read_menu_zone("DTAP_ZONE_MENU", DEFAULT_MENU_ZONE),
    read_menu_zone("DTAP_ZONE_MENU_EXT", DEFAULT_MENU_ZONE_EXT)
  }
end
local place_first_free
place_first_free = function(model, scale)
  local _list_0 = model.rings
  for _index_0 = 1, #_list_0 do
    local ring = _list_0[_index_0]
    local _list_1 = {
      "outer",
      "inner"
    }
    for _index_1 = 1, #_list_1 do
      local side = _list_1[_index_1]
      if not (ring[side]) then
        ring[side] = scale
        return true
      end
    end
  end
  return false
end
local settings_path
settings_path = function()
  return DataStorage:getSettingsDir() .. "/" .. SETTINGS_NAME
end
local load_state
load_state = function()
  local settings = LuaSettings:open(settings_path())
  local presets = settings:readSetting("presets")
  return {
    model_data = settings:readSetting("model"),
    flat = settings:readSetting("flat") == true,
    presets = type(presets) == "table" and presets or { }
  }
end
local save_state
save_state = function(model, flat, presets)
  local settings = LuaSettings:open(settings_path())
  settings:saveSetting("model", model:serialize())
  settings:saveSetting("flat", flat and true or false)
  if presets ~= nil then
    settings:saveSetting("presets", presets)
  end
  return settings:flush()
end
local force_software_rotation
force_software_rotation = function()
  if not (Device:isAndroid()) then
    return false
  end
  local ok, android = pcall(require, "android")
  if not (ok and android and android.hasNativeRotation) then
    return false
  end
  local native
  ok, native = pcall(android.hasNativeRotation)
  return ok and native == true
end
local rotate_screen
rotate_screen = function(mode)
  if force_software_rotation() then
    require("ffi/framebuffer").setRotationMode(Screen, mode)
  else
    Screen:setRotationMode(mode)
  end
  return mode
end
local software_rotation
software_rotation = function()
  local mode = Screen.cur_rotation_mode
  if mode == nil then
    return Screen:getRotationMode()
  else
    return mode
  end
end
local SlideRuleWidget = InputContainer:extend({
  covers_fullscreen = true,
  init = function(self)
    self.dimen = Geom:new({
      x = 0,
      y = 0,
      w = Screen:getWidth(),
      h = Screen:getHeight()
    })
    self.original_rotation = software_rotation()
    self.rotation_restored = false
    self.menu_zones = menu_zones()
    self.top_menu = nil
    self.top_menu_container = nil
    self.last_top_tab = 1
    self.light_paint_pending = false
    self.last_light_paint = nil
    self.last_paint_end = nil
    self.pan_since_paint = false
    self.light_paint_task = function()
      return self:light_paint_tick()
    end
    self.model = new_model()
    if type(self.model_data) == "table" then
      self.model:restore(self.model_data)
    end
    self.flat = self.flat == true
    self.presets = type(self.presets) == "table" and self.presets or { }
    local model = self.model
    self.layout = new_layout({
      width = Screen:getWidth(),
      height = Screen:getHeight(),
      mode = self:mode(),
      rings = model.rings,
      cursor_angle = model.cursor_angle,
      global_rotation = model.global_rotation,
      min_tick_angle = model.min_tick_angle,
      band_height_cap = Screen:scaleBySize(110),
      measure_text = function(text, size)
        local face = Font:getFace("cfont", max(8, floor(size)))
        return RenderText:sizeUtf8Text(0, Screen:getWidth(), face, text, true, false).x
      end
    })
    self:sync_gestures()
    if Device:hasKeys() then
      self.key_events = {
        Close = {
          {
            Device.input.group.Back
          }
        }
      }
      local menu_group = Device.input.group.Menu
      if menu_group then
        self.key_events.Menu = {
          {
            menu_group
          }
        }
      end
    end
  end,
  mode = function(self)
    if self.flat then
      return "flat"
    else
      return "circular"
    end
  end,
  paintTo = function(self, bb, x, y)
    local width = bb:getWidth()
    local height = bb:getHeight()
    self.dimen = Geom:new({
      x = x or 0,
      y = y or 0,
      w = width,
      h = height
    })
    local band = self:readout_band_height(width, height)
    if self.layout.width ~= width or self.layout.height ~= height or self.layout.bottom_inset ~= band then
      self.layout.width = width
      self.layout.height = height
      self.layout.bottom_inset = band
      self.layout:resize()
    end
    bb:fill(Blitbuffer.COLOR_WHITE)
    paint(bb, self.layout:primitives({
      light = self.layout.dragging and true or false
    }))
    self:paint_readout(bb)
    self.last_paint_end = Time.now()
  end,
  readout_line_metrics = function(self)
    if not (self.readout_line_h) then
      local face = Font:getFace("cfont", 14)
      local probe = TextWidget:new({
        text = "D = 0.000",
        face = face
      })
      self.readout_line_h = probe:getSize().h
      self.readout_baseline = probe:getBaseline()
      probe:free()
    end
    return self.readout_line_h, self.readout_baseline
  end,
  readout_text = function(self, entry)
    return ("%s = %.4g"):format(entry.scale.label, entry.value)
  end,
  readout_geometry = function(self, width, height)
    local reads = self.model:read_at_cursor()
    if #reads == 0 then
      return nil
    end
    local line_h, baseline = self:readout_line_metrics()
    local face = Font:getFace("cfont", 14)
    local pad = 8
    local gap = 16
    local panel_w = width - 8
    local text_max_w = 0
    for _index_0 = 1, #reads do
      local entry = reads[_index_0]
      local text_w = RenderText:sizeUtf8Text(0, panel_w - 2 * pad, face, self:readout_text(entry), true, false).x
      text_max_w = max(text_max_w, text_w)
    end
    local max_lines = max(1, floor((height * 0.4 - 2 * pad) / line_h))
    local columns = max(1, min(#reads, floor((panel_w - 2 * pad + gap) / (text_max_w + gap))))
    local lines = ceil(#reads / columns)
    while lines > max_lines do
      columns = columns + 1
      lines = ceil(#reads / columns)
    end
    return {
      reads = reads,
      line_h = line_h,
      baseline = baseline,
      lines = lines,
      columns = columns,
      pad = pad,
      panel_w = panel_w,
      panel_h = lines * line_h + 2 * pad,
      panel_y = height - (lines * line_h + 2 * pad) - 4,
      column_w = (panel_w - 2 * pad) / columns
    }
  end,
  readout_band_height = function(self, width, height)
    local geom = self:readout_geometry(width, height)
    if geom then
      return geom.panel_h + 4
    else
      return 0
    end
  end,
  paint_readout = function(self, bb)
    local geom = self:readout_geometry(bb:getWidth(), bb:getHeight())
    if not (geom) then
      return 
    end
    local face = Font:getFace("cfont", 14)
    bb:paintRect(4, geom.panel_y, geom.panel_w, geom.panel_h, Blitbuffer.COLOR_WHITE)
    bb:paintRect(4, geom.panel_y, geom.panel_w, 1, Blitbuffer.COLOR_BLACK)
    for i, entry in ipairs(geom.reads) do
      local row = floor((i - 1) / geom.columns)
      local column = (i - 1) % geom.columns
      local x = 4 + geom.pad + column * geom.column_w
      local y = geom.panel_y + geom.pad + row * geom.line_h + geom.baseline
      RenderText:renderUtf8Text(bb, x, y, face, self:readout_text(entry), true, false, Blitbuffer.COLOR_BLACK, floor(geom.column_w))
    end
    return true
  end,
  sync_gestures = function(self)
    if not (Device:isTouchDevice()) then
      return 
    end
    local range = Geom:new({
      x = 0,
      y = 0,
      w = self.dimen.w,
      h = self.dimen.h
    })
    self.ges_events = {
      Pan = {
        GestureRange:new({
          ges = "pan",
          range = range
        })
      },
      HoldPan = {
        GestureRange:new({
          ges = "hold_pan",
          range = range
        })
      },
      PanRelease = {
        GestureRange:new({
          ges = "pan_release",
          range = range
        })
      },
      HoldRelease = {
        GestureRange:new({
          ges = "hold_release",
          range = range
        })
      },
      Swipe = {
        GestureRange:new({
          ges = "swipe",
          range = range
        })
      },
      Tap = {
        GestureRange:new({
          ges = "tap",
          range = range
        })
      }
    }
  end,
  drag = function(self, x, y)
    if not (self.layout.dragging) then
      if self.ignore_pan then
        return 
      end
      if self:in_menu_zone(x, y) then
        self.ignore_pan = true
        return 
      end
      self.layout:down(x, y)
      self.last_light_paint = nil
    end
    self.layout.dragging.last_pan = Time.now()
    self.layout:move(x, y)
    self.pan_since_paint = true
    self:pull_state()
    return self:request_light_paint()
  end,
  request_light_paint = function(self)
    if self.light_paint_pending then
      return 
    end
    local delay = 0
    if self.last_light_paint then
      local elapsed = Time.to_s(Time.since(self.last_light_paint))
      delay = max(0, LIGHT_REPAINT_INTERVAL - elapsed)
    end
    self.light_paint_pending = true
    return UIManager:scheduleIn(delay, self.light_paint_task)
  end,
  light_paint_tick = function(self)
    self.light_paint_pending = false
    self.last_light_paint = Time.now()
    if not (self.layout.dragging) then
      return 
    end
    local drag = self.layout.dragging
    local last_activity = drag.last_pan
    if self.last_paint_end and (not last_activity or self.last_paint_end > last_activity) then
      last_activity = self.last_paint_end
    end
    local idle
    if last_activity then
      idle = Time.to_s(Time.since(last_activity))
    else
      idle = nil
    end
    local action = decide_light_paint(self.pan_since_paint, idle)
    if action == "finish" then
      self:finish_drag()
      return 
    end
    if action == "paint" then
      self.pan_since_paint = false
      UIManager:setDirty(self, "ui")
    end
    return self:request_light_paint()
  end,
  cancel_light_paint = function(self)
    if self.light_paint_pending then
      UIManager:unschedule(self.light_paint_task)
      self.light_paint_pending = false
    end
  end,
  finish_drag = function(self, x, y)
    if self.layout.dragging and x ~= nil and y ~= nil then
      self.layout:move(x, y)
    end
    self.ignore_pan = false
    self.layout:up()
    self.pan_since_paint = false
    self:pull_state()
    self:cancel_light_paint()
    return UIManager:setDirty(self, "partial")
  end,
  pull_state = function(self)
    self.model.cursor_angle = self.layout.cursor_angle
    self.model.global_rotation = self.layout.global_rotation
  end,
  onPan = function(self, arg, ges)
    self:drag(ges.pos.x, ges.pos.y)
    return true
  end,
  onHoldPan = function(self, arg, ges)
    self:drag(ges.pos.x, ges.pos.y)
    return true
  end,
  onPanRelease = function(self, arg, ges)
    self:finish_drag(ges.pos.x, ges.pos.y)
    return true
  end,
  onHoldRelease = function(self, arg, ges)
    self:finish_drag(ges.pos.x, ges.pos.y)
    return true
  end,
  onSwipe = function(self, arg, ges)
    if self.layout.dragging then
      local end_pos = ges.end_pos
      if end_pos then
        self:finish_drag(end_pos.x, end_pos.y)
      else
        self:finish_drag()
      end
      return true
    end
    self.ignore_pan = false
    if self:in_menu_zone(ges.pos.x, ges.pos.y) then
      return false
    end
    return true
  end,
  onTap = function(self, arg, ges)
    local x, y = ges.pos.x, ges.pos.y
    if self:in_menu_zone(x, y) then
      self:show_top_menu()
    else
      self.layout:down(x, y)
      self.layout:up()
      self:pull_state()
      UIManager:setDirty(self, "partial")
    end
    return true
  end,
  in_menu_zone = function(self, x, y)
    if not (x ~= nil and y ~= nil) then
      return false
    end
    local _list_0 = self.menu_zones
    for _index_0 = 1, #_list_0 do
      local zone = _list_0[_index_0]
      local left = zone.x * self.dimen.w
      local top = zone.y * self.dimen.h
      local right = left + zone.w * self.dimen.w
      local bottom = top + zone.h * self.dimen.h
      if x >= left and x < right and y >= top and y < bottom then
        return true
      end
    end
    return false
  end,
  onShow = function(self)
    return UIManager:setDirty(self, "full")
  end,
  onClose = function(self)
    UIManager:close(self)
    return true
  end,
  onMenu = function(self)
    self:show_top_menu()
    return true
  end,
  onCloseWidget = function(self)
    self:cancel_light_paint()
    self:restore_rotation()
    if self.top_menu then
      self:close_top_menu()
    end
    if self.on_closed then
      return self:on_closed()
    end
  end,
  onFlushSettings = function(self)
    return self:save()
  end,
  save = function(self)
    return save_state(self.model, self.flat, self.presets)
  end,
  settings_context = function(self)
    local widget = self
    return {
      get_model = function()
        return widget.model
      end,
      get_flat = function()
        return widget.flat
      end,
      set_flat = function(flat)
        widget.flat = flat and true or false
        return widget:sync_layout()
      end,
      save = function()
        return widget:save()
      end,
      place_scale = function(scale)
        return place_first_free(widget.model, scale)
      end,
      list_presets = function()
        local names = { }
        for name in pairs(widget.presets) do
          table.insert(names, name)
        end
        table.sort(names)
        return names
      end,
      save_preset = function(name)
        widget.presets[name] = {
          model = widget.model:serialize(),
          flat = widget.flat and true or false
        }
        return widget:save()
      end,
      load_preset = function(name)
        local preset = widget.presets[name]
        if not (type(preset) == "table") then
          return false
        end
        widget.model:restore(preset.model)
        widget.flat = preset.flat == true
        widget:sync_layout()
        widget:save()
        UIManager:setDirty(widget, "full")
        return true
      end,
      delete_preset = function(name)
        if not (widget.presets[name]) then
          return false
        end
        widget.presets[name] = nil
        widget:save()
        return true
      end
    }
  end,
  on_settings_changed = function(self, reason)
    if reason == "layout" then
      self:sync_layout()
    end
    self:save()
    return UIManager:setDirty(self, "partial")
  end,
  sync_layout = function(self)
    self.layout.mode = self:mode()
    self.layout.rings = self.model.rings
    self.layout.cursor_angle = self.model.cursor_angle
    self.layout.global_rotation = self.model.global_rotation
    self.layout.min_tick_angle = self.model.min_tick_angle
    self.layout.width = self.dimen.w
    self.layout.height = self.dimen.h
    self.layout.bottom_inset = self:readout_band_height(self.dimen.w, self.dimen.h)
    return self.layout:resize()
  end,
  is_landscape = function(self)
    return software_rotation() % 2 == 1
  end,
  set_landscape = function(self, landscape)
    local mode = landscape and Screen.DEVICE_ROTATED_CLOCKWISE or Screen.DEVICE_ROTATED_UPRIGHT
    if software_rotation() == mode then
      return false
    end
    rotate_screen(mode)
    self.dimen = Screen:getSize()
    self:sync_gestures()
    self:sync_layout()
    UIManager:setDirty(nil, "full")
    return true
  end,
  toggle_landscape = function(self)
    return self:set_landscape(not self:is_landscape())
  end,
  onScreenResize = function(self, dimen)
    self.dimen = dimen or Screen:getSize()
    self:sync_gestures()
    self:sync_layout()
    UIManager:setDirty(nil, "full")
    return true
  end,
  restore_rotation = function(self)
    if not (self.original_rotation) then
      return false
    end
    if self.rotation_restored then
      return false
    end
    if software_rotation() == self.original_rotation then
      return false
    end
    self.rotation_restored = true
    rotate_screen(self.original_rotation)
    self.dimen = Screen:getSize()
    UIManager:setDirty(nil, "full")
    return true
  end,
  main_menu_tab = function(self)
    local ui = self.parent_ui
    if not (ui and ui.menu) then
      return nil
    end
    local menu = ui.menu
    if not (menu.tab_item_table) then
      menu:setUpdateItemTable()
    end
    local _list_0 = menu.tab_item_table
    for _index_0 = 1, #_list_0 do
      local tab = _list_0[_index_0]
      if tab.id == "main" then
        return tab
      end
    end
    return nil
  end,
  show_top_menu = function(self)
    if self.top_menu then
      return true
    end
    local viewer = self
    local settings_tab = {
      icon = "appbar.settings",
      text = _("Slide rule")
    }
    local on_change
    on_change = function(reason)
      return viewer:on_settings_changed(reason)
    end
    local items = Settings.menu_items(on_change, self:settings_context())
    table.insert(items, 3, {
      text = _("Landscape orientation"),
      checked_func = function()
        return viewer:is_landscape()
      end,
      check_callback_closes_menu = true,
      callback = function(menu)
        viewer:toggle_landscape()
        if menu then
          return menu:closeMenu()
        end
      end
    })
    for _index_0 = 1, #items do
      local item = items[_index_0]
      table.insert(settings_tab, item)
    end
    table.insert(settings_tab, {
      text = _("Close"),
      callback = function()
        return viewer:close_top_menu()
      end
    })
    local tab_item_table = {
      settings_tab,
      {
        icon = "appbar.filebrowser",
        text = _("File manager"),
        remember = false,
        callback = function()
          return viewer:on_file_browser()
        end
      }
    }
    local main_tab = self:main_menu_tab()
    if main_tab then
      table.insert(tab_item_table, main_tab)
    end
    local container = CenterContainer:new({
      covers_header = true,
      ignore = "height",
      dimen = Screen:getSize()
    })
    local menu = TouchMenu:new({
      width = Screen:getWidth(),
      last_index = self.last_top_tab,
      tab_item_table = tab_item_table,
      show_parent = container
    })
    menu.close_callback = function()
      return viewer:close_top_menu()
    end
    container[1] = menu
    self.top_menu = menu
    self.top_menu_container = container
    UIManager:show(container)
    return true
  end,
  close_top_menu = function(self)
    if not (self.top_menu) then
      return false
    end
    local menu = self.top_menu
    local container = self.top_menu_container
    if menu.last_index then
      self.last_top_tab = menu.last_index
    end
    self.top_menu = nil
    self.top_menu_container = nil
    if container then
      UIManager:close(container)
    end
    UIManager:setDirty(self, "full")
    return true
  end,
  on_file_browser = function(self)
    self:close_top_menu()
    self:onClose()
    local ReaderUI = require("apps/reader/readerui")
    ReaderUI:showFileManager()
    return true
  end
})
local SlideRule = WidgetContainer:extend({
  name = "sliderule",
  is_doc_only = false,
  init = function(self)
    Dispatcher:registerAction("sliderule_open", {
      category = "none",
      event = "OpenSlideRule",
      title = _("Slide rule"),
      filemanager = true
    })
    return self.ui.menu:registerToMainMenu(self)
  end,
  main_menu_context = function(self)
    if self.rule_widget then
      return self.rule_widget:settings_context()
    end
    local state = load_state()
    local model = new_model()
    if type(state.model_data) == "table" then
      model:restore(state.model_data)
    end
    local flat = state.flat
    local presets = state.presets
    return {
      get_model = function()
        return model
      end,
      get_flat = function()
        return flat
      end,
      set_flat = function(value)
        flat = value and true or false
        return save_state(model, flat, presets)
      end,
      save = function()
        return save_state(model, flat, presets)
      end,
      place_scale = function(scale)
        return place_first_free(model, scale)
      end,
      list_presets = function()
        local names = { }
        for name in pairs(presets) do
          table.insert(names, name)
        end
        table.sort(names)
        return names
      end,
      save_preset = function(name)
        presets[name] = {
          model = model:serialize(),
          flat = flat and true or false
        }
        return save_state(model, flat, presets)
      end,
      load_preset = function(name)
        local preset = presets[name]
        if not (type(preset) == "table") then
          return false
        end
        model:restore(preset.model)
        flat = preset.flat == true
        save_state(model, flat, presets)
        return true
      end,
      delete_preset = function(name)
        if not (presets[name]) then
          return false
        end
        presets[name] = nil
        save_state(model, flat, presets)
        return true
      end
    }
  end,
  addToMainMenu = function(self, menu_items)
    local settings = Settings.menu_items(nil, self:main_menu_context())
    menu_items.sliderule = {
      text = _("Slide rule"),
      sorting_hint = "tools",
      sub_item_table = {
        {
          text = _("Open"),
          callback = function()
            return self:open_rule()
          end
        },
        {
          text = _("Settings"),
          sub_item_table = settings
        }
      }
    }
  end,
  forget_rule = function(self, widget)
    if self.rule_widget == widget then
      self.rule_widget = nil
    end
  end,
  open_rule = function(self)
    if self.rule_widget then
      self.rule_widget:save()
      UIManager:close(self.rule_widget)
      self.rule_widget = nil
    end
    local state = load_state()
    local plugin = self
    local widget = nil
    widget = SlideRuleWidget:new({
      model_data = state.model_data,
      flat = state.flat,
      presets = state.presets,
      parent_ui = self.ui,
      on_closed = function()
        return plugin:forget_rule(widget)
      end
    })
    self.rule_widget = widget
    return UIManager:show(widget)
  end,
  onOpenSlideRule = function(self)
    self:open_rule()
    return true
  end
})
SlideRule.decide_light_paint = decide_light_paint
return SlideRule
