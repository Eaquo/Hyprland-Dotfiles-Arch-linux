#!/usr/bin/env bash
# ╔══════════════════════════════════════════════════════════════╗
# ║   Réinstallation automatique de la config Hyprland (Arch)     ║
# ║   Usage :  git clone <repo> && cd <repo> && ./install.sh      ║
# ╚══════════════════════════════════════════════════════════════╝
#  Étapes : 1.Vérifs  2.yay  3.Paquets officiels  4.Paquets AUR  5.Dotfiles
#           6.Shell  7.Plugin hy3  8.Thème SDDM  9.Plymouth  10.Services

set -uo pipefail

# --- Emplacement du dépôt cloné (peu importe d'où on lance) ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR" || { echo "Impossible d'accéder à $SCRIPT_DIR"; exit 1; }

SDDM_THEME_DIR="simple-sddm-2"          # dossier du thème dans le dépôt
SDDM_THEME_NAME="simple-sddm-2"         # nom installé dans /usr/share/sddm/themes
FAILED_PKGS=()
STEP=0; STEPS_TOTAL=10
LOG="$HOME/hypr-install.log"
DEPLOY_MODE=overwrite   # overwrite | skip | ask  (défini à l'étape dotfiles)

# ─────────────────────────────  UI  ──────────────────────────────
if [[ -t 1 ]]; then
  B='\033[1m'; D='\033[2m'; R='\033[0m'
  RED='\033[1;31m'; GRN='\033[1;32m'; YEL='\033[1;33m'
  BLU='\033[1;34m'; MAG='\033[1;35m'; CYN='\033[1;36m'
else
  B=''; D=''; R=''; RED=''; GRN=''; YEL=''; BLU=''; MAG=''; CYN=''
fi

line(){ printf "${D}────────────────────────────────────────────────────────────${R}\n"; }

banner(){
  printf "${MAG}"
  cat <<'EOF'
   ╦ ╦╦ ╦╔═╗╦═╗╦  ╔═╗╔╗╔╔╦╗   ┬─┐┌─┐┌─┐┌┬┐┌─┐┬─┐┌─┐
   ╠═╣╚╦╝╠═╝╠╦╝║  ╠═╣║║║ ║║   ├┬┘├┤ └─┐ │ │ │├┬┘├┤
   ╩ ╩ ╩ ╩  ╩╚═╩═╝╩ ╩╝╚╝═╩╝   ┴└─└─┘└─┘ ┴ └─┘┴└─└─┘
EOF
  printf "${R}${D}        réinstallation automatique • Arch Linux${R}\n\n"
}

section(){                       # $1 = titre
  STEP=$((STEP+1))
  printf "\n${BLU}╭─[ ${B}%d/%d${R}${BLU} ]─ ${B}%s${R}\n" "$STEP" "$STEPS_TOTAL" "$1"
  printf "${BLU}╰────────────────────────────────────────────────────────${R}\n"
}

ok(){   printf "  ${GRN}✔${R} %s\n" "$*"; }
warn(){ printf "  ${YEL}⚠${R} %s\n" "$*"; }
err(){  printf "  ${RED}✘${R} %s\n" "$*"; }
note(){ printf "  ${D}%s${R}\n" "$*"; }
ask(){  # $1 = question  ->  retourne 0 si oui (défaut Non)
  local r; printf "${YEL}❯${R} %s ${D}[o/N]${R} " "$1"
  read -r r; [[ "$r" =~ ^[oOyY]$ ]]
}

