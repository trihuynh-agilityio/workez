#!/usr/bin/env bash
# next-phase.sh (one state per feature) and cleanup-feature.sh, in a throwaway repository.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

git init -q --bare "$T/remote.git"
git init -q -b main "$T/app"; cd "$T/app"
git config user.email t@example.com; git config user.name test
mkdir -p .claude/workflow
jq '.github.remote = "origin" | .branches.base = "main" | .docs_dir = "specs"' "$SRC/templates/workflow.example.json" >.claude/workflow.json
printf '.claude/workflow/\n.claude/worktrees/\n' >.gitignore
echo base >README.md; git add -A; git commit -q -m init
git remote add origin "$T/remote.git"
seed() { git --git-dir="$T/remote.git" fetch -q "$T/app" "+$1:$1"; git fetch -q origin "$1" 2>/dev/null; }
seed main
W=.claude/workflow
# The notification it runs on an allowed stop goes to $T/notify.out (the transcript ran a workez skill).
echo '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"workez:plan-feature"}}]}}' >"$T/wz.jsonl"
# hook [stop_hook_active] [session]: one Stop of session s1 (or the one given).
hook() { echo "{\"stop_hook_active\": ${1:-false}, \"session_id\": \"${2:-s1}\", \"transcript_path\": \"$T/wz.jsonl\"}" | bash $SRC/hooks/next-phase.sh 2>"$T/notify.out"; }
# own <feature> [session]: the owner file claim-feature.sh writes.
own() { mkdir -p $W/$1; echo "${2:-s1}" >$W/$1/owner; }

# ---- next-phase.sh ----
[[ -z "$(hook)" ]] && ok "hook: no state, stop allowed" || ko "hook: no state"
[[ "$(head -n 1 "$T/notify.out")" == "app: finished" ]] && ok "hook: an allowed stop notifies" || ko "hook: notify: $(cat "$T/notify.out")"

mkdir -p $W/alpha $W/beta $W/gamma
echo '{"feature":"alpha","phase":"build","status":"waiting_review","handed_off":true}' >$W/alpha/state.json
[[ -z "$(hook)" ]] && ok "hook: waiting_review never advances" || ko "hook: waiting_review"

own beta; own gamma
echo '{"feature":"beta","phase":"plan","status":"done","handed_off":false}' >$W/beta/state.json
sleep 1
echo '{"feature":"gamma","phase":"design","status":"done","handed_off":false}' >$W/gamma/state.json
out="$(hook | jq -r .reason)"
[[ "$out" == *'"beta"'*design-feature* ]] && ok "hook: oldest ready feature first (beta -> design-feature)" || ko "hook: first: $out"
[[ ! -s "$T/notify.out" ]] && ok "hook: a hand-off does not notify" || ko "hook: hand-off notified: $(cat "$T/notify.out")"
[[ "$(jq .handed_off $W/beta/state.json)" == true ]] && ok "hook: beta marked handed off" || ko "hook: mark"
[[ "$(jq .handed_off $W/gamma/state.json)" == false ]] && ok "hook: gamma untouched" || ko "hook: gamma touched"
# A stop inside the turn the hook started (stop_hook_active) still hands off the next ready phase.
out="$(hook true | jq -r .reason)"
[[ "$out" == *'"gamma"'*write-plan* ]] && ok "hook: stop_hook_active still hands off gamma -> write-plan" || ko "hook: second: $out"
[[ -z "$(hook true)" ]] && ok "hook: nothing left, even with stop_hook_active (no loop)" || ko "hook: repeat"

# Two sessions in one project: each hands off only its own feature.
own delta s1; own eps s2
echo '{"feature":"eps","phase":"plan","status":"done","handed_off":false}' >$W/eps/state.json
sleep 1
echo '{"feature":"delta","phase":"plan","status":"done","handed_off":false}' >$W/delta/state.json
out="$(hook false s1 | jq -r .reason)"
[[ "$out" == *'"delta"'* && "$(jq .handed_off $W/eps/state.json)" == false ]] \
  && ok "hook: s1 skips s2's older feature and takes its own" || ko "hook: s1 took: $out"
