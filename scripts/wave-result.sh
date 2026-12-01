#!/usr/bin/env bash
# The record of one build wave, kept by the wave session that runs it (state.json stays the main session's).
#   wave-result.sh <feature> <n> init [--session <id>]
#   wave-result.sh <feature> <n> set <key>=<value>...      keys: status, reason, session, loop_id (null clears it)
#   wave-result.sh <feature> <n> task <T> <key>=<value>... keys: status, pr, fix_rounds, extra_rounds
#   wave-result.sh <feature> <n> handled <T> <id>...       review/feedback ids already dealt with
#   wave-result.sh <feature> <n> settled <pr>...           PR numbers that need no more watching
#   wave-result.sh <feature> <n> get | status | list-handled | list-settled
#   wave-result.sh <feature> <n> wait [--while <s1,s2,...>] [--timeout <sec>] [--interval <sec>]
# File: .claude/workflow/<feature>/wave-<n>.json
#   {"wave":2,"session":"","status":"starting","reason":"","tasks":{"T3":{"status":"todo","pr":null,
#    "handled_feedback":[],"fix_rounds":0}},"settled":[],"loop_id":null}
# extra_rounds (absent means 0): fix rounds the user granted beyond the 2 of run-wave step 4.
# Wave status: starting running waiting_review left_to_user merged blocked failed.
# Task status: todo resume waiting done closed blocked.
# init creates the file (status starting) or, when it exists, keeps its tasks, settled and handled ids and
# sets status starting again. Prints "WAVE <n> starting". "status" prints "WAVE <n> <status> <session|-> <reason>"
# ("WAVE <n> none -" when there is no file). list-handled and list-settled print comma-separated ids for
# gh-watch.sh --handled / --settled. Writes are atomic (temp file, then mv). Exit 2 on bad usage.
# wait blocks with no model while the status is one of --while (default starting,running,waiting_review),
# reading the file every --interval seconds (default 15), and prints the status line when it leaves that
# set (exit 0) or when --timeout seconds pass (default 540, under Bash's 10-minute cap; exit 40). The main
# session calls it in its own turn, so a whole build stays in the turn the user started.

set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/config.sh" || exit 2

