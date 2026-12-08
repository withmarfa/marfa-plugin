#!/bin/sh
# Refreshes the noticeboard's local copy from Marfa. noticeboard.sh starts it
# in the background; nothing waits on it. It reads its settings from the
# environment noticeboard.sh gives it (NB_CONFIG, NB_DATA, NB_KEY, NB_TOKEN and
# NB_ADDRESS_LIST) and the config file.
#
# It asks Marfa for the open notices addressed to the agent, turns the answer
# into text, and replaces the copy atomically. On any failure the old copy stays
# and the failure is recorded. A request or a render that outlasts the hard limit is stopped.

here=${0%/*}
config=${NB_CONFIG:-}
data=${NB_DATA:-}
key=${NB_KEY:-}
token=${NB_TOKEN:-}
addresses=${NB_ADDRESS_LIST:-}
limit=20
case ${NB_SYNC_LIMIT:-} in '' | *[!0-9]*) ;; *) limit=$NB_SYNC_LIMIT ;; esac

[ -n "$config" ] && [ -n "$data" ] && [ -n "$key" ] && [ -d "$data" ] || exit 0
case $key in *[!0-9]*) exit 0 ;; esac

lock="$data/sync.lock"
raw="$data/$key.raw.$$"
tmp="$data/$key.txt.$$"
metatmp="$data/$key.meta.$$"
pid=''

# shellcheck disable=SC2329
finish() {
  [ -z "$pid" ] || stop_job "$pid"
  rm -f "$raw" "$tmp" "$metatmp"
  # Release the lock only if it is still this sync's.
  held=''
  IFS= read -r held < "$lock" 2> /dev/null || :
  [ "$held" != "$token" ] || rm -f "$lock"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM

# shellcheck source=noticeboard-config.sh
. "$here/noticeboard-config.sh" || exit 1
nb_load_config "$config" || exit 0

# Everything the sync tells Marfa comes through the environment or a named
# profile, never the command line.
export MARFA_NO_KEYCHAIN=1
if [ -n "$NB_ENV_FILE" ] && [ -f "$NB_ENV_FILE" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    nb_trim "${line#export }"
    line=$nb_v
    case $line in
      MARFA_API_URL=* | MARFA_API_KEY=*)
        name=${line%%=*}
        nb_trim "${line#*=}"
        value=$nb_v
        case $value in
          \"*\") value=${value#\"} value=${value%\"} ;;
          \'*\') value=${value#\'} value=${value%\'} ;;
        esac
        export "$name=$value"
        ;;
    esac
  done < "$NB_ENV_FILE"
fi

# A notice is open while its status is not completed or canceled; an empty
# status counts as open.
filter='(status_group not_exists OR status_group in ["not_started","in_progress"])'
include=''
if [ "$NB_UNADDRESSED" = true ]; then
  include='metadata'
else
  list=''
  oldifs=$IFS
  IFS='
'
  for address in $addresses; do
    list="${list}${list:+,}\"${address}\""
  done
  IFS=$oldifs
  [ -n "$list" ] || exit 0
  filter="$filter AND tags in [$list]"
fi

set -- items list --type common.notice --filter "$filter" --sort updated-at --direction desc --limit 100 --json
[ -z "$include" ] || set -- "$@" --include "$include"
if [ -n "$NB_PROFILE" ]; then
  unset MARFA_API_URL MARFA_API_KEY MARFA_PROFILE
  set -- "$@" --profile "$NB_PROFILE"
fi

# family <pid>: prints the process and every descendant, one ID per line, from
# the parent IDs that ps reports. Job control (set -m) is not used because
# some shells, such as dash, refuse it without a terminal.
family() {
  f_table=$(ps -A -o pid= -o ppid= 2> /dev/null)
  f_set=" $1 "
  f_grew=1
  while [ "$f_grew" = 1 ]; do
    f_grew=0
    while read -r f_pid f_ppid; do
      case $f_set in
        *" $f_pid "*) ;;
        *" $f_ppid "*) f_set="$f_set$f_pid "; f_grew=1 ;;
      esac
    done << TABLE
$f_table
TABLE
  done
  for f_pid in $f_set; do printf '%s\n' "$f_pid"; done
}

# stop_job <pid>: stops a job started by bounded and all its descendants. It
# freezes the tree first so nothing can start more processes or leave the tree,
# asks every member to end, and kills what is left after a short grace.
stop_job() {
  s_all=$1
  s_round=0
  while [ "$s_round" -lt 5 ]; do
    for s_p in $s_all; do kill -STOP "$s_p" 2> /dev/null; done
    s_next=$(printf '%s\n%s\n' "$s_all" "$(family "$1")" | sort -u)
    [ "$s_next" != "$s_all" ] || break
    s_all=$s_next
    s_round=$((s_round + 1))
  done
  for s_p in $s_all; do kill -TERM "$s_p" 2> /dev/null; done
  for s_p in $s_all; do kill -CONT "$s_p" 2> /dev/null; done
  s_waited=0
  s_alive=1
  while [ "$s_alive" = 1 ] && [ "$s_waited" -lt 5 ]; do
    s_alive=0
    for s_p in $s_all; do
      if kill -0 "$s_p" 2> /dev/null; then s_alive=1; fi
    done
    [ "$s_alive" = 0 ] || { sleep 0.2 2> /dev/null || sleep 1; }
    s_waited=$((s_waited + 1))
  done
  for s_p in $s_all; do kill -KILL "$s_p" 2> /dev/null; done
  wait "$1" 2> /dev/null
}

# bounded <seconds> <output file> <command...>: runs the command with its
# output in the file, and stops it and its descendants at the limit. Succeeds
# only when the command succeeded in time.
bounded() {
  b_limit=$1
  b_out=$2
  shift 2
  "$@" > "$b_out" 2> /dev/null < /dev/null &
  pid=$!
  b_start=$(date +%s)
  while kill -0 "$pid" 2> /dev/null && [ $(($(date +%s) - b_start)) -lt "$b_limit" ]; do
    sleep 0.2 2> /dev/null || sleep 1
  done
  if kill -0 "$pid" 2> /dev/null; then
    stop_job "$pid"
    pid=''
    return 1
  fi
  wait "$pid" 2> /dev/null
  b_status=$?
  pid=''
  return "$b_status"
}

ok=false
unit=$(printf '\037')
address_arg=$(printf '%s' "$addresses" | tr '\n' "$unit")
# marfa refuses MARFA_PROFILE beside a URL or a key, so a profile in the
# environment goes whenever the URL or key come from the env file or environment.
if [ -z "$NB_PROFILE" ] && { [ -n "${MARFA_API_URL:-}" ] || [ -n "${MARFA_API_KEY:-}" ]; }; then
  unset MARFA_PROFILE
fi
if bounded "$limit" "$raw" "$NB_MARFA" "$@" \
  && bounded "$limit" "$tmp" awk -v max="$NB_MAX" -v unaddressed="$NB_UNADDRESSED" -v addresses="$address_arg" \
    -f "$here/noticeboard-render.awk" "$raw"; then
  ok=true
fi

now=$(date +%s)
fetched=0
if [ -f "$data/$key.meta" ]; then
  while IFS='=' read -r name value || [ -n "$name" ]; do
    nb_number "$value" 12 || continue
    [ "$name" != fetched ] || fetched=$value
  done < "$data/$key.meta"
fi
if [ "$ok" = true ]; then
  mv -f "$tmp" "$data/$key.txt" 2> /dev/null || ok=false
fi
if [ "$ok" = true ]; then
  printf 'attempt=%s\nfetched=%s\nfailed=0\n' "$now" "$now" > "$metatmp"
else
  printf 'attempt=%s\nfetched=%s\nfailed=1\n' "$now" "$fetched" > "$metatmp"
fi
mv -f "$metatmp" "$data/$key.meta" 2> /dev/null

# Forget what a session or an address set left behind two weeks ago.
if [ "$ok" = true ]; then
  find "$data" -maxdepth 1 -type f -mtime +14 \( -name 'shown-*' -o -name '*.txt' -o -name '*.meta' -o -name '*.raw.*' \) \
    -exec rm -f {} + 2> /dev/null
fi
exit 0
