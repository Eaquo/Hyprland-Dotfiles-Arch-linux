#!/bin/bash
# Thème Plymouth « hypr-cachy-chase » (plan T1+B) : goutte Hyprland + lumière qui tourne, « ❯ cachyos » qui se
# tape puis « CachyOS » avec un reflet. Construit dans ./build/<nom>/ sans sudo.
#   ./build.sh            construire seulement
#   ./build.sh --test     construire, installer, choisir le thème, puis l'afficher 20 s dans une fenêtre (X11)
#                         — l'initramfs n'est pas touché, le démarrage garde l'ancien thème
#   ./build.sh --install  construire, installer, choisir le thème et reconstruire l'initramfs (pour le démarrage)
# Dépendances : plymouth python-pillow librsvg curl ttf-fira-sans ttf-jetbrains-mono (optipng facultatif)
# Réglages :
TOUR=4.5       # durée d'un tour de lumière, en secondes (le texte s'écrit et s'efface sur deux tours)
TICKS=4        # rafraîchissements Plymouth (50 Hz) par image : 4 = 12,5 images/s, comme le thème NixOS
TRAIL=120      # longueur de la traînée, en degrés
DIM=0.3        # luminosité d'une zone éteinte, 0 à 1
HEIGHT=380     # hauteur de la goutte en pixels, affichée 1:1 (~26 % d'un écran 1440p)
GLITCH=1       # 0 = sans parasites ; 1 = une rafale de parasites sur la goutte à chaque tour
set -e
cd "$(dirname "$0")"
NAME=hypr-cachy-chase
OUT=build/$NAME
THEMEDIR=/usr/share/plymouth/themes/$NAME
FRAMES=$(python3 -c "print(round($TOUR * 50 / $TICKS))")

rm -rf build && mkdir -p "$OUT"
# Logo officiel de Hyprland : téléchargé ici, jamais versionné (licence ARR, voir hypr.land/trademark-usage)
[ -s hypr-header.svg ] || curl -fsSL -o hypr-header.svg \
    https://raw.githubusercontent.com/hyprwm/Hyprland/main/assets/logo/header.svg
python3 -I chase.py layers build/raw "$FRAMES" "$TRAIL" "$DIM" "$HEIGHT"
if [ "$GLITCH" -gt 0 ]; then
    mkdir -p build/drop && mv build/raw/frame-*.png build/drop/
    python3 -I logo-glitch.py build/drop build/raw 1
fi
mv build/raw/*.png "$OUT/"
rm -rf build/raw build/drop
command -v optipng >/dev/null && optipng -quiet -o1 "$OUT"/*.png

sed -e "s/DROP_FRAMES_PLACEHOLDER/$FRAMES/" -e "s/TICKS_PER_FRAME_PLACEHOLDER/$TICKS/" theme.script > "$OUT/$NAME.script"
cat > "$OUT/$NAME.plymouth" <<EOF
[Plymouth Theme]
Name=$NAME
Description=Goutte Hyprland, invite de terminal puis CachyOS (d'après plymouth-nixos-chase)
ModuleName=script

[script]
ImageDir=$THEMEDIR
ScriptFile=$THEMEDIR/$NAME.script
EOF
echo "Thème construit : $OUT ($(ls "$OUT"/*.png | wc -l) images, $(du -sh "$OUT" | cut -f1)), un tour = ${TOUR} s"

install_theme() {
    sudo rm -rf "$THEMEDIR" && sudo cp -r "$OUT" "$THEMEDIR"
}

case "${1:-}" in
--test)
    install_theme
    sudo plymouth-set-default-theme "$NAME"         # sans -R : le démarrage n'est pas modifié
    sudo pkill -x plymouthd 2>/dev/null || true
    # plymouth.ignore-udev : pas de carte graphique trouvée par udev → Plymouth prend le rendu X11 (une fenêtre)
    sudo env DISPLAY="$DISPLAY" plymouthd --debug --debug-file=/tmp/plymouth-test.log \
        --kernel-command-line="splash plymouth.ignore-udev"
    sudo plymouth show-splash
    echo "Affiché dans une fenêtre pendant 20 s… (journal : sudo tail /tmp/plymouth-test.log)"
    sleep 20
    sudo plymouth quit || true
    sudo pkill -x plymouthd 2>/dev/null || true
    ;;
--install)
    install_theme
    sudo plymouth-set-default-theme -R "$NAME"      # -R : reconstruit l'initramfs
    echo "Installé pour le démarrage : $NAME (retour : sudo plymouth-set-default-theme -R cachyos)"
    ;;
esac
