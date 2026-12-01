# config.fish — nettoyé le 2026-11-10 (ancienne version : ~/Sdd_Windsurf/Sauvegarde/backups/fish-2026-11-10/)
# Fonctions dans functions/ : par, conf-edit, cd_fuzzy_suggest, fzf-comp, animserv (chargées à la demande) ;
# func-multiple.fish (kp, logs, gcb, rg-fzf, wall, mark(s), pclean, hist, backup, copy, cleanup) et historic.fish
# (fh, !! / !$) regroupent plusieurs fonctions → sourcés plus bas pour les sessions interactives.

# ── Environnement (toutes sessions, y compris SDDM et scripts) ───────────────
set -g fish_greeting
set -gx VIRTUAL_ENV_DISABLE_PROMPT 1
set -gx EDITOR nvim
set -gx VISUAL nvim
set -gx MANPAGER "sh -c 'col -bx | bat -l man -p'"
fish_add_path -g ~/.local/bin ~/.millennium/ext/bin ~/.lmstudio/bin ~/Applications/depot_tools
test -f ~/.fish_profile; and source ~/.fish_profile

# Tout le reste ne sert qu'à un terminal : un `fish -c …` (scripts, SDDM) s'arrête ici
status is-interactive; or return

# ── Couleurs wallust, prompt, saut de dossiers ───────────────────────────────
test -f ~/.cache/wallust/sequences; and cat ~/.cache/wallust/sequences
starship init fish | source
zoxide init fish | source
# apparence de `zi` (sélecteur zoxide)
set -gx _ZO_FZF_OPTS '--style full --height 30% --reverse --border=rounded --delimiter \t --with-nth 2..
  --preview "test -d {2..} && eza --icons --color=always --group-directories-first {2..} 2>/dev/null"
  --preview-window=right:55%:wrap --prompt " Jump : " --pointer " "
  --header "zoxide jump | Entrée = aller"'

# ── Fonctions regroupées ─────────────────────────────────────────────────────
source ~/.config/fish/functions/func-multiple.fish
source ~/.config/fish/functions/historic.fish

# !! et !$ (bang-bang)
if test "$fish_key_bindings" = fish_vi_key_bindings
    bind -Minsert ! __history_previous_command
    bind -Minsert '$' __history_previous_command_arguments
else
    bind ! __history_previous_command
    bind '$' __history_previous_command_arguments
end

# ── Paquets ──────────────────────────────────────────────────────────────────
# Supprimer des paquets avec fzf
function prm
    pacman -Qq | fzf --multi --preview "pacman -Qi {}" --preview-window=right:60% \
        --header="TAB: sélection | ENTER: désinstaller" | xargs -ro sudo pacman -Rns
end

# Mise à jour faite depuis moins de 40 min (et pas annulée) ?
function updated
    test 2400 -ge (path mtime --relative /var/log/pacman.log)
    and string match -rq "System is updated" (tail -2 /var/log/pacman.log)
end

function log_update
    echo [(date +"%Y-%m-%dT%T%z")] [FISH] System is updated | sudo tee -a /var/log/pacman.log >/dev/null
end

# add <paquet> : met le système à jour si besoin (pas de mise à jour partielle sur Arch), puis installe
# depuis les dépôts, sinon depuis l'AUR, sinon cherche
function add --wraps "paru -S"
    if not updated
        paru -Syu --noconfirm; and sudo pkgfile --update; and log_update
        or return 1
    end
    set -q argv[1]; or return 0
    sudo pacman -S --noconfirm $argv 2>/dev/null
    or paru -S --aur --skipreview --noconfirm $argv 2>/dev/null
    or search $argv
end

function search --wraps "paru -Ss"
    set -l found no
    paru -Ss --aur $argv; and set found yes; and echo
    pacman -Ss $argv; and set found yes; and echo
    pacman -Qi $argv 2>/dev/null; and set found yes
    if test $found = no
        read -l -P (set_color green)"Aucun résultat. Chercher dans les fichiers des paquets ? [O/n] "(set_color normal) confirm
        contains -- $confirm O o Y y ''; and pkgfile -vri $argv
    end
end

function remove --wraps "pacman -Rns"
    sudo pacman -Runs --noconfirm $argv
    or sudo pacman -Rcns $argv
end

