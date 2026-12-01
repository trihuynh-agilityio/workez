---
name: build-feature
description: Phase 3 (Build) orchestrator, run by hand after create-task-issues (`/clear`, then `/workez:build-feature <feature>`, so the build starts in a fresh context) or to resume; the Stop hook starts it only for an older state. Use it only for a feature whose plan is approved and has sub-issues. Runs an approved, issue-linked plan wave by wave: in Claude Desktop each wave runs in its own new session (`workez:run-wave`: two lanes in parallel as subagents, task PRs, the wait for merge, fixes of review feedback and failed checks), and this session only starts the waves, archives the finished ones and finally opens the PR to the base branch; elsewhere it runs the waves itself. With auto_merge.task_prs a ready task PR is merged on its own. Run with the feature folder name. Re-run it any time; it resumes from GitHub state.
model: opus
allowed-tools: Read Write Edit Glob Grep Agent ToolSearch mcp__ccd_session__start_session mcp__ccd_session_mgmt__list_sessions mcp__ccd_session_mgmt__archive_session mcp__ccd_session_mgmt__set_session_title CronCreate CronList CronDelete Bash(git status*) Bash(git log*) Bash(git branch*) Bash(git rev-parse *) Bash(git worktree *) Bash(git ls-remote *) Bash(*/scripts/worktree.sh *) Bash(*/scripts/build-position.sh *) Bash(*/scripts/gh-watch.sh *) Bash(*/scripts/mark-merged.sh *) Bash(*/scripts/merge-task-pr.sh *) Bash(*/scripts/cleanup-feature.sh *) Bash(*/scripts/code-head.sh*) Bash(*/scripts/note.sh *) Bash(*/scripts/handoff.sh *) Bash(*/scripts/wave-result.sh *)
---

# Build a feature

Runs the whole of Phase 3 for one feature. It is the orchestrator: it runs the waves (each in its own session, see step 0; the wave work is in `${CLAUDE_PLUGIN_ROOT}/skills/run-wave/SKILL.md`) and does the final step. It is idempotent: every run computes its position from `plan.md` (plus `plan-fix.md`, if verify added fix waves), the wave result files and GitHub, never from memory, then advances as far as it can. It never merges a PR, except a ready task PR into the integration branch when `auto_merge.task_prs` is on, and then only through `merge-task-pr.sh` (in `run-wave`). The final PR is always the user's.

Argument: `<feature-name>`, the folder under `<docs_dir>`.

## Paths

- Settings: `<project root>/.claude/workflow.json`. Below, `<docs_dir>` is its `docs_dir`, `<remote>` is `github.remote`, `<base>` is the `BASE=` line of `${CLAUDE_PLUGIN_ROOT}/scripts/worktree.sh base` (`branches.base`, else the repository's default branch; never assume `main`), and the commands are its `commands` (each runs in its `dir`). Every worktree this skill or its lanes make comes from `worktree.sh create` (fetch, cut from `<remote>/<start>`, preflight), never from a hand-written `git worktree add`. The **project folder** of a worktree is the worktree root plus the project's path inside the repository (`git -C <project root> rev-parse --show-prefix`; empty when the project is the repository root).
- Project root: the folder that holds `.claude/workflow.json` and `<docs_dir>`. Plan: `<project root>/<docs_dir>/<feature-name>/plan.md`. Fix tasks: `plan-fix.md` next to it, written by `workez:verify-feature` after a FAIL (its tasks already have issues). A task's **plan path** is always the absolute path of the `plan=` file `build-position.sh` prints for it, so a fix task gets `plan-fix.md` everywhere (lane, implementer, reviewer, UI verifier, gates). Scripts: `${CLAUDE_PLUGIN_ROOT}/scripts/` (they find the project from the current folder, a worktree included; run from elsewhere, prefix `WF_PROJECT=<project root>`). State: `<project root>/.claude/workflow/<feature-name>/state.json` (this session's only; a wave session writes `wave-<n>.json`); notes: `notes.md` beside it, written only with `${CLAUDE_PLUGIN_ROOT}/scripts/note.sh <feature-name> <subject> "<what>" ["<outcome>"]` (see "Notable issues").
- Auto-merge: `auto_merge.task_prs` in workflow.json (read it with `jq -r '.auto_merge.task_prs // false'`; absent means false). Below, "auto-merge on" means it is `true`.
- Integration branch: the `PR target:` of the tasks (named by `naming.integration_branch`). Repo root worktrees: `<repo root>/.claude/worktrees/`.


