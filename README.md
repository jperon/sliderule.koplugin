# Slide rule (sliderule.koplugin)

Règle à calcul circulaire (ou plate) pour KOReader, portée de l'application
web `sliderule` (CoffeeScript). **Outils → Slide rule** ouvre la règle en plein
écran ; elle est aussi disponible via l'action `sliderule_open` du Dispatcher.

## Utilisation

- **Glisser** sur un anneau rotatif tourne cet anneau ; glisser dans le vide
  central tourne toute la règle ; glisser sur le reste déplace le curseur.
  Le tap place le curseur à l'angle touché. Pendant le glissement l'écran
  n'est rafraîchi qu'au plus ~12 fois par seconde avec un aperçu rapide
  (contours, toutes les graduations, leurs chiffres et les lettres d'échelle,
  sans les remplissages larges) ; au lâcher, la règle s'arrête à la position
  du doigt et est redessinée en entier une seule fois.
- **Groupes d'anneaux** : un anneau (ou une bande, mode plat) peut rejoindre
  un groupe A–D depuis son menu d'édition ; tourner l'un des membres fait
  tourner les autres du même angle, et « Mobile » s'applique au groupe entier.
- **Menu** : un tap dans la zone de menu de KOReader (bande du haut, comme
  dans le lecteur) ouvre le menu du haut ; la touche Menu l'ouvre aussi. Son
  onglet « Slide rule » regroupe tous les réglages : réinitialiser, mode
  circulaire ou plat, unité d'angle des échelles trigonométriques S, T et ST
  (degrés, grades, radians ou millièmes ; en radians les graduations s'affichent
  en fractions de π), orientation paysage (rétablie à la fermeture de la règle),
  édition des anneaux, ajouter ou supprimer une échelle personnalisée, et
  réglages nommés (enregistrer l'état courant sous un nom, le recharger ou le
  supprimer).
  Les autres onglets donnent le gestionnaire de fichiers et le menu principal
  de KOReader.
- **Retour / Close** ferme la règle.
- Les valeurs lues sous le curseur sont affichées dans une bande en bas de
  l'écran : plusieurs lectures par ligne, autant que la largeur le permet.
  La règle (anneaux ou bandes) occupe le reste de l'écran.

Une échelle perso se définit par un label, une formule Lua en `x` (seul
`math` est accessible, par exemple `math.log10(x) / 2`), un minimum, un
maximum et un nombre de décades optionnel (vide : décades déduites de la
plage). Une formule invalide est signalée par un message, jamais par un
plantage. L'échelle ajoutée est placée sur la première tranche d'anneau libre
pour être visible tout de suite.

L'état (anneaux, rotations, curseur, échelles perso, mode plat)
est persisté dans `settings/sliderule.lua` du répertoire de données KOReader,
rechargé à l'ouverture et sauvegardé à la fermeture comme après chaque
changement de menu.

## Installation

Copier tout ce répertoire dans `koreader/plugins/sliderule.koplugin/` :

```
koreader/plugins/sliderule.koplugin/
├── _meta.lua
├── main.lua                  # chargeur à empreintes, écrit à la main
├── sliderule_main.lua / .moon / .lua.sha256   # interface KOReader
├── sliderule_settings.lua / .moon / .lua.sha256  # menus de réglages
├── sliderule/
│   ├── scales.lua / .moon / .lua.sha256       # logique pure
│   ├── model.lua / .moon / .lua.sha256        # logique pure
│   ├── geometry.lua / .moon / .lua.sha256     # logique pure
│   ├── raster.lua / .moon / .lua.sha256       # logique pure
│   └── koreader_painter.lua / .moon / .lua.sha256
├── moonscript.lua
└── moonscript/               # compilateur embarqué (repli)
```

`moonc` n'est **pas** nécessaire sur la liseuse : le compilateur embarqué
(`moonscript.lua`, `moonscript/`) ne sert que de repli et `lpeg` vient de
KOReader. `tools/install.sh DEST` prépare un arbre d'installation hors du
dépôt et vérifie que sources, sidecars et compilateur sont présents.

## Chargeur à empreintes

`main.lua` installe un chercheur en tête de `package.loaders` : pour un nom
`a.b`, il cherche `a/b.moon` puis `a/b/init.moon`. Quand le sidecar
`a/b.lua.sha256` contient le sha256 exact du `.moon`, le `.lua` compilé est
chargé ; sinon le `.moon` est compilé avec la bibliothèque embarquée et le
`.lua`/sidecar sont réécrits au mieux. Un côté `.lua` périmé ou absent ne fait
jamais échouer le démarrage.

## Développement

Après modification d'un `.moon` :

```
moonc -p sliderule/scales.moon > sliderule/scales.lua
tools/refresh-lua.sh        # tous les modules + sidecars
```

`tools/refresh-lua.sh` parcourt récursivement les `.moon` d'exécution (hors
`test/`, `tools/`, `moonscript/`, `tmp/`) et régénère chaque `.lua` avec
`moonc -p` et son `.lua.sha256` (64 hexadécimaux, sans saut de ligne). Les
`.lua` et sidecars régénérés se committent avec le `.moon`.