# ───────────────────────  1. Vérifications  ──────────────────────
step_checks(){
  section "Vérifications préalables"
  if ! command -v pacman >/dev/null; then
    err "pacman introuvable — script prévu pour Arch Linux. Abandon."; exit 1
  fi
  ok "Arch Linux détecté"
  if [[ $EUID -eq 0 ]]; then
    err "Ne lance PAS ce script en root (sudo sera demandé au besoin)."; exit 1
  fi
  ok "Utilisateur non-root"
  printf "  ${D}Authentification sudo…${R}\n"
  if ! sudo -v; then err "sudo requis."; exit 1; fi
  ok "sudo OK"
  ( while true; do sudo -n true; sleep 50; done ) 2>/dev/null & SUDO_KEEPALIVE=$!
  trap 'kill "$SUDO_KEEPALIVE" 2>/dev/null' EXIT
  if ping -c1 -W2 archlinux.org >/dev/null 2>&1; then
    ok "Connexion réseau OK"
  else
    warn "Pas de réponse réseau — l'installation des paquets risque d'échouer."
    ask "Continuer quand même ?" || exit 1
  fi
}

# ──────────────────────────  2. yay  ─────────────────────────────
step_yay(){
  section "AUR helper (yay)"
  if command -v yay >/dev/null; then ok "yay déjà présent"; return; fi
  warn "yay absent → compilation"
  sudo pacman -S --needed --noconfirm git base-devel || { err "base-devel/git échec"; exit 1; }
  local tmp; tmp="$(mktemp -d)"
  git clone https://aur.archlinux.org/yay.git "$tmp/yay" || { err "clone yay échec"; exit 1; }
  ( cd "$tmp/yay" && makepkg -si --noconfirm ) || { err "build yay échec"; exit 1; }
  rm -rf "$tmp"
  command -v yay >/dev/null && ok "yay installé" || { err "yay introuvable après build"; exit 1; }
}

# multilib (paquets 32 bits des jeux : lib32-gamemode, lib32-mangohud…) : désactivé sur un Arch neuf
enable_multilib(){
  if grep -q '^\[multilib\]' /etc/pacman.conf; then ok "Dépôt multilib déjà actif"; return; fi
  if sudo sed -i '/^#\[multilib\]/,/^#Include/ s/^#//' /etc/pacman.conf \
     && grep -q '^\[multilib\]' /etc/pacman.conf && sudo pacman -Sy >>"$LOG" 2>&1; then
    ok "Dépôt multilib activé"
  else
    warn "multilib non activé : décommente [multilib] dans /etc/pacman.conf (paquets lib32 en échec sinon)"
  fi
}

# lit une liste (ignore # et lignes vides) -> stdout
read_list(){ grep -vE '^\s*#|^\s*$' "$1" 2>/dev/null | sed 's/#.*//' | awk '{$1=$1};1'; }

