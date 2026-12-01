#!/usr/bin/env bash
# handoff.sh and wave-result.sh, in a throwaway repository (no gh, no network).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

git init -q -b main "$T/app"; cd "$T/app"
mkdir -p .claude/workflow/demo specs/demo
jq '.docs_dir = "specs"' "$SRC/templates/workflow.example.json" >.claude/workflow.json
printf '.claude/workflow/\n' >.gitignore
cat >specs/demo/plan.md <<'PLAN'
# Plan: Demo
Status: approved.

## Wave 1
## T1: first  [ ]
- **Lane**: A
- **Issue**: #11
- **Branch**: `feat/11-first`
- **PR target**: `feat/7-demo`

## T2: second  [ ]
- **Lane**: B
- **Issue**: #12
- **Branch**: `feat/12-second`
- **PR target**: `feat/7-demo`

## Wave 2
## T3: third  [ ]
- **Lane**: A
- **Issue**: #13
- **Branch**: `feat/13-third`
- **PR target**: `feat/7-demo`
PLAN
W=.claude/workflow/demo
H="$SRC/scripts/handoff.sh"; R="$SRC/scripts/wave-result.sh"

# No states file: wave 1, both tasks todo, nothing merged before.
out="$(bash $H demo)"; rc=$?
[[ $rc == 0 && "$out" == "HANDOFF $T/app/$W/handoff.md" && "$(wc -l <<<"$out" | tr -d ' ')" == 1 ]] && ok "handoff: prints HANDOFF <path> only" || ko "handoff: $rc $out"
F=$W/handoff.md
[[ "$(sed -n 1p $F)" == "# Handoff: demo, wave 1" && "$(sed -n 2p $F)" == "- Project root: $T/app" ]] && ok "handoff: header and project root" || ko "handoff: header: $(head -2 $F)"
grep -qx -- "- Plan: $T/app/specs/demo/plan.md" $F && grep -qx -- '- Integration branch: feat/7-demo' $F \
  && grep -qx -- '- Auto-merge task PRs: off' $F && grep -qx -- "- Result file: $T/app/$W/wave-1.json   (write it only with wave-result.sh)" $F \
  && ok "handoff: plan, integration branch, auto-merge, result file" || ko "handoff: fields: $(cat $F)"
grep -q '^T1 lane=A issue=#11 branch=feat/11-first status=todo plan=' $F && grep -q '^T2 lane=B' $F && ! grep -q '^T3 ' $F \
  && ok "handoff: lists only the current wave's tasks" || ko "handoff: tasks: $(cat $F)"
grep -qx -- '- 0 task(s) merged.' $F && ok "handoff: no earlier waves" || ko "handoff: earlier"
[[ "$(tail -n 1 $F)" == "None." ]] && ok "handoff: no notes gives None." || ko "handoff: notes: $(tail -n 2 $F)"

# Wave 1 merged: wave 2 is current, 2 tasks counted earlier; auto_merge on; fix plan named.
printf 'feat/11-first MERGED 21\nfeat/12-second MERGED 22\n' >$W/pr-states.tsv
jq '.auto_merge.task_prs = true' .claude/workflow.json >x && mv x .claude/workflow.json
cat >$W/notes.md <<'NOTES'
- T1: review major: null check → fixed in abc123
- #12: UI check FAIL on the login page → left to the user
- T2: flaky check → retried
- T3: blocked: waiting for credentials
NOTES
for i in $(seq 1 12); do echo "- T$i: wontfix item $i" >>$W/notes.md; done
printf '## Wave 3\n## T4: fix  [ ]\n- **Lane**: A\n- **Issue**: #14\n- **Branch**: `fix/14-x`\n- **PR target**: `feat/7-demo`\n' >specs/demo/plan-fix.md
bash $H demo >/dev/null
[[ "$(sed -n 1p $F)" == "# Handoff: demo, wave 2" ]] && grep -qx -- '- 2 task(s) merged.' $F && grep -q '^T3 lane=A .* status=todo' $F && ! grep -q '^T1 ' $F \
  && ok "handoff: next wave current, merged tasks counted" || ko "handoff: wave 2: $(cat $F)"