## Local tracker

With `"tracker": "local"` in `.claude/workflow.json`, follow "Local tracker" in `${CLAUDE_PLUGIN_ROOT}/WORKFLOW.md`; it wins over the GitHub wording below. Preconditions: no task has `Issue: pending` (`local` is ready). Without `<remote>`, skip every fetch, `ls-remote` and push, and cut the integration branch from the local `<base>`. `run-wave` step 3: the watch can only see merges; its step 4 never runs unless the user pastes review comments in chat. When the user says a task's merge request was merged and the watch still shows it OPEN (a squash merge), run `${CLAUDE_PLUGIN_ROOT}/scripts/mark-merged.sh <feature-name> <task-id>` and run step 2 again (a wave session does the same itself). With `auto_merge.task_prs` on, the background wait of `run-wave` merges ready merge requests itself through `merge-task-pr.sh` (`git merge --no-ff`, then a push of the integration branch when there is a remote). Step 5: the final pull request is a merge request file for the integration branch into `<base>`; give the user its path and link.

## 0. Runner

Load the session tools with one `ToolSearch` query: `select:mcp__ccd_session__start_session,mcp__ccd_session_mgmt__list_sessions,mcp__ccd_session_mgmt__archive_session,mcp__ccd_session_mgmt__set_session_title`. Loaded: **session mode** (Claude Desktop). Rename this session `<feature-name> · orchestrator` with `set_session_title` (ignore a failure). Not available: **in-session mode**: for each wave read `${CLAUDE_PLUGIN_ROOT}/skills/run-wave/SKILL.md` and carry it out here with the arguments `<feature-name> <wave> inline`, then continue from step 2 (its merged path re-runs this skill from step 1).

**Wake shortcut** (session mode, before step 1): in a `<side-sessions-event>` turn, when state `phase` is `build`, `wave_session` is set and `${CLAUDE_PLUGIN_ROOT}/scripts/wave-result.sh <feature-name> <state wave> status` says `starting`, `running` or `waiting_review`, end the turn with no text: the wave session is still working, and steps 1 and 2 (fetches, `gh-watch.sh` for every task) would only cost tokens on every wake. In a turn the user started (a rerun, "go"), go straight to **Wait in this turn** (step 3) for that wave instead. Any other status goes on to step 1.

In session mode this session only orchestrates: each wave runs in its own new session (lanes, task PRs, the wait for merge, the fixes of its step 4: `workez:run-wave`), so a wave never reads the history of earlier waves. Its result file is `<runtime>/wave-<n>.json`, written only by `${CLAUDE_PLUGIN_ROOT}/scripts/wave-result.sh` (`WR` below), where `<runtime>` is `<project root>/.claude/workflow/<feature-name>`. `state.json` stays this session's.

## 1. Preconditions

Stop and tell the user what to do if any fails:

- plan.md line 2 is `Status: approved.` and no task has `Issue: pending`; otherwise: run `/workez:create-task-issues <feature-name>`.
- This session is not building another feature: `${CLAUDE_PLUGIN_ROOT}/scripts/build-lock.sh <feature-name>` prints `FREE`. Features run by other sessions build at the same time (each session has its own Playwright browsers, and each feature its own ports), but one session drives its two browsers for one feature at a time; a feature in `waiting_review` does not count. On `BUSY <feature>`, name that feature and stop.
- The integration branch exists. If not, create it from the freshly fetched base, never from a stale local copy or another branch: `git fetch <remote> <base>`, then `git branch --no-track <name> <remote>/<base>`, then the preflight `worktree.sh check <name>` (it must print `PREFLIGHT=ok`; on failure delete that new branch, report the message and stop). If it is not on `<remote>` (`git ls-remote --exit-code --heads <remote> <name>`), push it once with `git push -u <remote> <name>`: this is the only push besides task branches, and `workez:create-task-pr` needs the base on GitHub.
- Bring it up to date locally with a fast-forward fetch, no merge: `git fetch <remote> <name>:<name>`. If that is refused because it is not a fast-forward, stop and report; never force.

Then write the state file (see "State").

## 2. Position