# installe paquet par paquet (tolérant aux échecs) via yay, avec compteur
install_pkgs(){
  local file="$1" label="$2"
  [[ -f "$file" ]] || { warn "$file absent, étape ignorée"; return; }
  local pkgs; mapfile -t pkgs < <(read_list "$file")
  local total=${#pkgs[@]}
  ((total==0)) && { warn "aucun paquet listé dans $file"; return; }
  note "$label — $total paquets ($file)"
  local i=0
  for p in "${pkgs[@]}"; do
    [[ -z "$p" ]] && continue
    i=$((i+1))
    printf "  ${CYN}[%2d/%2d]${R} %-28s" "$i" "$total" "$p"
    printf '\n========== %s ==========\n' "$p" >>"$LOG"
    if yay -S --needed --noconfirm "$p" >>"$LOG" 2>&1; then
      printf "${GRN}✔${R}\n"
    else
      printf "${RED}✘${R}\n"
      FAILED_PKGS+=("$p")
    fi
  done
}

# wallust 4 : la config de ces dotfiles est au format v4, que la v3 des dépôts refuse
install_wallust4(){
  if wallust --version 2>/dev/null | grep -q '^wallust 4'; then ok "wallust 4 déjà présent"; return; fi
  note "Compilation de wallust 4.1.0-alpha (quelques minutes)…"
  if cargo install --git https://codeberg.org/explosion-mental/wallust --tag 4.1.0-alpha \
       --root "$HOME/.local/opt/wallust4" >>"$LOG" 2>&1 \
     && sudo ln -sf "$HOME/.local/opt/wallust4/bin/wallust" /usr/local/bin/wallust; then
    ok "wallust 4 → /usr/local/bin/wallust"
  else
    err "wallust 4 : échec (voir $LOG)"; FAILED_PKGS+=("wallust 4 (cargo)")
  fi
}

# ───────────────────────  5. Dotfiles  ───────────────────────────
deploy_one(){   # $1 = source (dans dépôt)   $2 = destination
  local src="$1" dst="$2" short
  [[ -e "$src" ]] || return
  short="${dst/#$HOME/\~}"
  if [[ -e "$dst" || -L "$dst" ]]; then
    case "$DEPLOY_MODE" in
      skip) note "gardé (existe déjà) : $short"; return ;;
      ask)
        printf "  ${YEL}?${R} %s existe déjà — écraser ? ${D}(l'ancien → ${short##*/}_backup)${R} ${D}[o/N]${R} " "$short"
        local r; read -r r
        [[ "$r" =~ ^[oOyY]$ ]] || { note "gardé : $short"; return; }
        ;;
    esac
    # l'ancien est conservé à côté, renommé <nom>_backup
    rm -rf "${dst}_backup"
    mv "$dst" "${dst}_backup"
    note "ancien conservé → ${short}_backup"
  fi
  mkdir -p "$(dirname "$dst")"
  cp -aT "$src" "$dst"     # -T : dst EST la cible, jamais "copier dedans"
  ok "$short"
}

