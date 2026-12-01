#!/bin/sh
# logout.sh — déconnexion (menu de session panels/SessionPanel.qml, tuile « Quitter » de la page Grid).
# 1. demande à chaque fenêtre de se fermer (comme un clic sur ×) : navigateur, éditeurs… enregistrent leur état
# 2. attend au plus 3 s qu'elles soient parties
# 3. quitte Hyprland (hl.dsp.exit) → la session se termine, SDDM réaffiche son écran de connexion
# Pas de hyprshutdown : sa fenêtre « Forcer l'arrêt » n'a pas le thème. Pas de `loginctl kill/terminate-session` :
# il tuait aussi le relais de SDDM (« Process crashed » → pas d'écran de connexion).
# Journal de la dernière déconnexion : ~/.cache/quickbar/logout.log
LOG="$HOME/.cache/quickbar/logout.log"
mkdir -p "${LOG%/*}"
exec >"$LOG" 2>&1
date

clients() { hyprctl clients -j | jq -r '.[] | select(.mapped) | .address'; }
lua=""
for a in $(clients); do lua="$lua hl.dispatch(hl.dsp.window.close({ window = 'address:$a' }))"; done
[ -n "$lua" ] && hyprctl eval "$lua"

for _ in 1 2 3 4 5 6; do                 # 6 × 0,5 s
    [ -z "$(clients)" ] && break
    sleep 0.5
done
echo "restantes : $(clients | wc -l)"
hyprctl eval 'hl.dispatch(hl.dsp.exit())'
