local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local LuaSettings = require("luasettings")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local RenderText = require("ui/rendertext")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local floor, max
do
  local _obj_0 = math
  floor, max = _obj_0.floor, _obj_0.max
end
local new_model
new_model = require("sliderule.model").new_model
local new_layout
new_layout = require("sliderule.geometry").new_layout
local paint
paint = require("sliderule.koreader_painter").paint
local Screen = Device.screen
local SETTINGS_NAME = "sliderule.lua"
local settings_path
settings_path = function()
  return DataStorage:getSettingsDir() .. "/" .. SETTINGS_NAME
end
local load_state
load_state = function()
  local settings = LuaSettings:open(settings_path())
  return {
    model_data = settings:readSetting("model"),
    flat = settings:readSetting("flat") == true
  }
end
local save_state
save_state = function(model, flat)
  local settings = LuaSettings:open(settings_path())
  settings:saveSetting("model", model:serialize())
  settings:saveSetting("flat", flat and true or false)
  return settings:flush()
end
local SlideRuleWidget = InputContainer:extend({
  covers_fullscreen = true,
  button_height = 48,
  init = function(self)
    self.dimen = Geom:new({
      x = 0,
      y = 0,
      w = Screen:getWidth(),
      h = Screen:getHeight()
    })
    self.model = new_model()
    if type(self.model_data) == "table" then
      self.model:restore(self.model_data)
    end
    self.flat = self.flat == true
    local model = self.model
    self.layout = new_layout({
      width = Screen:getWidth(),
      height = Screen:getHeight(),
      mode = self:mode(),
      rings = model.rings,
      cursor_angle = model.cursor_angle,
      global_rotation = model.global_rotation,
      min_tick_angle = model.min_tick_angle,
      is_visible = function(scale)
        return scale ~= nil and model:visible(scale.label)
      end
    })
    self.button_height = Screen:scaleBySize(48)
    if Device:isTouchDevice() then
      local range = Geom:new({
        x = 0,
        y = 0,
        w = Screen:getWidth(),
        h = Screen:getHeight()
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
        Tap = {
          GestureRange:new({
            ges = "tap",
            range = range
          })
        }
      }
    end
    if Device:hasKeys() then
      self.key_events.Close = {
        {
          Device.input.group.Back
        }
      }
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
    if self.layout.width ~= width or self.layout.height ~= height then
      self.layout.width = width
      self.layout.height = height
      self.layout:resize()
    end
    bb:fill(Blitbuffer.COLOR_WHITE)
    paint(bb, self.layout:primitives())
    self:paint_buttons(bb)
    return self:paint_readout(bb)
  end,
  paint_buttons = function(self, bb)
    local face = Font:getFace("cfont", 16)
    local baseline = floor(self.button_height / 2) + 6
    RenderText:renderUtf8Text(bb, 12, baseline, face, _("Menu"), true, false, Blitbuffer.COLOR_BLACK)
    local close_text = _("Close")
    local size = RenderText:sizeUtf8Text(0, bb:getWidth(), face, close_text, true, false)
    RenderText:renderUtf8Text(bb, bb:getWidth() - size.x - 12, baseline, face, close_text, true, false, Blitbuffer.COLOR_BLACK)
    return bb:paintRect(0, self.button_height, bb:getWidth(), 1, Blitbuffer.COLOR_LIGHT_GRAY)
  end,
  paint_readout = function(self, bb)
    local reads = self.model:read_at_cursor()
    if #reads == 0 then
      return 
    end
    local face = Font:getFace("cfont", 14)
    local line_h = 20
    local pad = 8
    local panel_h = #reads * line_h + 2 * pad
    local panel_y = bb:getHeight() - panel_h - 4
    local panel_w = bb:getWidth() - 8
    bb:paintRect(4, panel_y, panel_w, panel_h, Blitbuffer.COLOR_WHITE)
    bb:paintRect(4, panel_y, panel_w, 1, Blitbuffer.COLOR_BLACK)
    for i, entry in ipairs(reads) do
      local text = ("%s = %.4g"):format(entry.scale.label, entry.value)
      local baseline = panel_y + pad + i * line_h - 5
      RenderText:renderUtf8Text(bb, 12, baseline, face, text, true, false, Blitbuffer.COLOR_BLACK)
    end
  end,
  drag = function(self, x, y)
    if not (self.layout.dragging) then
      self.layout:down(x, y)
    end
    self.layout:move(x, y)
    self:pull_state()
    return UIManager:setDirty(self, "ui")
  end,
  finish_drag = function(self)
    self.layout:up()
    self:pull_state()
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
    self:finish_drag()
    return true
  end,
  onHoldRelease = function(self, arg, ges)
    self:finish_drag()
    return true
  end,
  onTap = function(self, arg, ges)
    local x, y = ges.pos.x, ges.pos.y
    if self:in_close_zone(x, y) then
      UIManager:close(self)
    elseif self:in_menu_zone(x, y) then
      self:open_menu()
    else
      self.layout:down(x, y)
      self.layout:up()
      self:pull_state()
      UIManager:setDirty(self, "partial")
    end
    return true
  end,
  in_menu_zone = function(self, x, y)
    return x <= self.dimen.w / 4 and y <= self.button_height
  end,
  in_close_zone = function(self, x, y)
    return x >= self.dimen.w * 3 / 4 and y <= self.button_height
  end,
  onShow = function(self)
    return UIManager:setDirty(self, "full")
  end,
  onClose = function(self)
    UIManager:close(self)
    return true
  end,
  onFlushSettings = function(self)
    return self:save()
  end,
  save = function(self)
    return save_state(self.model, self.flat)
  end,
  open_menu = function(self)
    self:close_menu()
    local buttons = {
      {
        {
          text = _("Reset"),
          callback = function()
            return self:reset()
          end
        }
      },
      {
        {
          text = self.flat and _("Switch to circular mode") or _("Switch to flat mode"),
          callback = function()
            return self:toggle_mode()
          end
        }
      },
      {
        {
          text = _("Show/hide a scale"),
          callback = function()
            return self:open_visibility_menu()
          end
        }
      },
      {
        {
          text = _("Add a custom scale"),
          callback = function()
            return self:open_add_scale_dialog()
          end
        }
      },
      {
        {
          text = _("Remove a custom scale"),
          callback = function()
            return self:open_remove_scale_menu()
          end
        }
      }
    }
    return self:show_menu_dialog(_("Slide rule"), buttons)
  end,
  show_menu_dialog = function(self, title, buttons)
    self.menu_dialog = ButtonDialog:new({
      title = title,
      buttons = buttons,
      tap_close_callback = function()
        self.menu_dialog = nil
      end
    })
    return UIManager:show(self.menu_dialog)
  end,
  close_menu = function(self)
    if self.menu_dialog then
      UIManager:close(self.menu_dialog)
      self.menu_dialog = nil
    end
  end,
  reset = function(self)
    self:close_menu()
    self.model:reset()
    self:sync_layout()
    self:save()
    return UIManager:setDirty(self, "partial")
  end,
  toggle_mode = function(self)
    self:close_menu()
    self.flat = not self.flat
    self:sync_layout()
    self:save()
    return UIManager:setDirty(self, "partial")
  end,
  sync_layout = function(self)
    self.layout.mode = self:mode()
    self.layout.rings = self.model.rings
    self.layout.cursor_angle = self.model.cursor_angle
    self.layout.global_rotation = self.model.global_rotation
    self.layout.min_tick_angle = self.model.min_tick_angle
    return self.layout:resize()
  end,
  open_visibility_menu = function(self)
    self:close_menu()
    local buttons = { }
    local _list_0 = self.model:all_scales()
    for _index_0 = 1, #_list_0 do
      local scale = _list_0[_index_0]
      local visible = self.model:visible(scale.label)
      local label = scale.label
      local text = ((function()
        if visible then
          return "[x] "
        else
          return "[ ] "
        end
      end)()) .. label
      buttons[#buttons + 1] = {
        {
          text = text,
          callback = function()
            return self:toggle_visible(label)
          end
        }
      }
    end
    buttons[#buttons + 1] = {
      {
        text = _("Back"),
        callback = function()
          return self:open_menu()
        end
      }
    }
    return self:show_menu_dialog(_("Visible scales"), buttons)
  end,
  toggle_visible = function(self, label)
    self.model:set_visible(label, not self.model:visible(label))
    self:save()
    UIManager:setDirty(self, "partial")
    return self:open_visibility_menu()
  end,
  open_add_scale_dialog = function(self)
    self:close_menu()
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
              return self:add_scale(dialog)
            end
          }
        }
      }
    })
    UIManager:show(dialog)
    return dialog:onShowKeyboard()
  end,
  add_scale = function(self, dialog)
    local fields = dialog:getFields()
    local label = fields[1]
    local formula = fields[2]
    local min_value = tonumber(fields[3])
    local max_value = tonumber(fields[4])
    local decades = tonumber(fields[5])
    if not (label and #label > 0) then
      UIManager:show(InfoMessage:new({
        text = _("The label is required.")
      }))
      return 
    end
    if not (min_value and max_value) then
      UIManager:show(InfoMessage:new({
        text = _("Minimum and maximum must be numbers.")
      }))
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
    local scale, err = self.model:add_custom_scale(opts)
    if not (scale) then
      UIManager:show(InfoMessage:new({
        text = tostring(err)
      }))
      return 
    end
    self:place_scale(scale)
    UIManager:close(dialog)
    self:save()
    return UIManager:setDirty(self, "partial")
  end,
  place_scale = function(self, scale)
    local _list_0 = self.model.rings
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
  end,
  open_remove_scale_menu = function(self)
    self:close_menu()
    local customs = self.model.custom_scales
    if not (#customs > 0) then
      UIManager:show(InfoMessage:new({
        text = _("No custom scale to remove.")
      }))
      return 
    end
    local buttons = { }
    for _index_0 = 1, #customs do
      local scale = customs[_index_0]
      local label = scale.label
      buttons[#buttons + 1] = {
        {
          text = label,
          callback = function()
            return self:remove_scale(label)
          end
        }
      }
    end
    buttons[#buttons + 1] = {
      {
        text = _("Back"),
        callback = function()
          return self:open_menu()
        end
      }
    }
    return self:show_menu_dialog(_("Remove a custom scale"), buttons)
  end,
  remove_scale = function(self, label)
    self.model:remove_scale(label)
    self:close_menu()
    self:save()
    return UIManager:setDirty(self, "partial")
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
  addToMainMenu = function(self, menu_items)
    menu_items.sliderule = {
      text = _("Slide rule"),
      sorting_hint = "tools",
      callback = function()
        return self:open_rule()
      end
    }
  end,
  open_rule = function(self)
    if self.rule_widget then
      self.rule_widget:save()
      UIManager:close(self.rule_widget)
      self.rule_widget = nil
    end
    local state = load_state()
    self.rule_widget = SlideRuleWidget:new({
      model_data = state.model_data,
      flat = state.flat
    })
    return UIManager:show(self.rule_widget)
  end,
  onOpenSlideRule = function(self)
    self:open_rule()
    return true
  end
})
return SlideRule
