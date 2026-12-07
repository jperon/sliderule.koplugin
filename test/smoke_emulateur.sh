#!/bin/sh
# Test de fumée DANS L'ÉMULATEUR KOReader (écran virtuel Xvfb, aucune fenêtre chez l'utilisateur).
#
# Usage : test/smoke_emulateur.sh [étape ...]
#   étape  : "click X Y"        clic gauche aux coordonnées de l'écran 800x1100
#            "wait S"           attend S secondes
#            "shot NOM"         capture d'écran -> $OUT/NOM.png
#            "key K"            envoie une touche (xdotool key)
#            "hold X Y"         appui long (1,5 s) aux coordonnées
#            "drag X1 Y1 X2 Y2"  glisser de (X1,Y1) à (X2,Y2) (mousedown,
#                               5 déplacements intermédiaires, mouseup)
#
# Le script teste le code du worktree COURANT (celui qui contient ce script) : il redirige
# temporairement le lien plugins/sliderule.koplugin de l'émulateur vers lui, lance
# l'émulateur, ouvre Outils > Slide rule, joue les étapes, puis cherche dans le journal
# Traceback / "attempt to" / "luajit:". Code de sortie : 0 = rien trouvé, 1 = erreur Lua
# dans le journal (affichée), 2 = l'émulateur n'a pas démarré (jamais un faux OK).
# Un verrou sérialise les exécutions (le même que boardgames.koplugin). Une capture est
# enregistrée après chaque clic de navigation ($OUT/clicN.png). Les messages
# `require("logger").warn("TRACE ...")` d'un plugin apparaissent dans $OUT/emulateur.log
# (io.stderr n'y arrive pas).
# Variables : KOROOT (checkout KOReader), OUT (dossier de sortie, défaut
# <dépôt>/tmp/smoke-$$), DISPLAY_NUM (défaut 97), SMOKE_W / SMOKE_H : taille de l'écran
# simulé (défaut 800x1100) ; SMOKE_NAV="x,y;x,y;..." remplace les clics de navigation vers
# la règle (menu, onglet Outils, page, Slide rule, Open) quand l'écran n'est pas 800x1100
# (les positions du menu KOReader changent).
# SMOKE_NOSAVES=1 : efface settings/sliderule.lua et son .old avant de lancer, pour
# tester l'ouverture avec l'état par défaut. Sans elle, ces fichiers sont CONSERVÉS
# d'un lancement à l'autre (utile pour tester la reprise d'un état en cours).
#
# ATTENTION : la fenêtre de l'émulateur est décalée de +34 px en y dans l'écran virtuel
# (bande noire de 34 px en haut) : un clic sur un élément situé en (x, y) dans le repère
# KOReader se fait en (x, y+34) ; les captures sont en repère racine (elles montrent
# déjà ce décalage).
#
# Coordonnées utiles (écran 800x1100, mesurées sur les captures) : menu = clic (400,50),
# onglet Outils (250,70), page suivante du menu (499,823), entrée Slide rule dans
# l'onglet Outils page 2 (200,413), puis Open dans son sous-menu (90,140).
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
# Racine du checkout KOReader DÉRIVÉE de l'emplacement de ce script (portable) :
# le script est dans <racine>/koreader/custom_plugins/sliderule.koplugin/test/,
# donc ../../.. = <racine>/koreader. Surcharge possible : KOROOT=...
RACINE=$(cd "$(dirname "$0")/../../.." && pwd)
if [ -d "$RACINE/koreader" ]; then KOROOT=${KOROOT:-$RACINE/koreader}; else KOROOT=${KOROOT:-$RACINE}; fi
OUT=${OUT:-$HERE/tmp/smoke-$$}
D=${DISPLAY_NUM:-97}
EMU="$KOROOT/koreader-emulator-x86_64-unknown-linux-gnu-debug/koreader"
LINK="$EMU/plugins/sliderule.koplugin"
LOG="$OUT/emulateur.log"