usage() { echo "usage: wave-result.sh <feature> <n> init [--session <id>] | set k=v... | task <T> k=v... | handled <T> <id>... | settled <pr>... | get | status | list-handled | list-settled | wait [--while s,...] [--timeout sec] [--interval sec]" >&2; exit 2; }
die() { echo "wave-result.sh: $1" >&2; exit 2; }
(($# >= 3)) || usage

feature="$1"; n="$2"; cmd="$3"; shift 3
[[ -n "$feature" && "$feature" != */* && "$feature" != .* ]] || die "bad feature name '$feature'"
[[ "$n" =~ ^[0-9]+$ ]] || die "bad wave number '$n'"
file="$WF_PROJECT/.claude/workflow/$feature/wave-$n.json"
WAVE_STATUSES=" starting running waiting_review left_to_user merged blocked failed "
TASK_STATUSES=" todo resume waiting done closed blocked "

# need_file: the file must exist (every command but init and status).
need_file() { [[ -f "$file" ]] || die "no $file (run init first)"; }
# apply <jq args...>: runs the filter on the file and replaces it atomically.
apply() {
  local tmp="$file.tmp.$$"
  jq "$@" "$file" >"$tmp" && mv "$tmp" "$file" || { rm -f "$tmp"; die "could not update $file"; }
}
new_task='{status: "todo", pr: null, handled_feedback: [], fix_rounds: 0}'

case "$cmd" in
  init)
    session=""
    if (($# > 0)); then [[ "$1" == --session && $# == 2 && -n "$2" ]] || usage; session="$2"; fi
    mkdir -p "$(dirname "$file")"
    if [[ -f "$file" ]]; then
      apply --arg s "$session" '.status = "starting" | if $s != "" then .session = $s else . end'
    else
      jq -n --argjson w "$n" --arg s "$session" \
        '{wave: $w, session: $s, status: "starting", reason: "", tasks: {}, settled: [], loop_id: null}' >"$file.tmp.$$" &&
        mv "$file.tmp.$$" "$file" || die "could not write $file"
    fi
    echo "WAVE $n starting" ;;
  set)
    (($# >= 1)) || usage
    need_file
    for kv in "$@"; do
      k="${kv%%=*}"; v="${kv#*=}"
      [[ "$kv" == *=* ]] || die "expected key=value, got '$kv'"
      case "$k" in
        status) [[ "$WAVE_STATUSES" == *" $v "* ]] || die "bad status '$v'"; apply --arg v "$v" '.status = $v' ;;
        reason | session) apply --arg k "$k" --arg v "$v" '.[$k] = $v' ;;
        loop_id) if [[ "$v" == null || -z "$v" ]]; then apply '.loop_id = null'; else apply --arg v "$v" '.loop_id = $v'; fi ;;
        *) die "unknown key '$k' (status, reason, session, loop_id)" ;;
      esac
    done ;;
  task)
    (($# >= 2)) || usage
    need_file
    t="$1"; shift
    [[ "$t" =~ ^T[0-9]+$ ]] || die "bad task id '$t'"
    apply --arg t "$t" "(.tasks[\$t] // $new_task) as \$x | .tasks[\$t] = \$x"
    for kv in "$@"; do
      k="${kv%%=*}"; v="${kv#*=}"
      [[ "$kv" == *=* ]] || die "expected key=value, got '$kv'"
      case "$k" in
        status) [[ "$TASK_STATUSES" == *" $v "* ]] || die "bad task status '$v'"; apply --arg t "$t" --arg v "$v" '.tasks[$t].status = $v' ;;
        pr | fix_rounds | extra_rounds)
          [[ "$v" =~ ^[0-9]+$ ]] || die "$k must be a number, got '$v'"
          apply --arg t "$t" --arg k "$k" --argjson v "$v" '.tasks[$t][$k] = $v' ;;
        *) die "unknown task key '$k' (status, pr, fix_rounds, extra_rounds)" ;;
      esac
    done ;;
  handled)
    (($# >= 2)) || usage
    need_file
    t="$1"; shift
    [[ "$t" =~ ^T[0-9]+$ ]] || die "bad task id '$t'"
    apply --arg t "$t" "(.tasks[\$t] // $new_task) as \$x | .tasks[\$t] = \$x"
    for id in "$@"; do apply --arg t "$t" --arg i "$id" '.tasks[$t].handled_feedback |= (. + [$i] | unique)'; done ;;
  settled)
    (($# >= 1)) || usage
    need_file
    for pr in "$@"; do
      [[ "$pr" =~ ^[0-9]+$ ]] || die "bad PR number '$pr'"
      apply --argjson p "$pr" '.settled |= (. + [$p] | unique)'
    done ;;
  get) (($# == 0)) || usage; need_file; cat "$file" ;;
  status)
    (($# == 0)) || usage
    if [[ -f "$file" ]]; then
      jq -r '"WAVE \(.wave) \(.status) \(if (.session // "") == "" then "-" else .session end) \(.reason // "")"' "$file"
    else echo "WAVE $n none - "; fi ;;
  list-handled) (($# == 0)) || usage; need_file; jq -r '[.tasks[].handled_feedback[]] | unique | join(",")' "$file" ;;
  list-settled) (($# == 0)) || usage; need_file; jq -r '.settled | join(",")' "$file" ;;
  wait)
    while_set="starting,running,waiting_review"; timeout=540; interval=15
    while (($# > 0)); do
      (($# >= 2)) || usage
      case "$1" in
        --while) while_set="$2" ;;
        --timeout) [[ "$2" =~ ^[0-9]+$ ]] || die "bad timeout '$2'"; timeout="$2" ;;
        --interval) [[ "$2" =~ ^[0-9]+$ && "$2" -gt 0 ]] || die "bad interval '$2'"; interval="$2" ;;
        *) usage ;;
      esac
      shift 2
    done
    for s in ${while_set//,/ }; do [[ "$WAVE_STATUSES" == *" $s "* ]] || die "bad status '$s'"; done
    line() {
      if [[ -f "$file" ]]; then
        jq -r '"WAVE \(.wave) \(.status) \(if (.session // "") == "" then "-" else .session end) \(.reason // "")"' "$file"
      else echo "WAVE $n none - "; fi
    }
    end=$((SECONDS + timeout))
    while :; do
      cur="none"; [[ -f "$file" ]] && cur="$(jq -r '.status' "$file" 2>/dev/null)"
      [[ ",$while_set," == *",$cur,"* ]] || { line; exit 0; }
      ((SECONDS >= end)) && { line; exit 40; }
      sleep "$interval"
    done ;;
  *) usage ;;
esac
