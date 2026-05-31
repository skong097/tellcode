# Bash tab-completion for tellcode. Source from ~/.bashrc.
_tellcode() {
  local cur prev
  cur="${COMP_WORDS[COMP_CWORD]}"
  prev="${COMP_WORDS[COMP_CWORD-1]}"
  if [ "$COMP_CWORD" -eq 1 ]; then
    COMPREPLY=( $(compgen -W "on off status say test listen --help" -- "$cur") )
    return
  fi
  case "$prev" in
    status) COMPREPLY=( $(compgen -W "--quiet" -- "$cur") );;
    listen) COMPREPLY=( $(compgen -W "--file" -- "$cur") );;
    --file) COMPREPLY=( $(compgen -f -- "$cur") );;
    *) COMPREPLY=();;
  esac
}
complete -F _tellcode tellcode "$HOME/tellcode/bin/tellcode" ./bin/tellcode