grep -qx -- "- Plan: $T/app/specs/demo/plan.md, fix plan: $T/app/specs/demo/plan-fix.md" $F && grep -qx -- '- Auto-merge task PRs: on' $F \
  && ok "handoff: fix plan and auto-merge on" || ko "handoff: fix/auto: $(sed -n 3,5p $F)"
n="$(sed -n '/^## Open notes/,$p' $F | tail -n +2 | wc -l | tr -d ' ')"
grep -q 'UI check FAIL' $F && grep -q 'blocked: waiting' $F && ! grep -q 'flaky check' $F && ! grep -q 'null check' $F && [[ $n == 10 ]] \
  && ok "handoff: open notes filtered and capped at 10" || ko "handoff: notes ($n): $(tail -n 12 $F)"
(($(wc -l <$F) <= 40)) && ok "handoff: at most 40 lines" || ko "handoff: $(wc -l <$F) lines"

bash $H >/dev/null 2>&1; [[ $? == 2 ]] && ok "handoff: no argument exits 2" || ko "handoff: no arg"
bash $H nope >/dev/null 2>&1; [[ $? == 2 ]] && ok "handoff: no plan exits 2" || ko "handoff: no plan"
bash $H ../x >/dev/null 2>&1; [[ $? == 2 ]] && ok "handoff: bad feature exits 2" || ko "handoff: bad name"

