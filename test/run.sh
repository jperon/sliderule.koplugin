#!/bin/sh
# Suite de tests : logique pure, fraîcheur du cache, puis repli dans /tmp.
# Tout tourne sous nice -n 19 pour ne pas perturber la liseuse.
set -eu
cd "$(dirname "$0")/.."

nice -n 19 luajit test/logic_spec.lua
nice -n 19 luajit test/i18n_spec.lua
nice -n 19 luajit test/cache_spec.lua
nice -n 19 test/loader_fallback.sh
echo "OK : suite de tests verte"
