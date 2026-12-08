# shellcheck shell=sh disable=SC2034
# Reads the noticeboard config file. Sourced by noticeboard.sh and
# noticeboard-sync.sh; POSIX sh, and it starts no process.
#
# The file holds `key = value` lines; a line that starts with # is a comment.
# nb_load_config sets the NB_* variables below and returns 1 for a file that
# does not turn the noticeboard on.

nb_trim() {
  nb_v=${1#"${1%%[![:space:]]*}"}
  nb_v=${nb_v%"${nb_v##*[![:space:]]}"}
}

# An address or a name: printable, no quote, no backslash, at most 128 characters.
nb_safe() {
  case $1 in
    '' | *[![:print:]]* | *'"'* | *\\*) return 1 ;;
  esac
  [ "${#1}" -le 128 ]
}

# A whole number of at most $2 digits (6 when not given).
nb_number() {
  case $1 in
    '' | *[!0-9]*) return 1 ;;
  esac
  [ "${#1}" -le "${2:-6}" ]
}

nb_load_config() {
  NB_ENABLED=false NB_PROFILE='' NB_ENV_FILE='' NB_MARFA=marfa NB_ADDRESSES=''
  NB_REPLACE=false NB_UNADDRESSED=false NB_MAX=10 NB_REFRESH=60
  NB_PROJECT='' NB_MACHINE=''
  nb_count=0
  while IFS= read -r nb_line || [ -n "$nb_line" ]; do
    # A trailing control character, such as the carriage return of a Windows file.
    nb_last=${nb_line#"${nb_line%?}"}
    case $nb_last in [[:cntrl:]]) nb_line=${nb_line%?} ;; esac
    nb_trim "$nb_line"
    nb_line=$nb_v
    case $nb_line in '' | '#'*) continue ;; esac
    case $nb_line in *=*) ;; *) continue ;; esac
    nb_trim "${nb_line%%=*}"
    nb_key=$nb_v
    nb_trim "${nb_line#*=}"
    nb_val=$nb_v
    case $nb_val in
      \"*\") nb_val=${nb_val#\"} nb_val=${nb_val%\"} ;;
      \'*\') nb_val=${nb_val#\'} nb_val=${nb_val%\'} ;;
    esac
    case $nb_key in
      enabled) NB_ENABLED=$nb_val ;;
      profile) nb_safe "$nb_val" && NB_PROFILE=$nb_val ;;
      env_file)
        # A leading ~/ is the home folder; the shell does not expand it in a file.
        # shellcheck disable=SC2088
        case $nb_val in
          '~/'*) nb_val=${HOME:-}/${nb_val#'~/'} ;;
        esac
        NB_ENV_FILE=$nb_val
        ;;
      marfa_command) nb_safe "$nb_val" && NB_MARFA=$nb_val ;;
      project) nb_safe "$nb_val" && NB_PROJECT=$nb_val ;;
      machine) nb_safe "$nb_val" && NB_MACHINE=$nb_val ;;
      address)
        if nb_safe "$nb_val" && [ "$nb_count" -lt 20 ]; then
          NB_ADDRESSES="${NB_ADDRESSES}${NB_ADDRESSES:+
}${nb_val}"
          nb_count=$((nb_count + 1))
        fi
        ;;
      replace_default_addresses) NB_REPLACE=$nb_val ;;
      include_unaddressed) NB_UNADDRESSED=$nb_val ;;
      max_notices)
        if nb_number "$nb_val" && [ "$nb_val" -ge 1 ]; then
          NB_MAX=$nb_val
          [ "$NB_MAX" -le 50 ] || NB_MAX=50
        fi
        ;;
      refresh_seconds) nb_number "$nb_val" && [ "$nb_val" -ge 10 ] && NB_REFRESH=$nb_val ;;
    esac
  done < "$1"
  [ "$NB_ENABLED" = true ]
}
