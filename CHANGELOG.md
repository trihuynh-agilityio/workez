# Changelog

Every notable change to the workez plugin. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html):

- **major**: a change that needs action in projects already using the plugin, such as a renamed or removed `workflow.json` key, skill or agent, or a new required key;
- **minor**: a new skill, agent, script or optional `workflow.json` key;
- **patch**: a fix or wording change that keeps every project working as it is.

Add each change under `Unreleased` as you make it. `tools/release.sh` turns that section into a version (see README).

## [Unreleased]

## [0.12.0] - 2026-12-01

### Added
- `wave-result.sh <feature> <n> wait [--while <statuses>] [--timeout <sec>] [--interval <sec>]`: blocks with no model until the wave's status leaves the listed set (exit 0) or the timeout passes (exit 40, default 540 s).

### Changed
- `build-feature` (Claude Desktop) no longer ends its turn while a wave runs: it blocks on `wave-result.sh … wait` and starts the next wave in the same turn. The app held back the wave session's last note after about nine automated wakes in a row, so the build stopped after a wave until the user sent a message.
- `create-task-issues` no longer hands the build to the `Stop` hook (`handed_off` true): it ends by asking the user to type `/clear`, then `/workez:build-feature <feature>`. The build then starts in a fresh context instead of the plan and design session, whose history (about 290k tokens on a real feature) every orchestrator turn re-read, and from a typed command, so the app lets it open the wave sessions.

## [0.11.0] - 2026-11-30

### Added
- `github-ops` operation `create-followup-issue <title> --body-file <path> [pr]` (label `follow-up`; an open issue with the same title gets the body as a comment). With the local tracker, `local-ops.sh` writes it to `.claude/workflow/follow-ups.md`.
- `gh-watch.sh --hold <sec>` (default 900, `0` turns it off): while a check of an OPEN PR is pending (a CI reviewer may still be posting), its FEEDBACK and CHECKS lines are held back until no check is pending or the oldest new feedback item is that old. One review's findings then reach `run-wave` step 4 together, in one fix round. CONFLICT lines are never held.
- `wave-result.sh` task key `extra_rounds`: fix rounds the user granted beyond the 2 of `run-wave` step 4.

### Changed
- With `auto_merge.task_prs`, `run-wave` holds a `READY` task PR until every open PR of the wave is ready or left to the user, then merges them in task order. Before, the first ready PR merged at once, and a later fix round of the other PR failed the `worktree.sh check` preflight because its branch was behind the integration branch.
- `run-wave` step 4 rates each `fix` item blocker or major. A `minor` item never uses a fix round: it is noted and goes to one follow-up issue per PR, so a PR with only minor findings merges without a fix round. When the 2 fix rounds are used up, the user picks with `AskUserQuestion`: one more fix round, merge with the open items in the follow-up issue (not while a check is red), or fix by hand.
- Fewer CI review rounds on a task PR after the local review. `code-reviewer` rates any defect a user can see or feel (a visual flash, an accessibility error, lost input, a wrong message) at least major, so `review-task` fixes it before the PR instead of listing it as a minor. `write-plan` requires a test file in a task's **Files** for every non-test file whose behaviour changes and a **Tests** case for every behaviour its **Covers** asks for, with a new fifth `## Checks` part `### Task tests`; `create-task-issues` shows a missing test file as a gap on the approval screen. The task PR's `## Workflow details` gets a `### Scope` part (the task's Files and the local review's `wontfix` decisions). `run-wave` step 4 triages an item that restates one already answered `wontfix` as `repeat`: handled with no fix round, no reply and no note.
- `templates/github-workflows/claude-review.yml`: the prompt reads the PR's `### Scope`, does not re-raise items already decided or answered in a `<!-- workflow-reply -->` comment, and on a re-review looks only at `git diff <last Reviewed commit> <head>`; it ends each review with `Reviewed commit: <sha>`. The checkout fetches full history (`fetch-depth: 0`). Projects that copied the template keep the old prompt until they copy it again.

