#!/usr/bin/env bash
# Writes the brief a wave session reads first: where the feature stands, in at most 40 lines.
#   handoff.sh <feature>
# Writes .claude/workflow/<feature>/handoff.md and prints "HANDOFF <absolute path>" and nothing else.
# It runs build-position.sh on <docs_dir>/<feature>/plan.md (plan-fix.md is read next to it) with
# .claude/workflow/<feature>/pr-states.tsv (an empty one when that file is absent), and lists the current
# wave's tasks, the number of tasks merged in earlier waves, and the notes.md lines still unresolved.
# build-feature runs it before it opens a wave session; the wave session reads only this file and the plan.
# Exit 2 on bad usage or when the plan is missing.

set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/config.sh" || exit 2
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

feature="${1:-}"; (($# == 1)) || { echo "usage: handoff.sh <feature>" >&2; exit 2; }
[[ -n "$feature" && "$feature" != */* && "$feature" != .* ]] || { echo "handoff.sh: bad feature name '$feature'" >&2; exit 2; }

runtime="$WF_PROJECT/.claude/workflow/$feature"
docs="$WF_PROJECT/$(cfg .docs_dir)/$feature"
plan="$docs/plan.md"; fix="$docs/plan-fix.md"
[[ -f "$plan" ]] || { echo "handoff.sh: no plan at $plan" >&2; exit 2; }
mkdir -p "$runtime"

states="$runtime/pr-states.tsv"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/handoff.XXXXXX")"; trap 'rm -rf "$tmp"' EXIT
[[ -f "$states" ]] || { : >"$tmp/states.tsv"; states="$tmp/states.tsv"; }
pos="$(cd "$WF_PROJECT" && "$here/build-position.sh" "$plan" "$states")" || { echo "$pos" >&2; exit 2; }

wave="$(sed -n 's/^CURRENT_WAVE=//p' <<<"$pos")"
target="$(grep -hm1 'PR target' "$plan" ${fix:+"$fix"} 2>/dev/null | grep -o '`[^`]*`' | head -1 | tr -d '`')"
[[ -f "$fix" ]] || fix=""
auto="$(jq -r 'if (.auto_merge.task_prs // false) then "on" else "off" end' "$WF_CONFIG")"

out="$runtime/handoff.md"
{
  echo "# Handoff: $feature, wave $wave"
  echo "- Project root: $WF_PROJECT"
  echo "- Plan: $plan${fix:+, fix plan: $fix}"
  echo "- Integration branch: ${target:--}"
  echo "- Auto-merge task PRs: $auto"
  echo "- Result file: $runtime/wave-$wave.json   (write it only with wave-result.sh)"
  echo "## Wave $wave tasks"
  tasks="$(grep -E "^T[0-9]+ wave=$wave " <<<"$pos" | sed -E 's/ wave=[^ ]+//; s/ integration=[^ ]+//; s/ pr=-//' | head -20)"
  echo "${tasks:-None.}"
  echo "## Earlier waves"
  done_n="$(awk -v w="${wave:-0}" '/^T[0-9]+ / { split($2, a, "="); if (w == "none" || a[2] + 0 < w + 0) if ($0 ~ / status=done /) n++ } END { print n + 0 }' <<<"$pos")"
  echo "- $done_n task(s) merged."
  echo "## Open notes"
  notes="$(grep -E '[Bb]locked|left to the user|wontfix|FAIL|UNVERIFIED|still open' "$runtime/notes.md" 2>/dev/null | head -10)"
  echo "${notes:-None.}"
} >"$out.tmp" && mv "$out.tmp" "$out"
echo "HANDOFF $out"