[[ -z "$(hook false s1)" && "$(jq .handed_off $W/eps/state.json)" == false ]] \
  && ok "hook: s1 never takes s2's feature" || ko "hook: s1 stole eps"
grep -q 'allow:not-ready other-sessions=eps' $W/hook.log && ok "hook: log names features waiting for other sessions" || ko "hook: other-sessions log"
out="$(hook false s2 | jq -r .reason)"
[[ "$out" == *'"eps"'*design-feature* ]] && ok "hook: s2 hands off its own feature" || ko "hook: s2: $out"

# No owner file (a state from before the claim hook): the session whose transcript wrote it.
mkdir -p $W/zeta
echo '{"feature":"zeta","phase":"plan","status":"done","handed_off":false}' >$W/zeta/state.json
[[ -z "$(hook false s3)" ]] && ok "hook: an unowned state is not taken by a session that never wrote it" || ko "hook: unowned taken"
cp "$T/wz.jsonl" "$T/wz.bak"
echo '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Write","input":{"file_path":"/p/.claude/workflow/zeta/state.json"}}]}}' >>"$T/wz.jsonl"
out="$(hook false s3 | jq -r .reason)"
[[ "$out" == *'"zeta"'* ]] && ok "hook: an unowned state goes to the session that wrote it" || ko "hook: unowned: $out"
mv "$T/wz.bak" "$T/wz.jsonl"
rm -rf $W/delta $W/eps $W/zeta

# ---- claim-feature.sh ----
claim() { jq -n --arg s "$1" --arg t "$2" --argjson i "$3" '{session_id:$s, tool_name:$t, tool_input:$i}' | bash $SRC/hooks/claim-feature.sh; }
mkdir -p $W/omega
claim s1 Write "{\"file_path\":\"$PWD/$W/omega/state.json\"}"
[[ "$(cat $W/omega/owner)" == s1 ]] && ok "claim: Write of state.json records the session" || ko "claim: Write"
claim s2 Bash '{"command":"mkdir -p .claude/workflow/omega && printf x > .claude/workflow/omega/state.json"}'
[[ "$(cat $W/omega/owner)" == s2 ]] && ok "claim: a Bash redirect to state.json records the session" || ko "claim: Bash"
claim s1 Bash '{"command":"cat .claude/workflow/omega/state.json"}'
[[ "$(cat $W/omega/owner)" == s2 ]] && ok "claim: reading state.json claims nothing" || ko "claim: read claimed"
claim s3 Skill '{"skill":"workez:design-feature","args":"omega"}'
[[ "$(cat $W/omega/owner)" == s3 ]] && ok "claim: running a workez skill for the feature takes it over" || ko "claim: Skill"
claim s1 Skill '{"skill":"other:thing","args":"omega"}'
claim s1 Skill '{"skill":"workez:plan-feature","args":"add a search box"}'
[[ "$(cat $W/omega/owner)" == s3 && ! -e $W/add ]] && ok "claim: other skills and free-text arguments claim nothing" || ko "claim: false claim"
claim s1 Skill '{"skill":"workez:design-feature","args":"../.."}'
[[ ! -e .claude/owner && ! -e owner ]] && ok "claim: a path argument is ignored" || ko "claim: path"
# sessions.tsv: one mark per phase change of a session, with its transcript path; a repeat adds nothing.
S=$W/omega/sessions.tsv
[[ "$(wc -l <$S | tr -d ' ')" -ge 1 && "$(head -n 1 $S | awk -F'\t' '{print $2 "|" $3 "|" $4}')" == "s1|-|-" ]] && ok "claim: records a sessions.tsv mark (no state yet: phase -)" || ko "claim: sessions.tsv: $(cat $S 2>&1)"
echo '{"feature":"omega","phase":"design","status":"in_progress"}' >$W/omega/state.json
n="$(wc -l <$S | tr -d ' ')"
jq -n --arg d "$PWD/$W/omega/state.json" '{session_id:"s7", transcript_path:"/t/s7.jsonl", tool_name:"Write", tool_input:{file_path:$d}}' | bash $SRC/hooks/claim-feature.sh
jq -n --arg d "$PWD/$W/omega/state.json" '{session_id:"s7", transcript_path:"/t/s7.jsonl", tool_name:"Write", tool_input:{file_path:$d}}' | bash $SRC/hooks/claim-feature.sh
[[ "$(tail -n 1 $S | awk -F'\t' '{print $2 "|" $3 "|" $4}')" == "s7|design|/t/s7.jsonl" && "$(wc -l <$S | tr -d ' ')" == $((n + 1)) ]] \
  && ok "claim: mark has session, phase and transcript; the same phase is not repeated" || ko "claim: mark: $(cat $S)"