1. Run `gh-watch.sh <Branch>:<Issue number>` for every task (read-only; its exit code does not matter here). Write each `STATE <branch> <state> <pr> <issue>` line to `<project root>/.claude/workflow/<feature-name>/pr-states.tsv` as `<branch> <OPEN|MERGED|CLOSED|NONE> [pr-number]` (no number for `NONE`). If the integration task has no PR but its check passed (state `tasks.<id>.status` is `done`, see step 5), add the line `CHECK <task-id> PASS`.
2. Run `build-position.sh <plan path> .claude/workflow/<feature-name>/pr-states.tsv`. The integration task is the one it prints with `integration=yes` (its `Branch:` says "only if fixes are needed"); never assume its id. Its `ACTION` is the next step:
   - `blocked`: a PR was closed without merge, or a task has no issue. Set status `blocked`, label a closed task `status:blocked`, write a note for it (`PR #<n> closed without merge` → `blocked`), report, stop.
   - `start`: go to step 3 for the listed tasks (it dispatches the wave).
   - `wait`: go to step 3 (the wave is waiting for its PRs).
   - `integrate`: only the integration task is left; go to step 5 for it.
   - `finish`: go to step 5 (its check already passed, or it needed fixes and its PR is merged).
3. Update the state's wave from the output (in in-session mode also the per-task statuses). Every `done` task whose state did not say `done` before gets `status:done` and its sub-issue closed (see "Task labels"), in the batch of step 3 (`start`), step 5 (`integrate`, `finish`) or, for `blocked` and `wait`, one batch here; in session mode skip tasks of a wave whose `WR … status` is `merged` (the wave session did it). After that batch, run `${CLAUDE_PLUGIN_ROOT}/scripts/cleanup-feature.sh <feature-name> --task <task-id>` for each of those tasks, which removes its worktree and local branch once merged; report any `KEPT` line.

## 3. Wave

Earlier waves are MERGED by definition. In in-session mode, carry out `run-wave` as in step 0. In session mode:

**Dispatch** (ACTION `start` or `wait`, wave `<n>`):

1. `WR <feature-name> <n> status`. When a session is recorded (`state.wave_session`) and the status is `starting`, `running`, `waiting_review` or `left_to_user`, check it is alive with `list_sessions {"linked": true}` (archived or missing = dead). Alive: report one line with the link `[<feature-name> · wave <n>](#<session id>)` (for `left_to_user` say what is left), then **Wait in this turn**.
2. Otherwise run `${CLAUDE_PLUGIN_ROOT}/scripts/handoff.sh <feature-name>`, then `start_session` with `initiation: "user_asked"`, `context: "fresh"`, `use_worktree: false`, `wake_when_done: true`, `title` `<feature-name> · wave <n>`, `name` `<feature-name>-w<n>` (handle: `[a-z0-9-]`, at most 24 characters; cut the feature part, keep `-w<n>`), a `background` (at least 80 characters: what workez is, that this session owns only wave `<n>` of `<feature-name>`, that the main session owns `state.json` and starts later waves) and the `prompt` "Invoke the `workez:run-wave` skill with the arguments `<feature-name> <n>`. Handoff: `<absolute handoff.md path>`." (absolute paths, nothing left as `${...}`). Then `WR <feature-name> <n> init --session <id>`; state `wave` = n, status `in_progress`, `wave_session` = the id. Report one line with the session link and go on to **Wait in this turn**; do not end the turn.
3. **Start refused** (the app refuses starts in turns begun by a cron, a background-command wake or another automated event): do not run the wave inline. Tell the user in one line to send any message here (for example "go") to start wave `<n>` in its own session, and stop. A missing tool means in-session mode.

**Wait in this turn.** The app holds back a finished session's note after many automated turns in a row with no user message (in practice about nine), and it refuses `start_session` in a turn that no user message began. So the build stays in the turn the user started: never end the turn while a wave runs. Call `WR <feature-name> <n> wait` in the foreground (Bash `timeout` 600000; it blocks with no model for up to 9 minutes and prints the wave's status line), with no text between calls:

- exit 40 (still `starting`, `running` or `waiting_review`): check the wave session is alive with `list_sessions {"linked": true}` (archived or missing = dead: state status `blocked`, report it with the link, end the turn); alive, call `wait` again.
- `merged`: `archive_session` that wave's session (only sessions this feature started; never delete), then go on to the next wave (step 2 of this skill; its `start` dispatches the next wave session in this same turn) or step 5.
- `blocked`, `failed`: state status `blocked`, report with the session link and `reason`, keep the session, end the turn.
- `left_to_user`: report it with the link once (compare with `state.reported`, store the reason there), then keep waiting with `wait --while starting,running,waiting_review,left_to_user`, so the wave goes on by itself once the user fixes or merges the PR on GitHub. The user can also end the turn; a rerun resumes here.

