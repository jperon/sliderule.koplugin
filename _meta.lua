-- _meta.lua is loaded early, before the plugin's MoonScript modules: keep the
-- French lookup minimal and self-contained here (sliderule_i18n.moon holds
-- the full table for the interface).
local T = require("gettext")
local lang = T.current_lang or "C"
local FR = {
    ["Slide rule"] = "Règle à calcul",
    ["Circular slide rule."] = "Règle à calcul circulaire.",
}
local function _(msgid)
    if lang:sub(1, 2) == "fr" then
        return FR[msgid] or T(msgid)
    end
    return T(msgid)
end
return {
    name = "sliderule",
    fullname = _("Slide rule"),
    description = _([[Circular slide rule.]]),
}