echo '{"feature":"omega","phase":"build","status":"in_progress"}' >$W/omega/state.json
jq -n --arg d "$PWD/$W/omega/state.json" '{session_id:"s7", transcript_path:"/t/s7.jsonl", tool_name:"Write", tool_input:{file_path:$d}}' | bash $SRC/hooks/claim-feature.sh
[[ "$(tail -n 1 $S | cut -f3)" == build && "$(wc -l <$S | tr -d ' ')" == $((n + 2)) ]] && ok "claim: a phase change adds a mark" || ko "claim: phase change: $(cat $S)"

# Orchestrator rule: build-feature writes the orchestrator file; other sessions then never take owner.
claim s7 Skill '{"skill":"workez:build-feature","args":"omega"}'
[[ "$(cat $W/omega/orchestrator)" == s7 && "$(cat $W/omega/owner)" == s7 ]] && ok "claim: Skill build-feature writes orchestrator and owner" || ko "claim: orchestrator: $(cat $W/omega/orchestrator 2>&1)"
n="$(wc -l <$S | tr -d ' ')"
claim s9 Skill '{"skill":"workez:run-wave","args":"omega 2"}'
claim s9 Write "{\"file_path\":\"$PWD/$W/omega/state.json\"}"
[[ "$(cat $W/omega/owner)" == s7 && "$(cat $W/omega/orchestrator)" == s7 ]] && ok "claim: another session's Skill/Write keeps owner while an orchestrator exists" || ko "claim: owner moved: $(cat $W/omega/owner)"
[[ "$(wc -l <$S | tr -d ' ')" -gt "$n" && "$(tail -n 1 $S | cut -f2)" == s9 ]] && ok "claim: that session is still marked in sessions.tsv" || ko "claim: no mark: $(cat $S)"
claim s9 Bash '{"command":"bash /p/scripts/wave-result.sh omega 2 set status=running"}'
n="$(wc -l <$S | tr -d ' ')"
claim s10 Bash '{"command":"cd /x && /p/scripts/handoff.sh omega"}'
claim s10 Write "{\"file_path\":\"$PWD/$W/omega/wave-2.json\"}"
[[ "$(cat $W/omega/owner)" == s7 && "$(awk -F'\t' '$2 == "s10"' $S | wc -l | tr -d ' ')" == 1 ]] && ok "claim: wave-result.sh, handoff.sh and wave-N.json attribute the feature" || ko "claim: attribution: $(cat $S)"
claim s11 Skill '{"skill":"workez:build-feature","args":"omega"}'
[[ "$(cat $W/omega/orchestrator)" == s11 && "$(cat $W/omega/owner)" == s11 ]] && ok "claim: build-feature by hand in another session takes over" || ko "claim: takeover"
rm -rf $W/omega