mkdir -p "$OUT"

# Le même verrou que boardgames.koplugin : un seul émulateur à la fois.
exec 9>/tmp/bg-emulateur.lock
flock 9

# $EMU est le dossier de données de KOReader. On efface les réglages de la règle
# (et leur .old : luasettings.lua relit <fichier>.old quand <fichier> manque).
if [ "${SMOKE_NOSAVES:-}" = 1 ]; then
  rm -f "$EMU"/settings/sliderule.lua "$EMU"/settings/sliderule.lua.old
fi

# Quand $LINK n'existait pas, c'est ce script qui l'a créé : restore doit le supprimer
# (rien à rétablir). Quand il existait, on restaure sa cible d'origine comme avant.
# (Ici $EMU/plugins peut être un lien vers plugins/ du checkout : le lien est alors
# créé à travers lui, puis supprimé par restore.)
ORIG=$(readlink "$LINK")
LINK_NEW=0
if [ ! -e "$LINK" ] && [ ! -L "$LINK" ]; then
  LINK_NEW=1
fi
restore() {
  # tue tout le groupe de processus de l'émulateur (lancé via setsid) ; jamais de pkill -f
  [ -n "${EPID:-}" ] && kill -- "-$EPID" 2>/dev/null
  if [ "$LINK_NEW" = 1 ]; then
    rm -f "$LINK"
  else
    ln -sfn "$ORIG" "$LINK"
  fi
  [ -n "${XPID:-}" ] && kill "$XPID" 2>/dev/null
}
trap restore EXIT INT TERM
ln -sfn "$HERE" "$LINK"

