# qbr — relancer Quick-Bar (lanceur unique, détaché du terminal)
function qbr --description "Relancer Quick-Bar"
    setsid -f ~/.config/quickshell/Quick-Bar/scripts/launch.sh >/dev/null 2>&1
    echo "Quick-Bar relancée"
end