# ---- build-lock.sh ----
lock() { bash $SRC/scripts/build-lock.sh "$1"; }
own one s1; own two s2; own three s1
echo '{"feature":"two","phase":"build","status":"in_progress","handed_off":true}' >$W/two/state.json
[[ "$(lock one)" == FREE ]] && ok "build-lock: another session's build does not block" || ko "build-lock: other session: $(lock one)"
echo '{"feature":"three","phase":"task","status":"in_progress","handed_off":true}' >$W/three/state.json
out="$(lock one)"; rc=$?
[[ $rc == 1 && "$out" == "BUSY three" ]] && ok "build-lock: this session's own build blocks" || ko "build-lock: same session: $rc $out"
echo '{"feature":"three","phase":"build","status":"waiting_review","handed_off":true}' >$W/three/state.json
[[ "$(lock one)" == FREE ]] && ok "build-lock: waiting_review does not block" || ko "build-lock: waiting_review"
rm $W/two/owner
[[ "$(lock one)" == "BUSY two" ]] && ok "build-lock: an unowned build counts as this session's" || ko "build-lock: unowned"
rm -rf $W/one $W/two $W/three

rm -rf $W/alpha $W/beta $W/gamma
echo '{"feature":"legacy","phase":"build","status":"done","handed_off":false}' >$W/state.json
[[ -z "$(hook)" && "$(jq .handed_off $W/state.json)" == false ]] && ok "hook: a state.json outside a feature folder is ignored" || ko "hook: top-level state read"
rm -f $W/state.json
grep -q 'block:handoff-to-write-plan state={"feature":"gamma"' $W/hook.log && ok "hook: log names the feature" || ko "hook: log"
n="$(wc -l <$W/hook.log)"; hook >/dev/null
(($(wc -l <$W/hook.log) == n + 1)) && ok "hook: a short log is only appended to" || ko "hook: short log"
for i in $(seq 1 1200); do echo "old line $i"; done >$W/hook.log
hook >/dev/null
[[ "$(wc -l <$W/hook.log | tr -d ' ')" == 500 && "$(tail -n 1 $W/hook.log)" == *"decision=allow:not-ready"* ]] \
  && grep -q '^old line 702$' $W/hook.log && ! grep -q '^old line 701$' $W/hook.log \
  && ok "hook: a log past 1000 lines keeps its last 500" || ko "hook: log trim ($(wc -l <$W/hook.log) lines)"
[[ -z "$(ls $W/hook.log.* 2>/dev/null)" ]] && ok "hook: no temp file left" || ko "hook: temp file left"

# ---- cleanup-feature.sh ----
# Integration branch with three tasks: T1 merged (clean worktree, with untracked review/evidence
# records), T2 merged but with uncommitted work, T3 not merged.
git branch -q feat/7-demo main
mkdir -p specs/demo
cat >specs/demo/plan.md <<'EOF'
# Plan: Demo
Status: approved.

## Wave 0

## T1: One  [ ]
- **Branch**: `feat/8-one`
- **PR target**: `feat/7-demo`

## T2: Two  [ ]
- **Branch**: `feat/9-two`
- **PR target**: `feat/7-demo`

## T3: Three  [ ]
- **Branch**: `feat/10-three`
- **PR target**: `feat/7-demo`
EOF
wt() { bash -c "source $SRC/scripts/lib/config.sh && wf_worktree_path $1"; }
for b in feat/8-one feat/9-two feat/10-three; do
  git worktree add -q -b "$b" "$(wt "$b")" feat/7-demo
  echo "$b" >"$(wt "$b")/${b##*/}.txt"; git -C "$(wt "$b")" add -A; git -C "$(wt "$b")" commit -q -m "$b"
done
W1="$(wt feat/8-one)"; W2="$(wt feat/9-two)"; W3="$(wt feat/10-three)"
mkdir -p "$W1/specs/demo/reviews" "$W1/specs/demo/evidence/T1"; echo r >"$W1/specs/demo/reviews/T1.md"; echo p >"$W1/specs/demo/evidence/T1/01.png"
git worktree add -q "$T/int" feat/7-demo
git -C "$T/int" merge -q --no-ff -m "merge one" feat/8-one; git -C "$T/int" merge -q --no-ff -m "merge two" feat/9-two
git worktree remove "$T/int"
seed feat/7-demo
echo dirty >>"$W2/9-two.txt"