**When woken** (a `<side-sessions-event>` turn, after this session ended its turn), run from step 1 as usual: the wake shortcut ends it while the wave is still working, and any other status is handled as in **Wait in this turn**. A start refused in such a turn is step 3's **Start refused**.

## 5. Finish

Reached with `ACTION=integrate` or `ACTION=finish`. This step makes two `workez:github-ops` calls, one batch before the check and one after.

First batch: for each newly `done` task `swap-label <issue> status:in-review status:done` and `close-issue <issue>`, then (with `ACTION=integrate`) `swap-label <integration task issue> <its current status label> status:in-progress`, and always `find-pr <integration branch>` and `find-issue <docs_dir>/<feature-name>/intent.md`. Keep the PR (if any) and the feature issue number.

1. **Integration check**, only with `ACTION=integrate`, for the task listed in `TASKS=`. In a worktree of the integration branch (`git worktree add <repo root>/.claude/worktrees/<name with - for /> <name>`, then the `commands.install` commands in its project folder), run the `commands.test`, `commands.lint`, `commands.build` and `commands.format_check` commands once. If anything fails, write a note (subject `integration`, `check failed: <command>` → `blocked`), call `workez:github-ops swap-label <its issue> status:in-progress status:blocked`, set status `blocked`, report the output and stop. On success, add `CHECK <task-id> PASS` to the states file and set `tasks.<task-id>.status` to `done`.
2. Check `git diff --stat <remote>/<base>...<integration branch>` touches only files from the plan and `plan-fix.md` plus this feature's docs.
3. If the first batch found a PR for the integration branch, reuse it. Otherwise write the body to `<project root>/.claude/workflow/<feature-name>/pr-final.md`: the `pr-description` output for `<remote>/<base>...<integration branch>` (base `<base>`, skip its step 4 and title; if the project has no `pr-description` skill, write a short summary of the change instead), then the `## Notable issues` section (built per "Notable issues", also written alone to `<project root>/.claude/workflow/<feature-name>/notable.md`), then a `## Tasks` heading over a table of the task PRs (issue, title, PR link; no `T<n>` ids), the acceptance table from plan.md (requirement, task, test), the suite result, and as the last line `Created by workflow; review and merge by a human.`. Nothing auto-merges this final PR, with auto-merge on or off; say so to the user. Write the feature issue comment to `<project root>/.claude/workflow/<feature-name>/build-done.md`: the task PRs and the final PR (`$<create-pr line>.url` when it is created in the batch below).
4. Second batch, one `workez:github-ops` call: `swap-label <integration task issue> status:in-progress status:done` and `close-issue <integration task issue>` (only when its check ran in item 1), `create-pr <integration branch> <base> "<final PR title>" <pr-final.md>` (only when no PR exists; the title is `naming.final_pr_title` from `.claude/workflow.json`, with `{feature_name}` = the H1 of intent.md without "Intent: "), `comment <feature issue> --body-file <build-done.md>`, `swap-label <feature issue> phase:tasks-ready phase:build-done`; when the first batch found an existing final PR, also `append-pr-section <pr> <notable.md> "## Notable issues"` (it replaces the section in place).
5. Remove the worktree of the integration branch. Hand off to verify. **Session mode:** archive the last wave's session, then start the verify session with `start_session` (`initiation: "user_asked"`, `context: "fresh"`, `use_worktree: false`, `wake_when_done: true`, `title` `<feature-name> · verify`, `name` `<feature-name>-verify`, same cut rule as for waves; a later verify round: `<feature-name> · verify <round>`, `-v<round>`; a `background` of at least 80 characters; `prompt` "Invoke the `workez:verify-feature` skill with the argument `<feature-name>`.") and write the state: phase `build`, status `done`, `handed_off` **true** (so the `Stop` hook does not also start verify here), `verify_session` = its id, `loop_id` null. **In-session mode, or the start was refused or the tool is missing:** phase `build`, status `done`, `handed_off` **false** (this is what lets the `Stop` hook start `workez:verify-feature`; only this step ever writes false, and only here are all task PRs merged and the final PR open), `loop_id` null. Do not commit, do not start another phase.

**Woken during verify** (state phase `verify`): do nothing, unless `<runtime>` no longer exists (verify step 9 cleaned up): then archive every linked session whose title starts with `<feature-name> · ` and say the feature is done. A verify FAIL whose fix plan the user approved writes the state `phase: tasks, status: done, handed_off: false` in the verify session; its `Stop` hook does not hand off (this session owns the feature), and this session's `Stop` hook hands off to this skill after its next turn. When this skill starts fix waves and `state.verify_session` is set, archive that verify session and clear the field.

