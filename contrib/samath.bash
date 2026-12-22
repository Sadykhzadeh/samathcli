# Bash completion for samath. Source it, or copy it to
# ~/.local/share/bash-completion/completions/samath.

_samath() {
  local cur=${COMP_WORDS[COMP_CWORD]} prev=${COMP_WORDS[COMP_CWORD-1]}
  local options='-t -T -s -p -l -b -B -m -o -r -n -N -f -w -P -h --time --total --seed
    --practice --length --brackets --no-brackets --max --operators --range
    --no-negatives --negatives --feedback --working --print --help --version'
  local lead=
  COMPREPLY=()
  # Bash splits --operators=add at the equals sign, so the option is two words back.
  # With nothing after the sign yet, the sign is the word being completed.
  if [ "$prev" = = ]; then prev=${COMP_WORDS[COMP_CWORD-2]}; fi
  if [ "$cur" = = ]; then cur=; fi
  # Options that take no value can come before one that does: -po is -p -o.
  if [[ $prev =~ ^-[pbBnNfPw]+([tTslmor])$ ]]; then prev=-${BASH_REMATCH[1]}; fi
  # -oadd,su is the same as -o add,su, with the offer keeping the -o.
  if [[ $cur =~ ^(-[pbBnNfPw]*o)(.+)$ ]]; then
    prev=-o; lead=${BASH_REMATCH[1]}; cur=${BASH_REMATCH[2]}
  fi
  case $prev in
    -o|--operators)
      # One name at a time; after a comma, the next one not named yet.
      local head= tail=$cur named= name words=
      case $cur in *,*) head=${cur%,*},; tail=${cur##*,}; named=${cur%,*} ;; esac
      for name in add subtract multiply divide; do
        case ",$named," in *",$name,"*) ;; *) words="$words $name" ;; esac
      done
      COMPREPLY=($(compgen -P "$lead$head" -W "$words" -- "$tail"))
      return ;;
    -t|--time|-T|--total|-s|--seed|-l|--length|-m|--max|-r|--range)
      return ;;
  esac
  case $cur in
    -*) COMPREPLY=($(compgen -W "$options" -- "$cur")) ;;
  esac
}

complete -F _samath samath ./samath