out="$($SRC/scripts/cleanup-feature.sh demo --task T1 --dry-run)"
[[ "$out" == *"WOULD REMOVE worktree"*"WOULD REMOVE branch feat/8-one"* && -d "$W1" ]] && ok "cleanup --dry-run: lists, removes nothing" || ko "dry-run: $out"
out="$($SRC/scripts/cleanup-feature.sh demo --task T1)"
[[ ! -d "$W1" ]] && ! git show-ref -q --verify refs/heads/feat/8-one && ok "cleanup --task T1: merged clean task removed (records ignored)" || ko "task T1: $out"
out="$($SRC/scripts/cleanup-feature.sh demo --task T2)"
[[ -d "$W2" && "$out" == *"KEPT worktree"*"uncommitted"* ]] && git show-ref -q --verify refs/heads/feat/9-two && ok "cleanup --task T2: dirty worktree and its branch kept" || ko "task T2: $out"
git -C "$W2" checkout -q -- 9-two.txt
out="$($SRC/scripts/cleanup-feature.sh demo --task T3)"
[[ ! -d "$W3" && "$out" == *"KEPT branch feat/10-three"*"not contained"* ]] && git show-ref -q --verify refs/heads/feat/10-three && ok "cleanup --task T3: clean worktree removed, unmerged branch kept" || ko "task T3: $out"

# Whole feature: evidence worktree (pushed), runtime, local evidence and reviews, Playwright output.
EV="$(wt feat/7-demo-evidence)"
git worktree add -q --orphan -b feat/7-demo-evidence "$EV"; echo s >"$EV/s.png"; git -C "$EV" add -A; git -C "$EV" commit -q -m shots
seed feat/7-demo-evidence
mkdir -p $W/demo $W/playwright-a specs/demo/evidence/verify specs/demo/reviews
echo '{"feature":"demo","phase":"verify","status":"in_progress","handed_off":true}' >$W/demo/state.json
echo x >$W/playwright-a/shot.png; echo v >specs/demo/evidence/verify/verification.md
mkdir -p $W/other; echo '{"feature":"other","phase":"plan","status":"in_progress","handed_off":true}' >$W/other/state.json
mkdir -p $W/lane-slots; echo demo >$W/lane-slots/0; echo other >$W/lane-slots/1
out="$($SRC/scripts/cleanup-feature.sh demo)"
[[ ! -e $W/lane-slots/0 && "$(cat $W/lane-slots/1)" == other ]] && ok "cleanup feature: its port slot freed, others kept" || ko "cleanup slot: $(ls $W/lane-slots)"
[[ ! -d "$W2" ]] && ! git show-ref -q --verify refs/heads/feat/9-two && ok "cleanup feature: remaining merged task removed" || ko "feature T2: $out"
[[ ! -d "$EV" ]] && ! git show-ref -q --verify refs/heads/feat/7-demo-evidence && ok "cleanup feature: pushed evidence worktree and branch removed" || ko "feature evidence: $out"
[[ ! -d $W/demo && ! -d specs/demo/evidence && ! -d specs/demo/reviews ]] && ok "cleanup feature: runtime, evidence, reviews removed" || ko "feature dirs: $out"
[[ -f $W/playwright-a/shot.png && "$out" == *"KEPT Playwright output"* ]] && ok "cleanup feature: Playwright output kept while another feature runs" || ko "playwright kept: $out"
[[ -d $W/other ]] && ok "cleanup feature: other feature's state untouched" || ko "other state"
git ls-remote --heads origin | grep -q 'feat/7-demo$' && git ls-remote --heads origin | grep -q 'feat/7-demo-evidence' \
  && ok "cleanup feature: remote branches untouched" || ko "remote branches"
git show-ref -q --verify refs/heads/feat/10-three && ok "cleanup feature: unmerged branch still kept" || ko "unmerged kept"
git show-ref -q --verify refs/heads/feat/7-demo && [[ "$out" == *"KEPT branch feat/7-demo "*"final PR not merged"* ]] \
  && ok "cleanup feature: integration branch kept before the final PR is merged" || ko "integration kept: $out"
