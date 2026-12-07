-- i18n_spec.lua -- French interface strings. Runs under plain luajit: the
-- real gettext module needs ffi and KOReader's catalog, so simulate it with
-- a callable table whose current_lang drives the plugin's lookup.
package.path = "./?.lua;./?/init.lua;" .. package.path

package.loaded.gettext = setmetatable({ current_lang = "fr" }, {
    __call = function(_, msgid) return msgid end,
})

local i18n = require("sliderule_i18n")
local _ = i18n._

local failures = 0
local checks = 0
local function check(name, cond, detail)
    checks = checks + 1
    if cond then
        print("OK   " .. name)
    else
        failures = failures + 1
        print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or ""))
    end
end

check("fr: Circular mode is translated", _("Circular mode") == "Mode circulaire", _("Circular mode"))
check("fr: Landscape orientation is translated", _("Landscape orientation") == "Orientation paysage", _("Landscape orientation"))
check("fr: Visible scales is translated", _("Visible scales") == "Échelles visibles")
check("fr: unknown msgid falls back to gettext", _("D = 0.000") == "D = 0.000")

package.loaded.gettext.current_lang = "C"
check("C: Circular mode stays English", _("Circular mode") == "Circular mode", _("Circular mode"))
check("C: Landscape orientation stays English", _("Landscape orientation") == "Landscape orientation")
check("C: Visible scales stays English", _("Visible scales") == "Visible scales")

if failures > 0 then
    print(string.format("%d/%d checks failed", failures, checks))
    os.exit(1)
end
print(string.format("OK: %d checks passed", checks))
