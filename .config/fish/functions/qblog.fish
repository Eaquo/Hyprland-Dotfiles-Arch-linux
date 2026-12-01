# qblog — journal de Quick-Bar filtré (erreurs et avertissements utiles) ; qblog -a = journal complet
function qblog --description "Journal de Quick-Bar (erreurs ; -a = tout)"
    set -l log (qs log -p ~/.config/quickshell/Quick-Bar/shell.qml)
    if contains -- -a $argv
        printf '%s\n' $log
    else
        printf '%s\n' $log | grep -E "ERROR|caused|WARN" | grep -vE "desktopentry|textinput|IpcHandler|qt.svg|point size"
    end
end
