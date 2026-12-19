# Lancer une commande (comme rofi -show run), branché sur fish : maj+entrée la lance dans un terminal (kitty)
#   vide         → tes dernières commandes (historique fish)
#   en tapant    → l'historique qui contient le texte, puis l'autocomplétion de fish (ligne complète)
#   entrée       → lancée par fish (syntaxe fish) et ajoutée à l'historique fish
# Aussi ouvert depuis le lanceur Tableau en tapant « > ».
TEMPLATE=input
ICON="󰆍"
PLACEHOLDER="Commande fish…  (⇥ compléter)"
COMPLETE=1
KEYS=("Shift-Return")
TABS=("󰀻|apps|apps" "󰉋|files|files" "󰆍|term|command" "󰖯|window|windows")

# fish sans config (rapide, pas de fastfetch) mais avec ton historique
qbfish() { fish --no-config -c "set -g fish_history fish; $1" -- "${@:2}" 2>/dev/null; }

live() {
    local q="${1#>}"; q="${q# }"
    if [ -z "$q" ]; then qbfish 'history --max=40'; return; fi
    {
        qbfish 'history search --contains --max=8 -- $argv[1]' "$q"
        # autocomplétion : fish complète le dernier mot ; on recolle le début de la ligne
        local head=""; [[ "$q" == *" "* ]] && head="${q% *} "
        qbfish 'complete -C $argv[1]' "$q" | cut -f1 | head -20 | awk -v h="$head" '{ print h $0 }'
    } | awk '!seen[$0]++' | head -30
}

# ajoute à l'historique fish (format du fichier : « - cmd: … » / « when: … », \ et retours échappés)
hist_add() {
    local c=$1 esc="${1//\\/\\\\}"; esc="${esc//$'\n'/\\n}"
    printf -- '- cmd: %s\n  when: %s\n' "$esc" "$(date +%s)" >> "${XDG_DATA_HOME:-$HOME/.local/share}/fish/fish_history"
}
# maj+entrée : dans un terminal, qui reste ouvert sur fish après la commande
on_key_1() { local c="${1#>}"; c="${c# }"; [ -n "$c" ] || return; hist_add "$c"; term -e fish -C "$c"; }

on_select() {
    local c="${1#>}"; c="${c# }"
    [ -n "$c" ] || return
    hist_add "$c"
    launch fish -c "$c"
}