### Fixed
- `build-task`'s PR watch sent review feedback and failed checks to `build-feature` step 4b, which moved to `run-wave` step 4 in 0.10.0. It now runs `run-wave` step 4 and records handled ids, fix rounds and a blocked PR in its own `state.json` instead of `wave-<n>.json`.

## [0.10.0] - 2026-11-30

### Added
- Wave sessions. In Claude Desktop `build-feature` runs each wave in its own new session (new skill `run-wave`: lanes, task PRs, the wait for merge, step 4b fixes) and `verify-feature` in another, instead of one long session whose history every wave re-read. The main session (`<feature> · orchestrator`) only orchestrates: it starts `<feature> · wave <n>` through `scripts/handoff.sh` (writes `handoff.md`), is woken when the wave ends, reads `scripts/wave-result.sh`'s `wave-<n>.json`, archives the finished session and starts the next one. Without the Desktop session tools everything runs in the main session as before.

### Changed
- `claim-feature.sh` writes an `orchestrator` file for the session that runs `build-feature`; other sessions of the feature are still recorded in `sessions.tsv` but no longer take the `owner`, and `wave-result.sh` / `handoff.sh` commands attribute the feature. Per-task wave state (`tasks`, `settled`, `loop_id`) moves from `state.json` to `wave-<n>.json` in session mode.

## [0.9.0] - 2026-11-27

### Added
- Token usage report. `scripts/token-usage.sh <feature> [--md|--json] [--out <file>]` adds up the input, output, cache write and cache read tokens and the API-list-price cost of a feature or `build-task` from the session transcripts and their subagents, per phase, agent and model (no model, pure shell and jq). The `claim-feature.sh` hook now also records `.claude/workflow/<feature>/sessions.tsv` (session, phase, transcript path) so each session's tokens are attributed to the feature and phase it was working on. `verify-feature` step 9 and `build-task` step 9 run it before `cleanup-feature.sh`, put the report in the existing closing comment and keep it in `.claude/token-usage/<feature>.md` (git-ignored by `setup-project.sh`, checked by `doctor.sh`, never committed or pushed). With `--out` the script prints only the `**Total:**` line, and the new `--append <file>` adds the saved report to the closing comment file, so the model running the workflow never reads or re-types the report (fewer output tokens). `status.sh` shows a `tokens:` line. Optional `pricing` key in `workflow.json` overrides or adds model prices; `WF_CLAUDE_PROJECTS` overrides the transcripts folder used by the owner fallback.

## [0.8.0] - 2026-11-23

### Added
- `tools/release.sh notes X.Y.Z` prints a version's `CHANGELOG.md` section, for the GitHub Release notes; the release steps (README and the script's output) end with `gh release create`.

### Changed
- With `auto_merge.task_prs` on, `build-feature` no longer creates the 10-minute PR watch cron. It runs `gh-watch.sh <Branch>:<Issue> --until-settled` in the background for each task PR (one pair; options `--handled`, `--settled`, `--interval`, `--timeout`, `--grace`; polls every 30 s with no model; exit 10 merged or closed, 20 feedback, checks or conflict, 30 ready, 40 timeout, 2 after three gh errors; a PR without checks is ready after a 60 s grace) and merges each PR as soon as it is ready. Without auto-merge the cron stays.

### Removed
- `lane_runner` (shipped in 0.7.0): every lane runs as a subagent again. A `workflow.json` that still sets it keeps working: the key is ignored and `doctor` warns about it. `scripts/lane-result.sh`, the `LANE` lines of `build-position.sh` and the `claim-feature.sh` exception for `run-lane` are gone; `run-lane` stays as the shared lane instructions of the lane subagents.

## [0.7.0] - 2026-11-23