# (Le dossier personnel est passé en argument : sans lui KOReader démarre sur l'historique.)
# On NE passe PAS par `make run` / `nix run .#run` : l'étape « Install plugins »
# fait `rm -rf plugins` puis recrée les liens vers custom_plugins/, ce qui écraserait la
# redirection ci-dessus (on testerait alors le code du checkout principal, pas le worktree).
# On lance donc luajit directement, avec l'environnement lu dans le script
# `koreader-run` (PATH des outils, bibliothèque SDL3, pilote X11). Il est déjà dans
# /nix/store : on le cherche (le plus récent) plutôt que de réévaluer le flake
# (`nix eval` peut relancer des téléchargements du SDK Android).
WRAPPER=$(ls -t /nix/store/*-koreader-run/bin/koreader-run 2>/dev/null | head -1)
[ -r "$WRAPPER" ] || WRAPPER=$(cd "$KOROOT" && nix eval --raw .#apps.x86_64-linux.run.program 2>/dev/null)
if [ -r "$WRAPPER" ]; then
  SDL_LIB=$(grep -o '/nix/store/[^:]*sdl3-[^:]*-lib/lib' "$WRAPPER" | head -1)
  WPATH=$(grep '^export PATH=' "$WRAPPER" | head -1 | sed 's/^export PATH=//; s/^"//; s/"$//; s/:\$PATH$//')
else
  # Magasin nettoyé (pas de wrapper koreader-run construit) : on retrouve la
  # SDL3 utilisée par le build de l'émulateur, sinon la plus récente du magasin,
  # et on garde le PATH courant (Xvfb, xdotool, ImageMagick y sont déjà).
  SDL_LIB=$(grep -rho '/nix/store/[a-z0-9]*-sdl3-[0-9.]*-lib' \
    "$KOROOT/base/build/x86_64-unknown-linux-gnu-debug/cmake" 2>/dev/null | head -1)
  [ -n "$SDL_LIB" ] || SDL_LIB=$(ls -d /nix/store/*-sdl3-*-lib 2>/dev/null | sort -V | tail -1)
  [ -n "$SDL_LIB" ] && SDL_LIB="$SDL_LIB/lib"
  WPATH=
fi
[ -n "$SDL_LIB" ] || { echo "ÉCHEC : bibliothèque SDL3 introuvable" >&2; exit 2; }

Xvfb ":$D" -screen 0 1100x1500x24 -nolisten tcp >"$OUT/xvfb.log" 2>&1 &
XPID=$!
sleep 2
export DISPLAY=":$D"
unset WAYLAND_DISPLAY

setsid env PATH="$WPATH:$PATH" LC_MESSAGES=C SDL_VIDEODRIVER=x11 \
  EMULATE_READER_W=${SMOKE_W:-800} EMULATE_READER_H=${SMOKE_H:-1100} EMULATE_READER_DPI=160 \
  LD_LIBRARY_PATH="$SDL_LIB:${LD_LIBRARY_PATH:-}" \
  sh -c 'cd "$1" && exec ./luajit reader.lua -d "$2"' sh "$EMU" "$HOME" >"$LOG" 2>&1 &
EPID=$!

# attend le premier rafraîchissement d'écran (max 120 s)
i=0
while [ $i -lt 120 ]; do
  grep -q "refresh on logical rectangle" "$LOG" 2>/dev/null && break
  grep -q "luajit:" "$LOG" 2>/dev/null && break
  sleep 1; i=$((i+1))
done
sleep 3
if ! grep -q "refresh on logical rectangle" "$LOG"; then
  echo "ÉCHEC : l'émulateur n'a pas démarré (journal : $LOG)"; tail -15 "$LOG"; exit 2
fi

for w in $(xdotool search --onlyvisible --name . 2>/dev/null); do xdotool windowmove $w 0 34; done; sleep 2; import -window root "$OUT/start.png"
NAV=0
click() {
  xdotool mousemove "$1" "$2" click 1; sleep 2
  NAV=$((NAV+1)); import -window root "$OUT/clic$NAV.png" 2>/dev/null
}
if [ -n "${SMOKE_NAV:-}" ]; then
  # navigation personnalisée : "x,y;x,y;..." (le dernier clic doit ouvrir la règle)
  OLDIFS=$IFS; IFS=';'; for xy in $SMOKE_NAV; do IFS=$OLDIFS; click "${xy%,*}" "${xy#*,}"; IFS=';'; done; IFS=$OLDIFS
else
  click 400 50                      # menu
  click 250 70                      # onglet Outils (KOReader mémorise le dernier onglet)
  click 499 823                     # page 2 de l'onglet Outils
  click 200 413                     # Slide rule (sous-menu)
  click 90 140                      # Open
fi

run_step() {
  set -- $1
  case "$1" in
    click) click "$2" "$3" ;;
    wait)  sleep "$2" ;;
    shot)  import -window root "$OUT/$2.png" ;;
    key)   xdotool key "$2"; sleep 1 ;;
    hold)  xdotool mousemove "$2" "$3" mousedown 1; sleep 1.5; xdotool mouseup 1; sleep 2 ;;
    drag)
      x1=$2; y1=$3; x2=$4; y2=$5
      xdotool mousemove "$x1" "$y1" mousedown 1
      n=1
      while [ $n -le 5 ]; do
        xdotool mousemove $((x1 + (x2 - x1) * n / 5)) $((y1 + (y2 - y1) * n / 5))
        sleep 0.2
        n=$((n+1))
      done
      xdotool mouseup 1; sleep 2
      ;;
    *)     echo "étape inconnue : $*" >&2 ;;
  esac
}
for etape in "$@"; do run_step "$etape"; done

sleep 3
import -window root "$OUT/final.png" 2>/dev/null
if grep -q "Traceback\|attempt to\|luajit:\|stack traceback" "$LOG"; then
  echo "ÉCHEC : erreur dans l'émulateur (journal : $LOG)"
  grep -n -B1 -A8 "luajit:\|attempt to\|stack traceback" "$LOG" | head -40
  exit 1
fi
echo "OK : aucune erreur dans le journal ($LOG ; captures dans $OUT)"
exit 0