## Architecture

La logique est séparée du rendu : les quatre modules de `sliderule/` qui
suivent ne dépendent **pas** de KOReader et peuvent tourner sous un simple
`luajit` (c'est ce que teste `test/logic_spec.lua`).

Les anneaux sont numérotés **de l'intérieur vers l'extérieur** (`rings[1]` =
anneau le plus interne), conformément au modèle conceptuel de la référence
(« ring 0 = innermost »). La configuration de référence, elle, est ordonnée
de l'extérieur vers l'intérieur : `model.DEFAULT_RING_SPECS` en est l'inverse
(anneau interne : D extérieur fixe ; anneau suivant : C intérieur rotatif).

### `sliderule.scales`

Fabrique d'échelle graduée, équivalent de la classe `Scale` de référence.

```
new_scale(opts) -> scale
  opts : {label, formula, formula_text, range={min,max}, decades,
          color, side="outer"|"inner", ticks="auto"|table, builtin}
scale:eval(x) -> number|NaN
scale:compile() -> bool
scale:value_to_angle(x) -> angle|nil          -- [0, 360)
scale:angle_to_value(angle) -> value|nil      -- dichotomie, 61 itérations
scale:generate_ticks(min_angle=1.5) -> {{value, level}, ...}
scale:to_json() -> table
compile_formula(expr) -> fn | nil, message    -- sandbox limitée à math
format_tick_label(value, scale) -> string
is_finite(v), log10(v)
builtin_scales                                -- D, C, A, B, K, L, S, T, ST, sqrt
scale_by_label(label, list?)
```

`formula` est une fonction Lua pour les échelles intégrées, ou une expression
Lua en `x` pour les échelles personnalisées (ex. `math.log10(x) / 2`). Elle est
compilée par `load()` dans un environnement qui ne contient que `math` (avec
`log10` fourni s'il manque) : une formule invalide est signalée par
`scale.error` / `nil, message`, jamais par une exception.

### `sliderule.model`

État de la règle, équivalent de la configuration de l'application.

```
new_model(opts) -> model
model.rings                 -- {inner=Scale|nil, outer=Scale|nil, rotatable, rotation}
model.cursor_angle, model.global_rotation
model.custom_scales, model.min_tick_angle
model:all_scales() -> list
model:scale_by_label(label) -> Scale|nil
model:read_at_cursor() -> {{scale, value, ring, side}, ...}
model:serialize() -> table   -- table Lua simple
model:restore(data) -> model
model:export_scales() -> {definition, ...}
model:import_scales(defs) -> imported_count, {{label, message}, ...}
model:add_custom_scale(opts) -> Scale|nil, message
model:remove_scale(label)
model:reset()
```

La sérialisation et l'import/export manipulent des tables Lua
« JSON-compatibles » uniquement : aucun encodeur/décodeur JSON n'est inclus.

### `sliderule.geometry`

Disposition, primitives de dessin et glisser-déposer, sans événements DOM.

```
new_layout{width, height, mode="circular"|"flat", rings, cursor_angle,
           global_rotation, min_tick_angle, off_center, precise,
           bottom_inset, is_visible=fn} -> layout
layout:resize(w, h)
layout:ring_radii(index) -> {outer, inner}       -- circulaire
layout:band_y_range(index) -> {top, bottom}      -- plat
layout:angle_of(x, y), layout:radius_of(x, y)
layout:hit_test(x, y) -> ring_index|nil
layout:down(x, y) -> event|nil                   -- {type="ring"|"global"|"cursor", ...}
layout:move(x, y) -> event|nil
layout:up()
layout:primitives(opts) -> {primitive, ...}
```

`primitives{light = true}` produit l'aperçu utilisé pendant le glissement :
les mêmes graduations (toutes, mêmes coordonnées et épaisseurs), les mêmes
chiffres, lettres d'échelle et curseur que le rendu complet ; seuls les
remplissages larges (disque de fond, ombrage des anneaux rotatifs) sont omis,
et il suppose un fond déjà propre. Tous les traits coûtent ~1,5 ms par image,
négligeable à l'affichage : rien n'est retiré qui gênerait l'ajustement précis.
En plat il n'y a aucun remplissage large : l'aperçu léger est identique au
rendu complet. Sans option, le rendu complet est inchangé et reste le défaut.

Primitives indépendantes du moteur :

```
{kind="line",   x1, y1, x2, y2, w, color}
{kind="text",   x, y, text, size, angle, color}
{kind="circle", cx, cy, r, w, color}
```

`w` est l'épaisseur du trait ; `w = 0` signifie un disque plein. Le texte est
centré sur `(x, y)` et tourné de `angle` degrés (0 = horizontal). Les positions
et rotations sont en degrés, 0 = midi. Les couleurs sont des niveaux de gris
symboliques pour liseuse e-ink (`geometry.colors`, 0 = noir, 1 = blanc), sans
transparence.

Le mode plat reprend la disposition de `FlatRuler` (bandes horizontales,
marges de 4,5 %, seuil de lisibilité de 3 px par graduation) : une rotation
d'anneau y devient un décalage horizontal, 360° = une largeur de bande.

En circulaire, la largeur des anneaux suit la référence
(`ringWidth = outerRadius / (nCircles * 1.5 + 1)`) : le moyeu central reste
vide pour la rotation globale, et la longueur des graduations est plafonnée à
20 px, si bien que majeures, moyennes et mineures restent nettement
distinctes sans longs traits radiaux qui traversent les chiffres. En plat, les
bandes sont hautes de `min(hauteur / (nBandes * 1.5 + 1), plafond)` (le
plafond de 110 px de la référence, mis à l'échelle de l'écran par la couche
KOReader) et centrées verticalement ; le curseur ne traverse que les bandes et
les étiquettes sont placées au-delà des graduations. `bottom_inset` réserve la
bande de lectures en bas de l'écran dans les deux modes.

### `sliderule.raster`

Rasterisation d'un segment épais et de cercles en rectangles entiers, pure
elle aussi :

```
raster_segment(x1, y1, x2, y2, w)       -> {{x, y, w, h}, ...}
raster_disc(cx, cy, r)                  -> {{x, y, w, h=1}, ...}
raster_annulus(cx, cy, r_outer, r_inner) -> {{x, y, w, h=1}, ...}
```

Les pixels de Bresenham (extrémités comprises) sont couverts par des carrés
`w × w` fusionnés en runs le long de l'axe dominant : un segment horizontal ou
vertical donne un seul rectangle, une diagonale un rectangle par pas. Un
moteur qui ne sait peindre que des rectangles alignés sur les axes peut donc
tracer toutes les graduations. Les coordonnées et l'épaisseur sont arrondies à
l'entier, l'épaisseur est au minimum 1.

Un disque est balayé ligne par ligne (jamais pixel par pixel) : un rectangle de
hauteur 1 par ligne de centres de pixels situés à distance ≤ `r`. L'anneau est
ce disque privé du trou ouvert de rayon `r_inner` : une ligne qui traverse le
trou donne deux rectangles, un seul sinon. C'est ce qui remplace les appels
lents à `Blitbuffer:paintCircle` pour les disques pleins et les traits épais
dans la couche KOReader.

### Couche KOReader

- `sliderule.koreader_painter` : `paint(bb, primitives)` dessine les
  primitives sur un Blitbuffer (`paintRect`, `paintCircle`, `RenderText`) ;
  `to_color(g)` convertit un gris symbolique `g ∈ [0, 1]` en
  `Blitbuffer.Color8(floor(g * 255))`. Le texte est centré, jamais tourné :
  l'angle d'une primitive texte est accepté puis ignoré (limite assumée).
- `sliderule_main` : entrée de menu, widget plein écran (`InputContainer`),
  gestes pan/hold_pan et leurs relâchements, menu du haut (`TouchMenu` avec
  les zones de menu de KOReader), bande de lectures et persistance
  `LuaSettings`. Aucun calcul d'échelle ni de géométrie n'y est fait :
  c'est uniquement du câblage.
- `sliderule_settings` : entrées de menu (`menu_items`) partagées par
  l'entrée Outils du plugin et l'onglet de réglages du widget ; elles
  manipulent le modèle via une petite interface (`get_model`, `get_flat`,
  `set_flat`, `save`, `place_scale`) sans calcul d'échelle ni de géométrie.
  `MultiInputDialog` sert à la saisie des échelles perso et `InfoMessage` aux
  erreurs.

## Tests

```
test/run.sh                     # toute la suite, sous nice -n 19
luajit test/logic_spec.lua       # logique pure (scales, model, geometry, raster)
luajit test/cache_spec.lua       # sidecars et .lua à jour (moonc requis)
test/loader_fallback.sh         # repli du chargeur dans /tmp, luajit de l'émulateur
```

## Limites de ce port

- Le texte des primitives est toujours centré et jamais tourné : la référence
  incline les numéros circulaires. En mode plat, la largeur de texte est
  approximée (pas de canvas pour la mesurer) pour filtrer les étiquettes qui
  se chevauchent.
- Les teintes de fond et d'anneau rotatif sont exprimées avec les primitives
  disponibles (disque plein `w=0`, cercle tracé épais couvrant l'anneau) ; il
  n'y a pas de primitive de remplissage d'anneau dédiée.
- Les couleurs hexadécimales de la référence restent dans les données `Scale`
  (persistance), mais la géométrie émet des gris symboliques e-ink.
- Les formules personnalisées sont des expressions **Lua** (`math.*`), pas
  JavaScript (`Math.*`) ; import/export conserve le texte tel quel.
- L'interface ne permet pas de réordonner les échelles entre anneaux : une
  échelle perso ajoutée prend la première tranche libre.
