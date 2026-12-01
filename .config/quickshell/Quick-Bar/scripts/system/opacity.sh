#!/bin/sh
# opacity.sh opaque | restore — transparence des fenêtres coupée / rétablie (tuile « Transparence » des réglages
# rapides, mode Coding : scripts/system/coding-mode.sh).
#   Hyprland : chaque fenêtre passe à 1.0 (son opacité d'avant est notée dans $REC) + règle temporaire pour celles
#              ouvertes ensuite ; restore remet les valeurs notées et recharge la config (retire la règle).
#   kitty    : son propre fond (background_opacity) — joint par son socket (listen_on unix:@kitty dans kitty.conf,
#              kitty y ajoute « -pid ») ; dynamic_background_opacity yes est nécessaire pour le changer à chaud.
# Marqueur : $REC existe = transparence coupée.
REC="$HOME/.cache/quickbar/opaque"
mkdir -p "${REC%/*}"

kitty_all() {   # kitty_all <opacité> : tous les kitty ouverts
    for s in $(ss -xlH 2>/dev/null | grep -o '@kitty-[0-9]*' | sort -u); do
        kitten @ --to "unix:$s" set-background-opacity --all "$1" >/dev/null 2>&1 &
    done
    wait
}

case "${1:-}" in
opaque)
    lua=""
    for a in $(hyprctl clients -j | jq -r '.[].address'); do
        grep -q "^$a " "$REC" 2>/dev/null || \
            echo "$a $(hyprctl getprop "address:$a" opacity) $(hyprctl getprop "address:$a" opacity_inactive)" >> "$REC"
        lua="$lua hl.dispatch(hl.dsp.window.set_prop({ window = 'address:$a', prop = 'opacity', value = '1.0 override' }))"
        lua="$lua hl.dispatch(hl.dsp.window.set_prop({ window = 'address:$a', prop = 'opacity_inactive', value = '1.0 override' }))"
    done
    touch "$REC"
    hyprctl eval "hl.window_rule({ match = { class = '.*' }, opacity = '1.0 override 1.0 override' })$lua" >/dev/null 2>&1
    kitty_all 1
    ;;
restore)
    [ -f "$REC" ] || exit 0
    lua=""
    while read -r a o oi; do
        case "$o$oi" in *[!0-9.]*|"") continue ;; esac           # fenêtre fermée depuis : getprop vide
        lua="$lua hl.dispatch(hl.dsp.window.set_prop({ window = 'address:$a', prop = 'opacity', value = '$o' }))"
        lua="$lua hl.dispatch(hl.dsp.window.set_prop({ window = 'address:$a', prop = 'opacity_inactive', value = '$oi' }))"
    done < "$REC"
    rm -f -- "$REC"
    hyprctl reload >/dev/null 2>&1                               # retire la règle temporaire
    [ -n "$lua" ] && hyprctl eval "$lua" >/dev/null 2>&1
    kitty_all "$(sed -n 's/^background_opacity *//p' "$HOME/.config/kitty/kitty.conf" | head -1)"
    ;;
*) echo "usage : opacity.sh opaque | restore" >&2; exit 2 ;;
esac
