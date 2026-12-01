# qbipc <cible> <fonction> [arg] — appeler Quick-Bar par IPC (complétion : completions/qbipc.fish)
function qbipc --description "Appeler une cible IPC de Quick-Bar"
    qs ipc -p ~/.config/quickshell/Quick-Bar/shell.qml call $argv
end