# ---- wave-result.sh ----
wr() { bash $R demo "$@" 2>&1; }
J=$W/wave-2.json
out="$(wr 2 status)"; rc=$?
[[ $rc == 0 && "$out" == "WAVE 2 none - " ]] && ok "wave-result: status without a file" || ko "wave-result: none: $rc [$out]"
out="$(wr 2 init --session local_a)"
[[ "$out" == "WAVE 2 starting" && "$(jq -c '[.wave,.session,.status,.reason,.tasks,.settled,.loop_id]' $J)" == '[2,"local_a","starting","",{},[],null]' ]] && ok "wave-result: init creates the file" || ko "wave-result: init: $out $(cat $J)"
[[ "$(wr 2 status)" == "WAVE 2 starting local_a " ]] && ok "wave-result: status line" || ko "wave-result: status: $(wr 2 status)"
wr 2 set status=running loop_id=abc12 reason="PR #3: conflict" >/dev/null
[[ "$(jq -c '[.status,.loop_id,.reason]' $J)" == '["running","abc12","PR #3: conflict"]' && "$(wr 2 status)" == "WAVE 2 running local_a PR #3: conflict" ]] && ok "wave-result: set status, loop_id, reason" || ko "wave-result: set: $(cat $J)"
wr 2 set loop_id=null >/dev/null
[[ "$(jq -c .loop_id $J)" == null ]] && ok "wave-result: loop_id=null is JSON null" || ko "wave-result: null"
wr 2 task T3 status=waiting pr=31 >/dev/null
[[ "$(jq -c '.tasks.T3' $J)" == '{"status":"waiting","pr":31,"handled_feedback":[],"fix_rounds":0}' ]] && ok "wave-result: task creates an entry with defaults" || ko "wave-result: task: $(jq -c .tasks $J)"
wr 2 task T3 fix_rounds=2 >/dev/null
wr 2 task T3 extra_rounds=1 >/dev/null && [[ "$(jq -c '.tasks.T3.extra_rounds' $J)" == 1 ]] && ok "wave-result: extra_rounds" || ko "wave-result: extra_rounds"
wr 2 task T3 extra_rounds=x >/dev/null 2>&1 && ko "wave-result: extra_rounds must be a number" || ok "wave-result: extra_rounds must be a number"
wr 2 handled T3 c1 r7 c1 >/dev/null; wr 2 handled T3 r7 >/dev/null
[[ "$(jq -c '.tasks.T3 | [.fix_rounds, .pr, (.handled_feedback | sort)]' $J)" == '[2,31,["c1","r7"]]' ]] && ok "wave-result: fix_rounds, handled without duplicates" || ko "wave-result: handled: $(jq -c .tasks $J)"
wr 2 settled 31 30 31 >/dev/null
[[ "$(wr 2 list-settled)" == "30,31" && "$(wr 2 list-handled)" == "c1,r7" ]] && ok "wave-result: list-settled and list-handled" || ko "wave-result: lists: $(wr 2 list-settled) $(wr 2 list-handled)"
[[ "$(wr 2 get | jq -c .wave)" == 2 ]] && ok "wave-result: get prints the JSON" || ko "wave-result: get"
wr 2 init >/dev/null
[[ "$(jq -r '.status + .session' $J)" == "startinglocal_a" && "$(jq -c '.settled' $J)" == "[30,31]" && "$(jq -c '.tasks.T3.pr' $J)" == 31 ]] && ok "wave-result: init on an existing file keeps tasks, settled, session" || ko "wave-result: re-init: $(cat $J)"
wr 2 init --session local_b >/dev/null
[[ "$(jq -r .session $J)" == local_b ]] && ok "wave-result: init --session replaces the session" || ko "wave-result: session"
ls $W/*.tmp* >/dev/null 2>&1 && ko "wave-result: temp file left behind" || ok "wave-result: no temp files left"
[[ "$(wr 3 list-settled)" != "" ]] && ok "wave-result: another wave's file is separate (no file: error)" || ko "wave-result: wave 3"
# wait: returns at once when the status is outside --while, times out (40) while it stays inside, and
# returns 0 once another writer moves the status out of the set.
wr 2 set status=merged >/dev/null
out="$(wr 2 wait --timeout 5 --interval 1)"; rc=$?
[[ $rc == 0 && "$out" == "WAVE 2 merged local_b "* ]] && ok "wave-result: wait returns when the status is done" || ko "wave-result: wait done: $rc [$out]"
wr 2 set status=running >/dev/null
out="$(wr 2 wait --timeout 1 --interval 1)"; rc=$?
[[ $rc == 40 && "$out" == "WAVE 2 running local_b "* ]] && ok "wave-result: wait times out with 40" || ko "wave-result: wait timeout: $rc [$out]"
( sleep 2; wr 2 set status=left_to_user 'reason=PR #3: conflict' >/dev/null ) &
out="$(wr 2 wait --timeout 20 --interval 1)"; rc=$?; wait
[[ $rc == 0 && "$out" == "WAVE 2 left_to_user local_b PR #3: conflict" ]] && ok "wave-result: wait sees a change by another writer" || ko "wave-result: wait change: $rc [$out]"
out="$(wr 2 wait --while left_to_user,running --timeout 1 --interval 1)"; rc=$?
[[ $rc == 40 ]] && ok "wave-result: wait --while keeps waiting on listed statuses" || ko "wave-result: wait --while: $rc [$out]"
wr 2 wait --while bogus >/dev/null 2>&1; [[ $? == 2 ]] && ok "wave-result: wait rejects a bad status" || ko "wave-result: wait bad status"
wr 2 set status=starting >/dev/null

bad() { wr "$@" >/dev/null; [[ $? == 2 ]] && ok "wave-result: $* exits 2" || ko "wave-result: $* did not exit 2"; }
bad 2 set status=nonsense
bad 2 set colour=red
bad 2 set status
bad 2 task T3 status=nonsense
bad 2 task T3 pr=abc
bad 2 task X1 status=done
bad 2 settled abc
bad 2 handled T3
bad 2 bogus
bad x status
bad 2
out="$(bash $R ../x 2 status 2>&1)"; [[ $? == 2 ]] && ok "wave-result: bad feature exits 2" || ko "wave-result: bad feature"
bash $R >/dev/null 2>&1; [[ $? == 2 ]] && ok "wave-result: no arguments exits 2" || ko "wave-result: no args"
[[ ! -e $W/wave-x.json ]] && ok "wave-result: bad usage creates nothing" || ko "wave-result: created"

done_tests