### Added
- Optional `lane_runner` in `workflow.json` (`session` or `agent`; missing means `agent`, today's behaviour; the template sets `session`). With `session`, `build-feature` starts one Claude desktop sub session per task of a wave through the app's `start_session` tool, and each runs the new internal `workez:run-lane` skill (implementer, review loop, UI check, own PR, own watch, auto-merge, `notes.md` lines), then writes its result to `.claude/workflow/<feature>/lane-<task>.json` with the new `scripts/lane-result.sh` and ends. The main session runs no wave cron: the app wakes it when a sub session ends a turn, and it starts the next wave itself. Without the session tool, or when the app refuses a start, that task falls back to a subagent lane. `build-position.sh` reads `LANE` lines (from `lane-result.sh states`), so a task with a live lane is never started twice and a blocked or failed lane blocks the build. `doctor.sh` checks `lane_runner`, and the doctor skill warns when it is `session` and the session tool is missing. See "Lane runner" in `WORKFLOW.md`.
- Opt-in `auto_merge` in `workflow.json` (`task_prs`, `false` by default; `method`, only `merge`). With `task_prs` on, the build watch merges each ready task PR into the feature's integration branch with a merge commit; the final PR and `build-task` PRs are never auto-merged. `scripts/merge-task-pr.sh <feature> <task-id> --sha <sha> [--pr <n>] [--dry-run]` does the merge and refuses unless every guard holds (feature task only, integration branch target, local review PASS and UI check, head unchanged, mergeable, every check green); on the local tracker it merges with `--no-ff` in a throwaway worktree and pushes the integration branch when there is a remote. It appends an `auto-merged` line to the feature's `notes.md`. `gh-watch.sh --ready` prints `READY` lines for a PR with no new feedback, no failed or pending check and no conflict (exit 30 when only READY lines are new). `build-feature` step 4 merges ready task PRs when it is on, and `doctor.sh` reports it.
- `scripts/note.sh` and the per-feature `notes.md` (`.claude/workflow/<feature>/`, git-ignored): one line per decision point (review blocker and major findings and their fix, wontfix, flaky or infra checks, conflicts, used-up fix budget, UI check FAIL, blocked tasks, spec deviations, verify FAIL, UNVERIFIED and major findings), never routine passes.
- A short `## Notable issues` section (at most 8 bullets, condensed from `notes.md`) in the final PR (`build-feature` step 5, refreshed by `verify-feature`) and in `build-task` PRs.
- Structure standard: `workez:project-context` also finds where code goes (folders, layers, import boundaries) in `CLAUDE.md`, `AGENTS.md` at any depth and `ARCHITECTURE*`, and accepts a task description. A missing structure standard returns the warning `No structure rules found for <area>; placement cannot be checked` instead of a question.
- Plans (`write-plan`, `build-task`) have a `## Standards` section and a required task field `Placement`; `create-task-issues` and the `build-task` approval show them. `code-reviewer` runs a structure checklist on every review (reuse, layer boundaries, `as`/`any`, duplication) and the `implementer` follows `Placement`.
- README section "Turn hard rules into lint rules or tests", with `tests/test-structure-rules.sh` and fixtures.
- Optional `task_limits.skip_tests_docs` (default `true`) and `task_limits.tests_docs` in `workflow.json`: tests and docs that come with the change no longer count toward `max_files` in `check-task.sh` (their lines still count toward `max_lines`).
- `scripts/worktree.sh`: the one way the workflow makes a task worktree. `create <branch> [--from <start>]` fetches the start branch (the base by default), cuts from `<remote>/<start>` and runs a preflight (`git merge-base --is-ancestor <remote>/<start> HEAD`); a failing preflight names the base, the HEAD and how many commits are missing, and never resets (a fresh worktree is removed, an existing one must be recreated). `check` runs the preflight alone; `base` prints the base branch.
- `doctor.sh` checks the base branch the plugin really uses: plans whose PR target is not `branches.base` (standalone tasks) or is a protected branch, task worktrees not cut from their PR target, and (online) a remote default branch that differs from `branches.base`.

### Changed
- `build-feature` steps 3 and 4 start and follow sub sessions when `lane_runner` is `session`; the lane instructions moved from `build-feature` step 3 to `run-lane`. `claim-feature.sh` ignores `workez:run-lane`, so a sub session never owns the feature. `build-task` always uses a subagent lane and points at `run-lane` for the lane steps.
- `append-pr-section` (`github-ops` and `local-ops.sh`) replaces an existing section in place instead of moving it to the end of the body.
- The final PR body has a `## Tasks` heading over the task PR table.
- One resolver for the base branch, `wf_base` in `lib/config.sh` (`branches.base`, else the remote's default branch), used by every script and hook; the skills and the implementer read it from `worktree.sh base` and make worktrees only through `worktree.sh create`, so a project whose base is `dev` never gets a worktree cut from `main`.
- `check-task.sh` reads the task's **Files** as one line or a bullet list under it, with or without backticks; stray backticks, quotes, trailing commas and notes like `(new)` are dropped.
- `check-task.sh` finds moves with `git diff -M` on the whole work, staged or not, so a moved file counts once and only its new path needs to be in **Files**.
- Every `check-task.sh` failure names the plan line or path at fault, the rule it broke and a correct example.

### Fixed
- `tools/release.sh` changes only the `"version"` line of `plugin.json` instead of reformatting the whole file with `jq`, and prints the release steps through `dev` and `main`.
- `lib/config.sh` resolves symlinks in the project and repository paths (`pwd -P`), so a project reached through a symlink (macOS `/var` → `/private/var`) no longer gets a wrong project prefix; `format-on-edit.sh` resolves the edited file's path the same way.
- `local-ops.sh create-pr` exits 0 on success when it has no merge request link to print (no remote, or not GitLab).

## [0.6.0] - 2026-11-11

### Added
- Local tracker: `"tracker": "local"` in `workflow.json` runs every phase without `gh` or GitHub, for projects on GitLab, another host, or with no remote. Features are tracked in `.claude/workflow/`, task PRs become merge request files the user opens (with a GitLab "new merge request" link), and merges are read from git. New `scripts/local-ops.sh` (the `github-ops` operations without `gh`) and `scripts/mark-merged.sh` (marks a squash-merged or closed merge request). See "Local tracker" in `WORKFLOW.md`.
- Optional top-level `remote` in `workflow.json` (else `github.remote`); `""` means no remote with the local tracker.
- `/workez:setup` suggests the tracker from `gh` and the remotes, and asks for the base branch with `dev` as the default, offering the repository's default branch when `dev` does not exist.

### Changed
- `doctor.sh` needs `gh` and `github.*` only with the GitHub tracker, and fails when the local tracker's `naming` still uses `{feature_issue}` or `{task_issue}`.
- `setup-project.sh` writes `gh` permission rules only with the GitHub tracker, and `git fetch`/`git push` rules only when there is a remote.

## [0.5.0] - 2026-11-10

### Added
- Optional `task_limits.exclude` in `workflow.json`: globs of files that `check-task.sh` leaves out of the `max_lines` and `max_files` counts. When absent, common lock files (`package-lock.json`, `yarn.lock`, `pnpm-lock.yaml`, `Cargo.lock`, `go.sum`, `Package.resolved` ...), snapshots (`*.snap`) and `*.svg` are left out; `[]` counts every file as before.

### Changed
- `check-task.sh` counts changed lines without whitespace-only changes, counts only the edits of a renamed or moved file, and no longer counts the lines of a deleted file (it still counts toward `max_files`).

## [0.4.0] - 2026-11-04

### Added
- Features run in parallel Claude sessions in one project. The `claim-feature.sh` hook records which session owns a feature (`.claude/workflow/<feature>/owner`), `dev-servers.sh start <lane> <path> <feature>` gives each feature its own port slot and state folder, and `build-lock.sh` replaces the one-build-per-project rule with one build per session.

### Fixed
- `next-phase.sh` no longer hands one session's feature to another session that happens to stop first; that feature used to be marked handed off and then never started.
- `next-phase.sh` now hands off a phase that finishes inside a turn the hook itself started (`stop_hook_active`), so `write-plan` goes on to `create-task-issues` without a nudge.
- `block-forbidden-command.sh` no longer blocks pushing a feature branch while the checkout is on a protected branch, which stopped `build-feature` before wave 0; merging on a protected branch is still blocked.

## [0.3.0] - 2026-11-03

### Added

- The build watches (`build-feature`, `build-task`) now see failed CI checks and merge conflicts on an open task PR. A failed check goes through the same triage and fix rounds as review feedback, with its CI log; a conflict is reported to you, never resolved by the workflow. `gh-watch.sh` prints `CHECKS` and `CONFLICT` lines, and `github-ops` has a `get-pr-checks` operation.
- `setup-project.sh` allows `gh api repos/<repo>/actions/jobs/*`, to read a failed job's log. Rerun it in projects already set up.
- A `notify` key turns the notifications off: `false` in `workflow.json` for everyone, or in the new, gitignored `.claude/workflow.local.json` for yourself (it wins). `workflow.local.json` holds only personal keys; `doctor.sh` warns about any other and about the file being committed. The `WF_NOTIFY` env var (`on`/`off`) wins over both, for every project. Rerun `setup-project.sh` to gitignore `workflow.local.json`.

### Fixed

- Notifications come only from sessions that ran a workez skill, so other Claude sessions in the same project stay quiet, and at most one per session every 15 seconds (`WF_NOTIFY_COOLDOWN`), so one wait that fires two events notifies once.

## [0.2.0] - 2026-11-03

### Added

- `build-task` skill: build one small, standalone change without the feature phases. It approves a one-task plan, opens a task issue (or reuses `#<n>`), runs the task pipeline with the full test suite, and opens one PR straight to the base branch.
- `scripts/status.sh`: run from a shell, without Claude, to see every feature's phase and status, who acts next and what to do, its tasks and its recorded PR states, features waiting on you first (`--short`: one line each). Read-only; reads only the local state files.
- README: a table of contents, a Notifications section, and demo GIFs for `status.sh` and the notifications.
- `github-ops` operations `get-issue` and `create-task-issue`; `swap-label` accepts `-` for no label to remove.
- A macOS notification when Claude waits for a permission, an answer or a plan approval.

### Fixed

- The "finished" notification no longer fires on phase hand-offs while Claude keeps working.
- `check-task.sh` compares with `<remote>/<base>` when the local copy is behind it, so other commits never count toward the task's size and files.

## [0.1.0] - 2026-11-02

First release of workez: a Claude Code plugin that takes a feature from intent to merged pull requests, with GitHub issues, review and verification along the way.

### Added

- The feature workflow in four phases (plan, design, build, verify), with an approval gate between them: skills `plan-feature`, `design-feature`, `write-plan`, `create-task-issues`, `build-feature`, `verify-feature`, `review-task`, `create-task-pr`, `write-intent`, `write-spec` and `project-context`.
- Agents `github-ops`, `implementer`, `code-reviewer`, `spec-reviewer`, `ui-verifier` and `e2e-verifier`.
- Two build lanes that run tasks in parallel worktrees, each with its own Playwright server (`playwright-a`, `playwright-b`).
- Hooks: guards against forbidden commands and pushes to protected branches, format on edit, the phase hand-off, Conventional Commits checks, and a macOS notification when Claude finishes.
- `setup` skill to configure a project (`.claude/workflow.json`, permissions, `.gitignore`) and `doctor` skill to check tools, configuration and GitHub access.
- Project configuration in `.claude/workflow.json`: naming, Conventional Commits rules (`conventions`) and commit trailers (`commit_trailers`); see `templates/workflow.example.json`.

[Unreleased]: https://github.com/trihuynh-agilityio/workez/compare/v0.12.0...HEAD
[0.12.0]: https://github.com/trihuynh-agilityio/workez/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/trihuynh-agilityio/workez/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/trihuynh-agilityio/workez/compare/v0.9.0...v0.10.0
[0.9.0]: https://github.com/trihuynh-agilityio/workez/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/trihuynh-agilityio/workez/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/trihuynh-agilityio/workez/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/trihuynh-agilityio/workez/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/trihuynh-agilityio/workez/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/trihuynh-agilityio/workez/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/trihuynh-agilityio/workez/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/trihuynh-agilityio/workez/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/trihuynh-agilityio/workez/releases/tag/v0.1.0
