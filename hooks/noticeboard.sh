#!/bin/sh
# The Marfa noticeboard hook, for SessionStart ("session") and
# UserPromptSubmit ("prompt").
#
# Off unless the config file exists and says `enabled = true`. It then prints
# the open notices addressed to this project or machine from a local copy and
# never waits on Marfa: a copy older than refresh_seconds starts one detached
# background sync (noticeboard-sync.sh) and the hook returns at once. It always
# exits 0, so it can never block or delay a prompt.

config=${MARFA_NOTICEBOARD_CONFIG:-${XDG_CONFIG_HOME:-${HOME:-}/.config}/marfa/noticeboard.conf}
[ -f "$config" ] || exit 0

here=${0%/*}
# shellcheck source=noticeboard-config.sh
. "$here/noticeboard-config.sh" 2> /dev/null || exit 0
nb_load_config "$config" 2> /dev/null || exit 0

# nb_resolve <folder> <relative path>: sets nb_out to the path, with . and ..
# worked out, using only the shell. Returns 1 when the path leaves the root.
nb_resolve() {
  nb_out=$1
  nb_rest=$2
  while [ -n "$nb_rest" ]; do
    nb_part=${nb_rest%%/*}
    case $nb_rest in
      */*) nb_rest=${nb_rest#*/} ;;
      *) nb_rest='' ;;
    esac
    case $nb_part in
      '' | .) ;;
      ..)
        [ -n "$nb_out" ] && [ "$nb_out" != / ] || return 1
        nb_out=${nb_out%/*}
        ;;
      *) nb_out=${nb_out%/}/$nb_part ;;
    esac
  done
  [ -n "$nb_out" ] && [ "$nb_out" != / ]
}

# From here the hook is on: what it writes is private to the person.
umask 077

event=${1:-prompt}

# The session id from the event, which names this session's record of what it
# has already been shown. Only a plain id is taken.
sid=''
if [ ! -t 0 ]; then
  IFS= read -r input || :
  case $input in
    *'"session_id":"'*)
      sid=${input#*'"session_id":"'}
      sid=${sid%%\"*}
      case $sid in '' | *[!A-Za-z0-9_-]*) sid='' ;; esac
      [ "${#sid}" -le 64 ] || sid=''
      ;;
  esac
fi

data=${PLUGIN_DATA:-${CLAUDE_PLUGIN_DATA:-${XDG_CACHE_HOME:-${HOME:-}/.cache}/marfa/noticeboard}}
[ -d "$data" ] || mkdir -p "$data" 2> /dev/null || exit 0

# The addresses: a notice is for this agent when one of its tags is one of these.
addresses=''
if [ "$NB_REPLACE" != true ]; then
  project=$NB_PROJECT
  if [ -z "$project" ]; then
    # The git top-level folder's name, found by walking up from the working
    # directory. A linked worktree names the repository it belongs to.
    dir=${PWD:-.}
    top=''
    while :; do
      if [ -d "$dir/.git" ]; then
        top=$dir
        break
      elif [ -f "$dir/.git" ]; then
        top=$dir
        IFS= read -r gitline < "$dir/.git" || :
        case $gitline in
          'gitdir: '*/.git/worktrees/*)
            top=${gitline#gitdir: }
            top=${top%/.git/worktrees/*}
            # A relative path is relative to the folder that holds the file.
            case $top in
              /*) ;;
              *) nb_resolve "$dir" "$top" && top=$nb_out || top=$dir ;;
            esac
            ;;
        esac
        break
      fi
      [ -n "$dir" ] && [ "$dir" != / ] || break
      dir=${dir%/*}
    done
    [ -n "$top" ] || top=${PWD:-.}
    project=${top##*/}
    [ -n "$project" ] || project=${dir##*/}
  fi
  machine=$NB_MACHINE
  if [ -z "$machine" ]; then
    machine=$(hostname 2> /dev/null || uname -n 2> /dev/null)
    machine=${machine%%.*}
  fi
  [ -z "$project" ] || ! nb_safe "$project" || addresses="project:$project"
  [ -z "$machine" ] || ! nb_safe "$machine" || addresses="${addresses}${addresses:+
}machine:$machine"
fi
[ -z "$NB_ADDRESSES" ] || addresses="${addresses}${addresses:+
}$NB_ADDRESSES"
[ -n "$addresses" ] || exit 0

# One copy per set of addresses and settings.
# The checksum's two words are the number and the length; $1 is the number.
# shellcheck disable=SC2046
set -- $(printf '%s|%s|%s|%s|%s' "$addresses" "$NB_UNADDRESSED" "$NB_MAX" "$NB_PROFILE" "$NB_ENV_FILE" | cksum)
key=$1
body="$data/$key.txt"
meta="$data/$key.meta"
now=$(date +%s)

attempt=0 failed=0 fetched=0
if [ -f "$meta" ]; then
  while IFS='=' read -r name value || [ -n "$name" ]; do
    nb_number "$value" 12 || continue
    case $name in
      attempt) attempt=$value ;;
      failed) failed=$value ;;
      fetched) fetched=$value ;;
    esac
  done < "$meta"
fi

# Start a sync, once, when the copy is older than the interval.
if [ $((now - attempt)) -ge "$NB_REFRESH" ]; then
  lock="$data/sync.lock"
  held=false
  if ! (set -C && printf '%s\n' "$now" > "$lock") 2> /dev/null; then
    # A lock a crashed sync left behind goes after two minutes.
    locked_at=0
    IFS= read -r locked_at < "$lock" 2> /dev/null || :
    if nb_number "$locked_at" 12 && [ $((now - locked_at)) -gt 120 ]; then
      rm -f "$lock"
      (set -C && printf '%s\n' "$now" > "$lock") 2> /dev/null || held=true
    else
      held=true
    fi
  fi
  if [ "$held" = false ]; then
    (
      NB_CONFIG=$config NB_DATA=$data NB_KEY=$key NB_TOKEN=$now NB_ADDRESS_LIST=$addresses \
        sh "$here/noticeboard-sync.sh" > /dev/null 2>&1 < /dev/null &
    )
  fi
fi

# What to print: the copy, and a note when its last refresh failed.
text=''
if [ -f "$body" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    text="${text}${line}
"
  done < "$body"
fi
if [ "$failed" = 1 ]; then
  if [ -n "$text" ]; then
    text="${text}Marfa could not be reached for the latest notices, so this list may be out of date.
"
  else
    text='Marfa could not be reached for notices, so none are shown.
'
  fi
fi
# A note when the copy is much older than the refresh interval.
if [ -n "$text" ] && [ "$fetched" -gt 0 ]; then
  stale_after=$((NB_REFRESH * 10))
  [ "$stale_after" -ge 3600 ] || stale_after=3600
  age=$((now - fetched))
  if [ "$age" -gt "$stale_after" ]; then
    if [ "$age" -ge 172800 ]; then
      text="${text}These notices were last fetched $((age / 86400)) days ago.
"
    else
      text="${text}These notices were last fetched $((age / 3600)) hours ago.
"
    fi
  fi
fi
[ -n "$text" ] || exit 0

# A prompt repeats nothing this session has already been shown.
if [ "$event" = prompt ] && [ -n "$sid" ]; then
  previous=''
  if [ -f "$data/shown-$sid" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      previous="${previous}${line}
"
    done < "$data/shown-$sid"
  fi
  [ "$previous" != "$text" ] || exit 0
fi
[ -z "$sid" ] || printf '%s' "$text" > "$data/shown-$sid" 2> /dev/null
printf '%s' "$text"
exit 0
