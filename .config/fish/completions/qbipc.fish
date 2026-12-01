# cibles puis fonctions lues dans Quick-Bar en direct (qs ipc show)
function __qbipc_show
    qs ipc -p ~/.config/quickshell/Quick-Bar/shell.qml show 2>/dev/null
end
function __qbipc_functions
    set -l target (commandline -opc)[2]
    set -l in 0
    for line in (__qbipc_show)
        if string match -q "target *" -- $line
            test "$line" = "target $target"; and set in 1; or set in 0
        else if test $in = 1
            string replace -rf '^\s*function (\w+)\((.*)\).*' '$1\t$2' -- $line
        end
    end
end
complete -c qbipc -f
complete -c qbipc -n "__fish_is_first_arg" -a "(__qbipc_show | string replace -rf '^target (\S+)' '\$1')"
complete -c qbipc -n "test (count (commandline -opc)) -eq 2" -a "(__qbipc_functions)"
