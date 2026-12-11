local T = require("gettext")
local FR = {
  ["Slide rule"] = "Règle à calcul",
  ["Circular slide rule."] = "Règle à calcul circulaire.",
  ["Open"] = "Ouvrir",
  ["Settings"] = "Paramètres",
  ["Reset"] = "Réinitialiser",
  ["Circular mode"] = "Mode circulaire",
  ["Angle unit"] = "Unité d'angle",
  ["Named settings"] = "Réglages nommés",
  ["Save current settings…"] = "Enregistrer les réglages actuels…",
  ["Name"] = "Nom",
  ["Save"] = "Enregistrer",
  ["Load"] = "Charger",
  ["Delete"] = "Supprimer",
  ["Overwrite?"] = "Écraser ?",
  ["Delete this preset?"] = "Supprimer ce réglage ?",
  ["Degrees"] = "Degrés",
  ["Grads"] = "Grades",
  ["Radians"] = "Radians",
  ["Mils"] = "Millièmes",
  ["Landscape orientation"] = "Orientation paysage",
  ["Rings"] = "Anneaux",
  ["Ring"] = "Anneau",
  ["Ring %d: %s / %s (%s)"] = "Anneau %d : %s / %s (%s)",
  ["Ring %d: %s / %s (%s, %s)"] = "Anneau %d : %s / %s (%s, %s)",
  ["Inner scale"] = "Échelle intérieure",
  ["Outer scale"] = "Échelle extérieure",
  ["None"] = "Aucune",
  ["Movable"] = "Mobile",
  ["Group"] = "Groupe",
  ["Group A"] = "Groupe A",
  ["Group B"] = "Groupe B",
  ["Group C"] = "Groupe C",
  ["Group D"] = "Groupe D",
  ["movable"] = "mobile",
  ["fixed"] = "fixe",
  ["Remove ring"] = "Supprimer l'anneau",
  ["Add a ring"] = "Ajouter un anneau",
  ["Add a custom scale…"] = "Ajouter une échelle personnalisée…",
  ["Add a custom scale"] = "Ajouter une échelle personnalisée",
  ["Remove a custom scale"] = "Supprimer une échelle personnalisée",
  ["No custom scale to remove"] = "Aucune échelle personnalisée à supprimer",
  ["Close"] = "Fermer",
  ["File manager"] = "Gestionnaire de fichiers",
  ["The label is required."] = "Le nom est obligatoire.",
  ["Minimum and maximum must be numbers."] = "Le minimum et le maximum doivent être des nombres.",
  ["Label"] = "Nom",
  ["Formula in x (Lua, math.*)"] = "Formule en x (Lua, math.*)",
  ["Minimum"] = "Minimum",
  ["Maximum"] = "Maximum",
  ["Decades (empty: automatic)"] = "Décades (vide : automatique)",
  ["Cancel"] = "Annuler",
  ["Add"] = "Ajouter"
}
local _
_ = function(msgid)
  if (T.current_lang or "C"):sub(1, 2) == "fr" then
    return FR[msgid] or T(msgid)
  else
    return T(msgid)
  end
end
return {
  _ = _
}