step_dotfiles(){
  section "Déploiement des dotfiles"
  printf "${YEL}❯${R} Si un fichier existe déjà : ${D}[o]=tout écraser / [g]=garder l'existant / [d]=demander à chaque${R} "
  local m; read -r m
  case "$m" in
    g|G) DEPLOY_MODE=skip ;     note "Mode : garder l'existant (ne déploie que ce qui manque)" ;;
    d|D) DEPLOY_MODE=ask  ;     note "Mode : demander pour chaque fichier" ;;
    *)   DEPLOY_MODE=overwrite ; note "Mode : tout écraser (l'ancien renommé <nom>_backup)" ;;
  esac
  if [[ -d .config ]]; then
    for item in .config/*; do
      deploy_one "$item" "$HOME/.config/$(basename "$item")"
    done
  fi
  if [[ -d home_dotfiles ]]; then
    shopt -s dotglob
    for f in home_dotfiles/*; do
      [[ -e "$f" ]] && deploy_one "$f" "$HOME/$(basename "$f")"
    done
    shopt -u dotglob
  fi
  [[ -d .themes ]]  && deploy_one ".themes"  "$HOME/.themes"
  [[ -d .zen ]]     && deploy_one ".zen"     "$HOME/.zen"
  # Windsurf : seulement les réglages (jamais extensions/, conservées sur la machine)
  if [[ -d .windsurf ]]; then
    mkdir -p "$HOME/.windsurf"
    for f in .windsurf/settings.json .windsurf/argv.json; do
      [[ -f "$f" ]] && deploy_one "$f" "$HOME/.windsurf/$(basename "$f")"
    done
  fi
  # scripts maison (thunar-zip, fusion360, avalon-wallust…)
  if [[ -d .local/bin ]]; then
    mkdir -p "$HOME/.local/bin"
    for f in .local/bin/*; do deploy_one "$f" "$HOME/.local/bin/$(basename "$f")"; done
  fi
  if [[ -d Pictures ]]; then
    if ask "Déployer les wallpapers (dossier Pictures) ?"; then
      mkdir -p "$HOME/Pictures"
      for it in Pictures/*; do deploy_one "$it" "$HOME/Pictures/$(basename "$it")"; done
    else
      note "Wallpapers ignorés"
    fi
  fi
  chmod +x "$HOME"/.config/hypr/scripts/*.sh     2>/dev/null
  chmod +x "$HOME"/.config/hypr/UserScripts/*.sh 2>/dev/null
  chmod +x "$HOME"/.config/hypr/*.sh             2>/dev/null
  ok "Scripts hypr rendus exécutables"
  # les configs citent parfois /home/florian en dur → ton propre dossier
  if [[ "$HOME" != /home/florian ]]; then
    grep -rIl --exclude-dir=.git /home/florian "$HOME/.config" "$HOME/.local/bin" "$HOME/.zshrc" "$HOME/.bashrc" 2>/dev/null \
      | xargs -r -d '\n' sed -i "s|/home/florian|$HOME|g"
    ok "Chemins /home/florian remplacés par $HOME"
  fi
  # scripts de jeux (GameScripts) appelables depuis Steam : liens dans /usr/local/bin
  local gs="$HOME/.config/hypr/scripts/GameScripts/add-script.sh"
  if [[ -f "$gs" ]] && bash "$gs" >>"$LOG" 2>&1; then ok "Scripts de jeux liés dans /usr/local/bin"; fi
}

# ───────────────────  6. Shell par défaut  ──────────────────────
step_shell(){
  section "Shell par défaut"
  local current target choice
  current="$(getent passwd "$USER" | cut -d: -f7)"
  note "Shell actuel : $current"
  printf "${YEL}❯${R} Quel shell par défaut ?  ${D}[f]ish / [z]sh / [Entrée]=garder${R} "
  read -r choice
  case "$choice" in
    f|F) target=/usr/bin/fish ;;
    z|Z) target=/usr/bin/zsh ;;
    *)   warn "Shell inchangé"; return ;;
  esac
  if [[ ! -x "$target" ]]; then
    err "$target introuvable — le paquet est-il bien installé ?"; return
  fi
  # ajoute le shell à /etc/shells si absent (requis par chsh)
  grep -qx "$target" /etc/shells 2>/dev/null || echo "$target" | sudo tee -a /etc/shells >/dev/null
  if sudo chsh -s "$target" "$USER"; then
    ok "Shell par défaut → $target ${D}(effectif à la prochaine connexion)${R}"
  else
    err "chsh a échoué"
  fi
}

# ─────────────────────  7. Plugin hy3  ───────────────────────────
# hy3 est compilé à la main pour la version de Hyprland installée (hyprpm prend parfois une version
# incompatible) ; Startup_Apps.lua le charge au login. Jamais « sudo hyprpm ».
step_hyprpm(){
  section "Plugin Hyprland hy3"
  local s="$HOME/.config/hypr/scripts/rebuild-hy3.sh"
  [[ -x "$s" ]] || { warn "rebuild-hy3.sh absent (dotfiles déployés ?) — étape ignorée"; return; }
  note "Compilation de hy3 pour ta version de Hyprland (quelques minutes)…"
  if "$s" >>"$LOG" 2>&1; then
    ok "hy3 compilé → ~/.config/hypr/plugins/libhy3.so  ${D}(chargé au login)${R}"
  else
    warn "hy3 : échec (voir $LOG) — relance ~/.config/hypr/scripts/rebuild-hy3.sh après le 1er login"
  fi
}

# ──────────────────────  8. Thème SDDM  ──────────────────────────
step_sddm(){
  section "Thème SDDM"
  if [[ ! -d "$SDDM_THEME_DIR" ]]; then warn "$SDDM_THEME_DIR absent, étape ignorée"; return; fi
  sudo mkdir -p /usr/share/sddm/themes
  if [[ -d "/usr/share/sddm/themes/$SDDM_THEME_NAME" ]]; then
    sudo rm -rf "/usr/share/sddm/themes/$SDDM_THEME_NAME.bak"
    sudo mv "/usr/share/sddm/themes/$SDDM_THEME_NAME" "/usr/share/sddm/themes/$SDDM_THEME_NAME.bak"
    warn "Ancien thème sauvegardé en $SDDM_THEME_NAME.bak"
  fi
  sudo cp -a "$SDDM_THEME_DIR" "/usr/share/sddm/themes/$SDDM_THEME_NAME"
  ok "Thème copié → /usr/share/sddm/themes/$SDDM_THEME_NAME"
  sudo mkdir -p /etc/sddm.conf.d
  printf "[Theme]\nCurrent=%s\n" "$SDDM_THEME_NAME" | sudo tee /etc/sddm.conf.d/theme.conf.user >/dev/null
  ok "/etc/sddm.conf.d/theme.conf.user écrit (Current=$SDDM_THEME_NAME)"

  # Session Hyprland : le paquet n'installe pas toujours de .desktop (ou il est vide)
  local sess=/usr/share/wayland-sessions/hyprland.desktop
  if [[ ! -s "$sess" ]] && command -v Hyprland >/dev/null; then
    sudo mkdir -p /usr/share/wayland-sessions
    printf '[Desktop Entry]\nName=Hyprland\nComment=An intelligent dynamic tiling Wayland compositor\nExec=Hyprland\nType=Application\n' \
      | sudo tee "$sess" >/dev/null
    ok "Session Hyprland créée → $sess"
    # supprime la coquille uwsm vide si présente
    [[ -e /usr/share/wayland-sessions/hyprland-uwsm.desktop && ! -s /usr/share/wayland-sessions/hyprland-uwsm.desktop ]] \
      && sudo rm -f /usr/share/wayland-sessions/hyprland-uwsm.desktop
  else
    ok "Session Hyprland déjà présente"
  fi
}

# ─────────────────  9. Écran de démarrage (Plymouth)  ────────────
# Thème hypr-cachy-chase : goutte Hyprland + lumière qui tourne, « ❯ cachyos » puis « CachyOS ».
# Les sources vont dans ~/.local/share (réglages en tête de build.sh, relancer build.sh --install après).
step_plymouth(){
  section "Écran de démarrage (Plymouth)"
  local src="plymouth/hypr-cachy-chase" dst="$HOME/.local/share/plymouth-hypr-cachy-chase"
  [[ -f "$src/build.sh" ]] || { warn "$src absent, étape ignorée"; return; }
  if sudo pacman -S --needed --noconfirm plymouth python-pillow librsvg curl ttf-fira-sans ttf-jetbrains-mono >>"$LOG" 2>&1; then
    ok "Dépendances présentes"
  else
    warn "Dépendances : échec (voir $LOG)"
  fi
  mkdir -p "$(dirname "$dst")"
  cp -aT "$src" "$dst" && chmod +x "$dst/build.sh"
  ok "Sources → ${dst/#$HOME/\~}"
  # Plymouth n'apparaît que si l'initramfs le charge et que le noyau démarre en « splash » (déjà le cas sur CachyOS)
  grep -qE '^HOOKS=.*\bplymouth\b' /etc/mkinitcpio.conf \
    || warn "Hook « plymouth » absent de /etc/mkinitcpio.conf : ajoute-le après « kms » dans HOOKS=(…)"
  grep -qw splash /proc/cmdline \
    || warn "« splash » absent de la ligne de démarrage du noyau : ajoute « quiet splash » dans ton chargeur (limine / grub)"
  note "Construction du thème et reconstruction de l'initramfs (une minute environ)…"
  if "$dst/build.sh" --install >>"$LOG" 2>&1; then
    ok "Thème hypr-cachy-chase installé  ${D}(retour : sudo plymouth-set-default-theme -R cachyos)${R}"
  else
    err "Installation du thème : échec (voir $LOG)"
  fi
}

# ────────────────────────  10. Services  ─────────────────────────
step_services(){
  section "Services système"
  for svc in NetworkManager bluetooth; do
    if sudo systemctl enable "$svc" >/dev/null 2>&1; then ok "$svc activé"; else warn "$svc non activé"; fi
  done
  if ask "Activer SDDM comme gestionnaire de connexion ?"; then
    if sudo systemctl enable sddm >/dev/null 2>&1; then ok "sddm activé"; else warn "sddm non activé"; fi
  fi
  # serveur OpenRGB unique (LED pilotées par Quick-Bar), service utilisateur
  if [[ -f systemd-user/openrgb.service ]] && command -v openrgb >/dev/null; then
    mkdir -p "$HOME/.config/systemd/user"
    cp systemd-user/openrgb.service "$HOME/.config/systemd/user/"
    systemctl --user daemon-reload 2>/dev/null
    if systemctl --user enable openrgb.service >/dev/null 2>&1; then ok "openrgb (service utilisateur) activé"
    else warn "openrgb : à activer après le login avec  systemctl --user enable --now openrgb"; fi
  fi
}

# ────────────────────────────  Récap  ────────────────────────────
summary(){
  printf "\n${GRN}╔══════════════════════════════════════════════════════════╗${R}\n"
  printf "${GRN}║${R}  ${B}Installation terminée${R}                                   ${GRN}║${R}\n"
  printf "${GRN}╚══════════════════════════════════════════════════════════╝${R}\n"
  ok "Dotfiles déployés  ${D}(anciens conservés en <nom>_backup)${R}"
  ok "Thème SDDM : $SDDM_THEME_NAME"
  if ((${#FAILED_PKGS[@]})); then
    printf "\n"; warn "Paquets NON installés (${#FAILED_PKGS[@]}) — à vérifier manuellement :"
    printf "     ${RED}•${R} %s\n" "${FAILED_PKGS[@]}"
    note "Détail des erreurs : ${LOG/#$HOME/\~}"
    note "Cherches-y le nom du paquet pour voir la cause exacte."
  fi
  printf "\n"
  if ask "Redémarrer maintenant ?"; then
    note "Redémarrage…"; sudo reboot
  else
    printf "${CYN}❯${R} Plus tard : ${B}reboot${R}  (ou ${B}sudo systemctl start sddm${R})\n\n"
  fi
}

# ─────────────────────────────  main  ────────────────────────────
main(){
  clear 2>/dev/null
  banner
  : > "$LOG"   # réinitialise le log d'installation
  step_checks

  if ask "Installer les paquets (officiels + AUR) ?"; then
    step_yay
    section "Paquets — dépôts officiels"
    enable_multilib
    install_pkgs pkglist-pacman.txt "Dépôts officiels"
    section "Paquets — AUR"
    install_pkgs pkglist-aur.txt "AUR"
    install_wallust4
  else
    warn "Installation des paquets ignorée"
  fi

  if ask "Déployer les dotfiles dans ton HOME ?"; then step_dotfiles; else
    STEP=$((STEP+1)); warn "Déploiement des dotfiles ignoré"; fi

  if ask "Définir le shell par défaut (fish / zsh) ?"; then step_shell; else
    STEP=$((STEP+1)); warn "Shell par défaut inchangé"; fi

  if ask "Compiler le plugin Hyprland hy3 ?"; then step_hyprpm; else
    STEP=$((STEP+1)); warn "Plugin hy3 ignoré"; fi

  if ask "Installer le thème SDDM ?"; then step_sddm; else
    STEP=$((STEP+1)); warn "Thème SDDM ignoré"; fi

  if ask "Installer l'écran de démarrage Plymouth (goutte Hyprland + CachyOS) ?"; then step_plymouth; else
    STEP=$((STEP+1)); warn "Écran de démarrage ignoré"; fi

  if ask "Activer les services (NetworkManager, bluetooth, sddm, openrgb) ?"; then step_services; else
    STEP=$((STEP+1)); warn "Services ignorés"; fi

  summary
}

main "$@"