# Services systemd avec fzf
function sctl
    set -l service (systemctl list-units --all --type=service --no-pager --plain --no-legend | fzf --header="Choisir un service" | awk '{print $1}')
    test -n "$service"; or return
    set -l action (printf "start\nstop\nrestart\nenable\ndisable\nstatus" | fzf --header="Action pour $service")
    test -n "$action"; and sudo systemctl $action $service
end

# Saut parmi les dossiers récents (zoxide + fzf)
function j
    set -l result (zoxide query -l | fzf --height=40% --reverse)
    and cd $result
end

# git add . + commit + push en une fois
function commit
    if not set -q argv[1]
        echo 'Message manquant : commit "mon message"'
        return 1
    end
    git add .; and git commit -am "$argv"; and git push
end

# ── ls / cat plus lisibles ───────────────────────────────────────────────────
# (seulement dans le terminal : les scripts et `fish -c` gardent les vrais ls et cat)
alias ls 'eza --icons --group-directories-first'
alias ll 'eza -l --icons --git --group-directories-first --time-style=relative'
alias la 'eza -la --icons --git --group-directories-first --time-style=relative'
alias lt 'eza --tree --level=2 --icons --group-directories-first'
alias cat 'bat -pp'   # couleurs, sans cadre ni pager ; dans un tube, bat se comporte comme cat

# ── Abréviations : se déploient à l'espace → l'historique garde la vraie commande ──
abbr pi 'paru -S'
abbr pu 'paru -Syu'
abbr pss 'paru -Ss'
abbr gs 'git status'
abbr ga 'git add'
abbr gc 'git commit -m'
abbr gd 'git diff'
abbr gl 'git log --oneline --graph -20'
abbr gp 'git push'
abbr py python3
abbr hc hyprctl
abbr hcl 'hyprctl clients -j | jq'
abbr sc 'sudo systemctl'
abbr us 'systemctl --user'
abbr --position anywhere -- ... '../..'
abbr --position anywhere -- .... '../../..'

# ── Alias ────────────────────────────────────────────────────────────────────
alias fgrep 'ugrep -F --color=auto'
alias ip 'ip -color'
alias vdir 'vdir --color=auto'
alias wget 'wget -c'
alias hw 'hwinfo --short'
alias psmem 'ps auxf | sort -nr -k 4'
alias psmem10 'ps auxf | sort -nr -k 4 | head -10'
alias tarnow 'tar -acf'
alias untar 'tar -zxvf'
alias check ncdu
alias conf 'cd ~/.config'
alias home 'cd ~'
alias homelab 'ssh root@192.168.1.175 -p 10'
alias up 'sudo pacman -Syu'
alias upd 'paru -Syu'
alias rmpkg 'sudo pacman -Rdd'
alias grubup 'sudo grub-mkconfig -o /boot/grub/grub.cfg'
alias pacdiff 'sudo -H DIFFPROG=meld pacdiff'
alias jctl 'journalctl -p 3 -xb'
alias tb 'nc termbin.com 9999'
alias please sudo
alias nv 'MANGOHUD=0 nvim'
alias hypr 'hyprctl reload'
alias clock 'tty-clock -c -s -b -f "%H:%M:%S" -C 3 -B'
alias discord 'flatpak run com.discordapp.Discord'
# 200 derniers paquets installés (journal pacman ; expac n'est pas installé)
alias rip "awk '/\\[ALPM\\] installed/ {print \$1, \$4, \$5}' /var/log/pacman.log | tail -200 | nl"
# miroirs les plus rapides
alias mirror 'sudo reflector -f 30 -l 30 --number 10 --verbose --save /etc/pacman.d/mirrorlist'
alias mirrora 'sudo reflector --latest 50 --number 20 --sort age --save /etc/pacman.d/mirrorlist'
alias mirrord 'sudo reflector --latest 50 --number 20 --sort delay --save /etc/pacman.d/mirrorlist'
alias mirrors 'sudo reflector --latest 50 --number 20 --sort score --save /etc/pacman.d/mirrorlist'
abbr media-org 'cd ~/recovery-analysis; and source venv/bin/activate.fish'

# ── Accueil (pas dans les terminaux de nvim — $NVIM — ni ceux de Quick-Bar — $QB_CLEAN) ──
if not set -q NVIM; and not set -q QB_CLEAN
    # grande fenêtre : version complète (image + cadres, ~100 colonnes) ; petite : ~/.config/fastfetch/compact.jsonc
    clear
    if test $COLUMNS -ge 110
        fastfetch
    else
        fastfetch -c ~/.config/fastfetch/compact.jsonc
    end
end
