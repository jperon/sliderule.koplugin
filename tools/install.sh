#!/bin/sh
# Prépare un répertoire d'installation pour sliderule.koplugin.
#
# Usage : tools/install.sh DEST
#
# DEST doit être hors du dépôt (sauf sous tmp/, ignoré). Rien n'est envoyé à
# la liseuse : le résultat est un arbre à copier dans koreader/plugins/.
# Le chargeur a besoin des .moon, de leurs sidecars .lua.sha256 et de la
# bibliothèque MoonScript embarquée, en plus des .lua déjà compilés.
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
PLUGIN_DIR=$(cd "$SCRIPT_DIR/.." && pwd)

DEST=${1:-}
if [ -z "$DEST" ]; then
    echo "ERREUR : DEST manquant (usage : tools/install.sh DEST)" >&2
    exit 1
fi
DEST_PARENT=$(cd "$(dirname "$DEST")" 2>/dev/null && pwd) || {
    echo "ERREUR : répertoire parent introuvable : $DEST" >&2
    exit 1
}
DEST="${DEST_PARENT}/$(basename "$DEST")"
case "${DEST}/" in
    "${PLUGIN_DIR}/tmp/"*) ;;  # espace de travail ignoré
    "${PLUGIN_DIR}/"*)
        echo "ERREUR : destination $DEST est dans le dépôt du plugin" >&2
        exit 1
        ;;
esac

echo "== installation dans ${DEST}"
mkdir -p "$DEST"
# Modules d'exécution, avec leurs sources et empreintes, sous-dossiers compris.
(cd "$PLUGIN_DIR" && find . -type d \
    \( -name test -o -name tools -o -name moonscript -o -name tmp \) -prune -o \
    -type f \( -name '*.lua' -o -name '*.moon' -o -name '*.lua.sha256' \) -print) |
while IFS= read -r f; do
    mkdir -p "$DEST/$(dirname "$f")"
    cp "$PLUGIN_DIR/$f" "$DEST/$f"
done
rm -rf "$DEST/moonscript"
cp -R "$PLUGIN_DIR/moonscript" "$DEST/"

# Un arbre tronqué ne doit pas partir vers la liseuse.
for f in main.lua _meta.lua \
         sliderule_main.lua sliderule_main.moon sliderule_main.lua.sha256 \
         sliderule/scales.lua sliderule/scales.moon sliderule/scales.lua.sha256 \
         sliderule/model.lua sliderule/model.moon sliderule/model.lua.sha256 \
         sliderule/geometry.lua sliderule/geometry.moon sliderule/geometry.lua.sha256 \
         moonscript.lua moonscript/init.lua moonscript/parse/slow.lua; do
    if [ ! -s "${DEST}/${f}" ]; then
        echo "ERREUR : installation incomplète : ${DEST}/${f} absent ou vide" >&2
        exit 1
    fi
done
echo "Installation prête : ${DEST}"
echo "Copier ce répertoire comme koreader/plugins/sliderule.koplugin/."
