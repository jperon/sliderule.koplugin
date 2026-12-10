#!/bin/sh
# Vérifie le repli du chargeur dans une copie jetable sous /tmp : un .moon
# modifié SANS recompiler doit être compilé au lancement, le .lua et son
# sidecar réécrits, et le module chargé doit contenir la modification.
# Un second module est privé de .lua ET de sidecar : le chargement doit
# encore réussir en compilant depuis le .moon.
# Aucun moonscript système n'est utilisé : package.path/cpath sont assignés.
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
# Racine du checkout KOReader DÉRIVÉE de l'emplacement de ce script (portable) :
# le script est dans <checkout>/custom_plugins/sliderule.koplugin/test/, donc
# ../../.. = <checkout> ; parfois le checkout est lui-même dans un
# sous-dossier `koreader`. Surcharge possible : KOROOT=...
RACINE=$(cd "$(dirname "$0")/../../.." && pwd)
if [ -d "$RACINE/koreader" ]; then KOROOT=${KOROOT:-$RACINE/koreader}; else KOROOT=${KOROOT:-$RACINE}; fi
EMU=${EMU:-$KOROOT/koreader-emulator-x86_64-unknown-linux-gnu-debug/koreader}
MARK=loader-fallback-ok
D=$(mktemp -d /tmp/sliderule-loader-fallback-XXXXXX)
trap 'rm -rf "$D"' EXIT INT TERM

[ -x "$EMU/luajit" ] || { echo "ÉCHEC : luajit de l'émulateur introuvable" >&2; exit 2; }

# Tous les modules d'exécution (sous-dossiers compris), leurs sidecars, puis
# le compilateur embarqué. test/, tools/ et tmp/ ne sont pas du plugin runtime.
(cd "$HERE" && find . -type d \( -name test -o -name tools -o -name moonscript -o -name tmp \) -prune -o \
    -type f \( -name '*.lua' -o -name '*.moon' -o -name '*.lua.sha256' \) -print) |
while IFS= read -r f; do
    mkdir -p "$D/$(dirname "$f")"
    cp "$HERE/$f" "$D/$f"
done
cp "$HERE/moonscript.lua" "$D/"
(cd "$HERE" && find moonscript -type f -exec cp --parents {} "$D/" \;)

# On modifie SEULEMENT le .moon : le .lua et le sidecar restent périmés.
sed -i "1a __fallback_marker = \"$MARK\"" "$D/sliderule/scales.moon"
sed -i 's/^return {/return {__fallback_marker: __fallback_marker,/' "$D/sliderule/scales.moon"
OLD_HASH=$(cat "$D/sliderule/scales.lua.sha256")
if grep -q "$MARK" "$D/sliderule/scales.lua"; then
  echo "ÉCHEC : le .lua committé contient déjà le marqueur" >&2
  exit 2
fi
# sliderule_main est privé de .lua ET de sidecar : son chargement doit quand
# même réussir en compilant depuis le .moon.
rm "$D/sliderule_main.lua" "$D/sliderule_main.lua.sha256"

cat > "$D/run.lua" <<'LUA'
local EMU = assert(os.getenv("EMU"))
local D = assert(os.getenv("D"))
local MARK = assert(os.getenv("MARK"))
package.path = D .. "/?.lua;" .. D .. "/?/init.lua;"
  .. EMU .. "/frontend/?.lua;" .. EMU .. "/base/?.lua;" .. EMU .. "/?.lua"
package.cpath = EMU .. "/libs/?.so;" .. EMU .. "/common/?.so;" .. EMU .. "/?.so"

-- Dépendances KOReader remplacées par un fantôme : seul le chargeur et les
-- modules du plugin sont réels.
local Dummy
Dummy = setmetatable({}, {
  __index = function() return Dummy end,
  __newindex = function() end,
  __call = function() return Dummy end,
})
for _, name in ipairs({
  "ffi/blitbuffer", "ui/widget/container/centercontainer", "datastorage",
  "device", "dispatcher", "ui/event", "ui/font",
  "ui/widget/container/framecontainer", "ui/geometry", "ui/gesturerange",
  "ui/widget/horizontalgroup", "ui/widget/horizontalspan",
  "ui/widget/container/inputcontainer", "luasettings",
  "ui/widget/multiinputdialog", "ui/rendertext", "ui/widget/textwidget",
  "ui/widget/touchmenu", "ui/uimanager", "ui/widget/verticalgroup", "gettext",
  "ui/widget/buttondialog", "ui/widget/infomessage",
  "ui/widget/container/widgetcontainer",
}) do
  package.preload[name] = function() return Dummy end
end

assert(require("main"), "le plugin ne charge pas")
assert(package.loaded["sliderule_main"], "sliderule_main n'a pas été chargé")
local scales = require("sliderule.scales")
assert(scales.__fallback_marker == MARK,
  "module chargé sans la modification du .moon : "
  .. tostring(scales.__fallback_marker))

-- La bibliothèque utilisée doit être celle du plugin, pas une installation
-- système : elle est chargée paresseusement depuis D.
local ms = require("moonscript")
local source = debug.getinfo(ms.loadfile, "S").source:gsub("^@", "")
assert(source:sub(1, #D) == D, "MoonScript système utilisé : " .. source)
print("OK : module recompilé depuis le .moon modifié")
print("OK : MoonScript embarqué : " .. source)
LUA

EMU="$EMU" D="$D" MARK="$MARK" "$EMU/luajit" "$D/run.lua"

grep -q "$MARK" "$D/sliderule/scales.lua" || {
  echo "ÉCHEC : le .lua réécrit ne contient pas la modification" >&2; exit 1; }
NEW_HASH=$(sha256sum "$D/sliderule/scales.moon" | cut -d ' ' -f 1)
[ "$(cat "$D/sliderule/scales.lua.sha256")" = "$NEW_HASH" ] || {
  echo "ÉCHEC : le sidecar n'a pas été réécrit" >&2; exit 1; }
[ "$OLD_HASH" != "$NEW_HASH" ] || {
  echo "ÉCHEC : l'ancien sidecar était déjà à jour" >&2; exit 1; }
moonc -p "$D/sliderule/scales.moon" | diff -q - "$D/sliderule/scales.lua" >/dev/null || {
  echo "ÉCHEC : le .lua réécrit diffère de moonc -p" >&2; exit 1; }
echo "OK : sidecar réécrit ($OLD_HASH -> $NEW_HASH), .lua identique à moonc -p"
MAIN_HASH=$(sha256sum "$D/sliderule_main.moon" | cut -d ' ' -f 1)
[ "$(cat "$D/sliderule_main.lua.sha256")" = "$MAIN_HASH" ] || {
  echo "ÉCHEC : module sans .lua : sidecar non recréé" >&2; exit 1; }
moonc -p "$D/sliderule_main.moon" | diff -q - "$D/sliderule_main.lua" >/dev/null || {
  echo "ÉCHEC : module sans .lua : .lua recréé diffère de moonc -p" >&2; exit 1; }
echo "OK : module sans .lua ni sidecar recompilé et réécrit"
echo "OK : copie jetable supprimée ($D)"
