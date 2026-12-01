#!/bin/bash
# /* ---- 💫 https://github.com/JaKooLit 💫 ---- */  ##
# Scripts for refreshing, waybar, rofi, swaync, wallust

SCRIPTSDIR=$HOME/.config/hypr/scripts
LOGDIR="$HOME/.config/quickshell/Quick-Bar/scripts/rgb/script"
UserScripts=$HOME/.config/hypr/UserScripts

# Define file_exists function
file_exists() {
    if [ -e "$1" ]; then
        return 0  # File exists
    else
        return 1  # File does not exist
    fi
}
# 1. Se placer dans le dossier du thème et compiler
cd ~/.themes/gtk || exit 1
npm run build
# icônes de dossiers aux couleurs du fond (thème Avalon-Wallust, ~/.local/bin/avalon-wallust)
"$HOME/.local/bin/avalon-wallust" >/dev/null 2>&1 || true

# 2. Changer temporairement de thème pour forcer GTK à relire gtk.css.
# On revient TOUJOURS sur le thème wallust (« gtk », comme gtk-3.0/settings.ini) : relire le thème courant puis le
# remettre restait bloqué sur Tokyonight quand deux rafraîchissements se chevauchaient (Thunar ne changeait plus de couleur).
CURRENT_THEME=gtk
gsettings set org.gnome.desktop.interface gtk-theme 'Tokyonight-Dark-BL-LB' # Un thème sûr
gsettings set org.gnome.desktop.interface icon-theme 'Avalon-Icons'   # idem pour recharger les icônes recolorées

# 3. Attendre un peu pour éviter les crashs
sleep 0.5

# 4. Appliquer le nouveau thème GTK
gsettings set org.gnome.desktop.interface gtk-theme "$CURRENT_THEME"
gsettings set org.gnome.desktop.interface icon-theme 'Avalon-Wallust'

# 5. Relancer xsettingsd pour forcer l'application des changements
killall xsettingsd &>/dev/null
sleep 0.2
xsettingsd & disown

# reload openrgb
SEQ=$(cat $LOGDIR/sequence.txt)
# added since wallust sometimes not applying
killall -SIGUSR2 swaync

# some process to kill
for pid in $(pidof rofi swaync swaybg); do
    kill -SIGUSR1 "$pid"
done

# relaunch swaync
sleep 0.5
swaync > /dev/null 2>&1 &

# watcher + contrôleurs tués puis relancés (évite les contrôleurs orphelins en double)
bash "$HOME/.config/quickshell/Quick-Bar/scripts/rgb/rgb_watch.sh" restart

# Relaunching rainbow borders if the script exists
sleep 1
if file_exists "${UserScripts}/RainbowBorders.sh"; then
    ${UserScripts}/RainbowBorders.sh &
fi

# Update Windsurf colors from wallust palette
# mode Coding actif : c'est lui qui règle Windsurf (Quiet Light en clair) — ne pas l'écraser
[ -f "$HOME/.cache/quickbar/coding-mode" ] || python3 /home/florian/.config/wallust/hooks/windsurf-theme.py &

# Warp : il ne relit pas un thème modifié, seulement settings.toml à chaud → aller-retour de system_theme
# (true puis false) = il recharge le thème wallust (~/.local/share/warp-terminal/themes/wallust.yaml) sans être relancé
WS="$HOME/.config/warp-terminal/settings.toml"
warp_sys() { local s; s=$(sed "s/^system_theme = .*/system_theme = $1/" "$WS") && printf '%s\n' "$s" > "$WS"; }  # même inode : la surveillance de Warp suit
if pgrep -x warp >/dev/null && grep -q '^system_theme = false' "$WS" 2>/dev/null; then
    warp_sys true; sleep 1; warp_sys false
fi

# Regenerate matugen colors if enabled in game launcher config
LAUNCHER_CONFIG="$HOME/.config/quickshell/game-launcher/config.toml"
if grep -q 'use_matugen\s*=\s*true' "$LAUNCHER_CONFIG" 2>/dev/null; then
    WALLPAPER=$(swww query | grep "$(hyprctl monitors | awk '/^Monitor/{name=$2} /focused: yes/{print name}')" | sed 's/.*image: //')
    if [ -n "$WALLPAPER" ] && [ -f "$WALLPAPER" ]; then
        matugen image "$WALLPAPER" --source-color-index 0 &
    fi
fi

exit 0
