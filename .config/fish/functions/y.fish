# y — yazi ; en sortant, le terminal reste dans le dossier où on était allé (wrapper officiel de yazi)
function y --description "yazi, puis cd dans le dernier dossier"
    set -l tmp (mktemp -t "yazi-cwd.XXXXXX")
    yazi $argv --cwd-file="$tmp"
    if read -z cwd <"$tmp"; and test -n "$cwd"; and test "$cwd" != "$PWD"
        builtin cd -- "$cwd"
    end
    command rm -f -- "$tmp"
end