rm -rf $W/other
$SRC/scripts/cleanup-feature.sh demo >/dev/null
[[ ! -f $W/playwright-a/shot.png ]] && ok "cleanup feature: Playwright output cleared when nothing else runs" || ko "playwright cleared"

# The final PR is merged into the base (a merge commit on the remote main): the local integration
# branch goes, the remote branches stay.
git merge -q --no-ff -m "Merge pull request" feat/7-demo; seed main   # main is checked out here
out="$($SRC/scripts/cleanup-feature.sh demo --dry-run)"
[[ "$out" == *"WOULD REMOVE branch feat/7-demo"* ]] && git show-ref -q --verify refs/heads/feat/7-demo \
  && ok "cleanup feature --dry-run: lists the merged integration branch" || ko "int dry-run: $out"
out="$($SRC/scripts/cleanup-feature.sh demo)"
! git show-ref -q --verify refs/heads/feat/7-demo && ok "cleanup feature: merged integration branch removed" || ko "int removed: $out"
git ls-remote --heads origin | grep -q 'feat/7-demo$' && ok "cleanup feature: remote integration branch untouched" || ko "remote int"
git show-ref -q --verify refs/heads/feat/10-three && [[ "$out" == *"KEPT branch feat/10-three"* ]] \
  && ok "cleanup feature: unmerged task branch still kept" || ko "unmerged after merge: $out"

# Squash merge: the base gets the change, not the commits, so the branch is kept.
git branch -q feat/11-sq main; git checkout -q feat/11-sq; echo sq >sq.txt; git add sq.txt; git commit -q -m sq; git checkout -q main
perl -pi -e 's#feat/7-demo#feat/11-sq#g' specs/demo/plan.md
git merge -q --squash feat/11-sq >/dev/null; git commit -q -m "squash"; seed main
out="$($SRC/scripts/cleanup-feature.sh demo)"
git show-ref -q --verify refs/heads/feat/11-sq && [[ "$out" == *"KEPT branch feat/11-sq"*"squash"* ]] \
  && ok "cleanup feature: squash-merged integration branch kept" || ko "squash: $out"

# A standalone task (build-task): the plan is in the runtime folder and the PR target is the base.
# Merged into main: the task goes, main and its runtime stay apart, the task's evidence branch goes.
git branch -q feat/20-solo main
SW="$(wt feat/20-solo)"; git worktree add -q "$SW" feat/20-solo
echo solo >"$SW/solo.txt"; git -C "$SW" add -A; git -C "$SW" commit -q -m solo
git merge -q --no-ff -m "Merge solo" feat/20-solo; seed main
SEV="$(wt feat/20-solo-evidence)"
git worktree add -q --orphan -b feat/20-solo-evidence "$SEV"; echo s >"$SEV/s.png"; git -C "$SEV" add -A; git -C "$SEV" commit -q -m shots
seed feat/20-solo-evidence
mkdir -p $W/solo
printf '# Task: Solo\nStatus: approved.\n\n## T1: solo  [ ]\n- **Branch**: `feat/20-solo`\n- **PR target**: `main`\n' >$W/solo/plan.md
echo '{"feature":"solo","phase":"task","status":"done","handed_off":true}' >$W/solo/state.json
[[ -z "$(hook)" ]] && ok "hook: a standalone task never advances" || ko "hook: task phase"
out="$($SRC/scripts/cleanup-feature.sh solo)"
[[ ! -d "$SW" ]] && ! git show-ref -q --verify refs/heads/feat/20-solo && ok "cleanup task: merged standalone task removed" || ko "solo task: $out"
git show-ref -q --verify refs/heads/main && [[ "$out" != *"branch main"* ]] && ok "cleanup task: the base branch is never removed" || ko "solo base: $out"
[[ ! -d "$SEV" ]] && ! git show-ref -q --verify refs/heads/feat/20-solo-evidence && ok "cleanup task: the task's evidence branch removed" || ko "solo evidence: $out"
[[ ! -d $W/solo ]] && ok "cleanup task: runtime folder with its plan removed" || ko "solo runtime: $out"

done_tests