## Notable issues

The log is `<project root>/.claude/workflow/<feature-name>/notes.md`: one line per event, `- <subject>: <what> → <outcome>`, subject the task's `#<n>` (local tracker: its title), `verify` or `integration`, never a `T<n>` id. Log only decision points a final reviewer needs, never routine passes. The final PR (and a `workez:build-task` PR) gets a short section condensed from it: read `notes.md`; write a file whose first line is `## Notable issues`, then at most 8 one-line bullets: merge lines about one issue or item, unresolved items (blocked, still open, wontfix, deferred or minor with their follow-up issue, left to the user, FAIL, UNVERIFIED) first, an item a later line resolves (a verify FAIL before `verify: PASS after fix round <n>`) shown as resolved, drop noise, keep `#<n>` issue and PR references so GitHub links them, no paragraphs. Lines `auto-merged PR #<n> (<sha>)` (local tracker: `auto-merged MR <branch> (<sha>)`), written by `merge-task-pr.sh` when `auto_merge.task_prs` is on, become one bullet listing the PRs. `None.` when `notes.md` is missing or empty.

## Task labels

Each task sub-issue (its `Issue:` in the plan) carries one status label beside `task`, so its progress shows on GitHub:

| Label | When |
|---|---|
| `status:in-progress` | its lane (or the integration check) starts |
| `status:in-review` | its PR is open |
| `status:done` | its PR is merged (integration task: the check passed) |
| `status:blocked` | its lane is BLOCKED or FAILED, its PR was closed without merge, or the integration check failed |

Set one with a `swap-label <issue> <previous status label> <new label>` line in the `workez:github-ops` batch of the step that moves the task; the previous one is the label of the row before (any status label the issue has, if unsure). `swap-label` creates a missing label and still adds the new one when the old one is absent. Labels never close an issue: when a task reaches `status:done`, add `close-issue <issue>` for that task's sub-issue to the same batch (the integration task: when its check passes). Close only task sub-issues, never the feature issue (the one `find-issue` returns): it stays open until the user decides, after the final PR to `<base>` is merged. Never close a `blocked` or `in-review` task.

## State

`<project root>/.claude/workflow/<feature-name>/state.json`, git-ignored, written with `Write`:

```json
{"feature": "<name>", "phase": "build", "status": "in_progress|waiting_review|blocked|done", "handed_off": true, "wave": 0, "wave_session": "", "verify_session": "", "reported": "", "tasks": {"T1": {"status": "todo|resume|waiting|done|closed", "pr": 31, "handled_feedback": [], "fix_rounds": 0}}, "settled": [], "loop_id": null}
```

In session mode the per-task fields (`tasks`, `settled`, `loop_id`) live in `wave-<n>.json` (see `wave-result.sh`) and stay empty here; in in-session mode the `run-wave` steps keep them in `wave-<n>.json` too, so this file only holds `wave`, the sessions, `reported` (the last `left_to_user` or `blocked` report, so a wake does not repeat it) and the build status.

`settled` (in `wave-<n>.json`) holds the PR numbers whose MERGED or CLOSED state the watch has already labelled, so `gh-watch.sh` stops reporting them.

`handed_off` is `true` while the build runs, so `next-phase.sh` ignores it. Only step 5 writes `false` (in-session mode), or `true` with `verify_session` (session mode); in in-session mode the hook then starts `workez:verify-feature` once.

## Rules

- Never merge a PR except through `merge-task-pr.sh` (in `run-wave`) when `auto_merge.task_prs` is on (task PRs into the integration branch only); never merge the final PR, never push `<base>` or any `branches.protected` branch, never force push, never use `gh pr merge`, `git merge` or `gh pr review` yourself. The deny rules and the push hook (it blocks `branches.protected`) stay.
- Never edit `intent.md` or `spec.md`; `plan.md` and `plan-fix.md` are not edited here at all.
- Opus only for this skill and `run-wave`; the lanes and implementer are Sonnet; GitHub writes are Haiku (`workez:github-ops`), one batch per decision point; PR states and the watch use `gh-watch.sh`.
- Report concisely at each stop: wave number, per-task status, PR links, the wave session link, and what the user does next.
- In session mode never run a wave's lanes, watch or `run-wave` step 4 fixes here, and never write `wave-<n>.json` except through `wave-result.sh`.
