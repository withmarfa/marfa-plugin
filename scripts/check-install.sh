#!/usr/bin/env bash
# Installs the plugin from this checkout into throwaway Claude Code and Codex
# homes, and checks that each host lists every skill in skills/ and the bundled
# docs server marfa-docs, that the plugin carries the two noticeboard hooks
# (Claude Code from its plugin details, Codex from its app server) and no
# agents or LSP servers, and that the hooks print nothing with no config.
#
# Usage: scripts/check-install.sh [claude|codex]...  (both when none is named)
# Set CLAUDE or CODEX to run a particular build of either command.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
claude_cmd="${CLAUDE:-claude}"
codex_cmd="${CODEX:-codex}"

tmp="$(mktemp -d)"
# The Codex app server can still be writing to its home as it stops, so the
# removal tries again.
cleanup() { rm -rf "${tmp}" 2> /dev/null || { sleep 2; rm -rf "${tmp}"; }; }
trap cleanup EXIT

skills=()
for dir in "${root}"/skills/*/; do
  skills+=("$(basename "${dir}")")
done
if [ "${#skills[@]}" -eq 0 ]; then
  echo "error: no skills found in ${root}/skills" >&2
  exit 1
fi

# The two hooks are declared once, in hooks/hooks.json, which both hosts read.
check_hooks() {
  local event out
  for event in SessionStart UserPromptSubmit; do
    grep -q "\"${event}\"" "${root}/hooks/hooks.json" || fail "hooks/hooks.json does not declare ${event}"
  done
  # With no config file the hook prints nothing and exits 0.
  for event in session prompt; do
    out="$(cd "${tmp}" && MARFA_NOTICEBOARD_CONFIG="${tmp}/no-such-config" sh "${root}/hooks/noticeboard.sh" "${event}" < /dev/null 2>&1)" \
      || fail "the noticeboard hook exits non-zero with no config"
    [ -z "${out}" ] || fail "the noticeboard hook prints something with no config: ${out}"
  done
}

failures=0
fail() {
  echo "FAIL: $*" >&2
  failures=$((failures + 1))
}

check_claude() {
  local home="${tmp}/claude" details before="${failures}"
  mkdir -p "${home}"
  CLAUDE_CONFIG_DIR="${home}" "${claude_cmd}" plugin marketplace add "${root}" > /dev/null
  CLAUDE_CONFIG_DIR="${home}" "${claude_cmd}" plugin install marfa@withmarfa > /dev/null
  details="$(CLAUDE_CONFIG_DIR="${home}" "${claude_cmd}" plugin details marfa@withmarfa)"

  local expected
  expected="$(printf '%s\n' "${skills[@]}" | sort | paste -sd, - | sed 's/,/, /g')"
  grep -Eq "Skills \(${#skills[@]}\)[[:space:]]+${expected}\$" <<< "${details}" \
    || fail "Claude Code does not list exactly the skills: ${expected}"
  grep -Eq "MCP servers \(1\)[[:space:]]+marfa-docs[[:space:]]" <<< "${details}" \
    || fail "Claude Code does not list exactly the marfa-docs server"
  grep -Eq "Hooks \(2\)[[:space:]]+SessionStart, UserPromptSubmit([[:space:]]|\$)" <<< "${details}" \
    || fail "Claude Code does not list exactly the SessionStart and UserPromptSubmit hooks"
  local component
  for component in "Agents" "LSP servers"; do
    grep -Eq "^[[:space:]]*${component} \(0\)" <<< "${details}" \
      || fail "Claude Code lists ${component} in the plugin"
  done
  [ "${failures}" -gt "${before}" ] || echo "Claude Code: installed marfa@withmarfa with skills ${expected} and marfa-docs"
}

# Asks the Codex app server, over a pipe, which hooks the plugin declares. It
# needs no sign-in and trusts nothing, so it runs in the throwaway home.
check_codex_hooks() {
  local home="$1" out="${tmp}/codex-hooks.json" fifo="${tmp}/codex-hooks.fifo" pid waited=0
  mkfifo "${fifo}"
  mkdir -p "${tmp}/hooks-cwd"
  CODEX_HOME="${home}" "${codex_cmd}" app-server < "${fifo}" > "${out}" 2> /dev/null &
  pid=$!
  exec 3> "${fifo}"
  # An app server that exits early closes the pipe: report that, not SIGPIPE.
  trap '' PIPE
  printf '%s\n' \
    '{"id":1,"method":"initialize","params":{"clientInfo":{"name":"check-install","version":"0"}}}' \
    '{"method":"initialized"}' \
    "{\"id\":2,\"method\":\"hooks/list\",\"params\":{\"cwds\":[\"${tmp}/hooks-cwd\"]}}" >&3 \
    || fail "the Codex app server closed its input before hooks/list"
  while [ "${waited}" -lt 60 ] && kill -0 "${pid}" 2> /dev/null && ! grep -q '^{"id":2,' "${out}" 2> /dev/null; do
    sleep 0.5
    waited=$((waited + 1))
  done
  exec 3>&-
  trap - PIPE
  kill "${pid}" 2> /dev/null || true
  # An app server that ignores TERM is killed after a few seconds.
  waited=0
  while [ "${waited}" -lt 10 ] && kill -0 "${pid}" 2> /dev/null; do
    sleep 0.5
    waited=$((waited + 1))
  done
  kill -9 "${pid}" 2> /dev/null || true
  wait "${pid}" 2> /dev/null || true
  grep -q '^{"id":2,"result"' "${out}" || fail "the Codex app server did not answer hooks/list"
  [ "$(grep -o '"pluginId":"marfa@withmarfa"' "${out}" | wc -l)" -eq 2 ] \
    || fail "Codex does not list exactly two hooks from marfa@withmarfa"
  grep -q '"eventName":"sessionStart"' "${out}" || fail "Codex does not list the sessionStart hook"
  grep -q '"eventName":"userPromptSubmit"' "${out}" || fail "Codex does not list the userPromptSubmit hook"
}

check_codex() {
  local home="${tmp}/codex" prompt before="${failures}"
  mkdir -p "${home}"
  CODEX_HOME="${home}" "${codex_cmd}" plugin marketplace add "${root}" > /dev/null
  CODEX_HOME="${home}" "${codex_cmd}" plugin add marfa@withmarfa > /dev/null
  # Prints the input Codex would send the model, which lists the skills it
  # loaded. It needs no sign-in.
  prompt="$(cd "${tmp}" && CODEX_HOME="${home}" "${codex_cmd}" debug prompt-input "hello" 2> /dev/null)"

  local skill
  for skill in "${skills[@]}"; do
    grep -Eq "marfa:${skill}([^a-z0-9-]|\$)" <<< "${prompt}" \
      || fail "Codex does not list the skill marfa:${skill}"
  done
  local mcp servers
  mcp="$(CODEX_HOME="${home}" "${codex_cmd}" mcp list)"
  grep -Eq '^marfa-docs[[:space:]]+https://docs\.marfa\.so/mcp([[:space:]]|$)' <<< "${mcp}" \
    || fail "Codex does not list marfa-docs at https://docs.marfa.so/mcp"
  servers="$(awk 'NR > 1 && NF { print $1 }' <<< "${mcp}")"
  [ "${servers}" = "marfa-docs" ] \
    || fail "Codex does not list exactly the marfa-docs server: ${servers}"
  check_codex_hooks "${home}"
  [ "${failures}" -gt "${before}" ] || echo "Codex: installed marfa@withmarfa with skills ${skills[*]/#/marfa:} and marfa-docs"
}

check_hooks

hosts=("$@")
if [ "${#hosts[@]}" -eq 0 ]; then
  hosts=(claude codex)
fi
for host in "${hosts[@]}"; do
  case "${host}" in
    claude) check_claude ;;
    codex) check_codex ;;
    *)
      echo "error: unknown host ${host}; use claude or codex" >&2
      exit 2
      ;;
  esac
done

if [ "${failures}" -gt 0 ]; then
  exit 1
fi
