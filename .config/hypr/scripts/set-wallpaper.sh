#!/bin/bash
# Applique un wallpaper STATIQUE sans awww.
# Met à jour les marqueurs (symlink rofi + copie effects) puis régénère wallust.
# Quickshell (Quick-Bar) rend l'image et réagit à wal.json.
#
# Usage: set-wallpaper.sh /chemin/vers/image.jpg

wp="$1"
[ -f "$wp" ] || { echo "wallpaper introuvable: $wp" >&2; exit 1; }

# Marqueur symlink (lu par Quickshell + rofi)
ln -sf "$wp" "$HOME/.config/rofi/.current_wallpaper"

# Copie pour les "wallpaper effects" / SDDM
mkdir -p "$HOME/.config/hypr/wallpaper_effects"
cp -f "$wp" "$HOME/.config/hypr/wallpaper_effects/.wallpaper_current"
# Image d'origine pour les effets de Quick-Bar (scripts/system/wall-effect.sh) — pas pour un fond déjà modifié
case "$wp" in "$HOME/.cache/quickbar/wall-effect-"*) ;; *) printf '%s\n' "$wp" > "$HOME/.config/hypr/wallpaper_effects/.wallpaper_source" ;; esac

# Régénère la palette (skip séquences terminal) — mode Coding actif : son thème fixe à la place → wal.json change → Quickshell recharge
{ "$HOME/.config/quickshell/Quick-Bar/scripts/system/coding-mode.sh" theme || wallust run "$wp" -s >/dev/null 2>&1; pkill -USR1 -x kitty; bash "$HOME/.config/hypr/scripts/Refresh.sh"; } >/dev/null 2>&1 &  # USR1 = kitty recharge couleurs + shader ; Refresh = GTK/swaync/rofi/OpenRGB…

# Matugen pour Steam (Millennium › Material-Theme, ~/.config/matugen/config.toml [templates.millennium]).
# Quick-Bar sur matugen : il le lance déjà lui-même, avec ses réglages (Réglages › Couleurs) → pas de doublon.
if ! grep -qE '^palette *= *"matugen"' "$HOME/.config/quickshell/Quick-Bar/config.toml" 2>/dev/null; then
    matugen image "$wp" --prefer saturation -m dark -t scheme-tonal-spot >/dev/null 2>&1 &
fi

echo "$wp"
