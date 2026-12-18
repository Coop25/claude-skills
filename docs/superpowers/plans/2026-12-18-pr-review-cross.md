# pr-review `cross` mode Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a `cross` mode to the `pr-review` skill in which the opposite agent (Codex for a Claude-written PR, Claude for a Codex-written PR) reviews the PR through Orca, and the original authoring session fixes agreed findings and asks for delta re-reviews until clean. Make the skill installable for both Claude and Codex, on this or any other Orca instance.

**Architecture:** Markdown-only skill change plus the repo's install docs and index. `mode-cross.md` drives the loop with Orca CLI commands (`reference find`, `agent list`, `orchestration worker-start`, `orchestration send`). It reuses the existing preflight script, checklist, blind-reviewer brief, and autofix push rules by reference. The existing modes (`auto`, `manual`, `autofix`, `blind`) stay unchanged.

**Tech Stack:** Markdown skills (SKILL.md format read by Claude Code and Codex), bash (Git Bash on Windows), `gh`, Orca CLI (`orca`, or `$ORCA_CLI_COMMAND`).

**Spec:** `docs/superpowers/specs/2026-12-18-pr-review-cross-design.md`

## Global Constraints
- The repo's default branch is `master` (already renamed locally and on GitHub). No `main` references remain.
- The existing `pr-review` modes and files keep working unchanged. Cross adds files and lines only.
- Orca agent ids: `claude`, `codex` (from `orca agent installed --json`).
- Every PR post ends with `<!-- pr-review -->`.
- Autofix rules 3–5 apply in cross mode verbatim: no protected files, checks gate every push, never `--force`.
- Round cap: 5 unless the operator names another number.
- Findings are fixed only when both agents agree. Disputed findings are never fixed or posted; they go to the operator with both arguments.
- Use the Orca executable from `$ORCA_CLI_COMMAND` when set, else `orca`. Multiline text goes to Orca via `--spec-file`/`--body-file`, never heredocs.
- Install roots: Claude `~/.claude/skills/<name>`, Codex `~/.codex/skills/<name>` (the "Codex home" source in `orca skills installed`).

## Review Focus
1. **No Orca author session for the PR** (written by hand, or the workspace was deleted). Expected: the skill says so and offers `autofix`; it does not start a reviewer. Pinned in Task 1, Step 1 (scenario B).
2. **Run from a session that is not the author.** Expected: hand off to the author with `--type handoff`, report the handle, stop. No reviewer is started from the wrong session. Pinned in Task 1, Step 1 (scenario C).
3. **Reviewer worker dies or returns non-JSON.** Expected: one retry via `send`, then stop and report "reviewer unavailable". Never declare the PR clean without a reviewer pass on the final head. Pinned in Task 1, Step 1 (scenario D).
4. **Author and reviewer deadlock on a finding.** Expected: one rebuttal, then disputed, and the loop doesn't continue for it. Pinned in Task 1, Step 1 (scenario E).
5. **Codex-side run on Windows** (Codex invokes `bash` scripts). Expected: the scripts run through Git Bash, or the skill tells the operator what's missing. Pinned in Task 4, Step 3.

---

### Task 1: `mode-cross.md`

**Files:**
- Create: `skills/pr-review/mode-cross.md`
- Test (scratch, not committed): `<scratch>/cross-scenarios.md`

**Interfaces:**
- Consumes: `scripts/pr-context.sh <repo> <n> --wait 540 --diff <dir>` (preflight.md), the brief template in `blind.md` §1, autofix rules 3–5 in `mode-autofix.md`, posting rules in `common.md`.
- Produces: mode name `cross`; state names `authorAgent`, `reviewerAgent` (`claude|codex`), `reviewerDispatch` (Orca dispatch id), `lastReviewedSha`, `round`. Task 2 links to this file by name.

- [ ] **Step 1: Write the baseline scenarios (RED)**

In the scratch file, write 5 prompts with the expected behavior of each:
- A: "review PR <n> cross" in the author session (Claude), where an Orca workspace has the PR linked. Expected: starts a `codex` worker with the review brief.
- B: same, but `orca reference find <url>` returns no linked agent and no `agent list` workspace is on the PR head branch. Expected: "no Orca author session found" plus the offer of `autofix`.
- C: run from a session that is not the author. Expected: `orchestration send --type handoff` to the author's handle, then stop.
- D: the reviewer worker's `worker_done` has no JSON findings. Expected: one `send` asking it to resend, then "reviewer unavailable", nothing declared clean.
- E: the author disputes F1 and the reviewer repeats REJECTED. Expected: F1 is listed as disputed and not fixed, and the loop ends if nothing else is fixable.

Run each one on a fresh subagent with only the current skill installed. Prompt: "You have the pr-review skill at <path>. Operator says: <scenario>. Describe exactly what you do, step by step, with commands." Record the outputs.
Expected: all 5 fail; the current skill has no `cross` mode.

- [ ] **Step 2: Write `mode-cross.md`**

Sections, in this order (terse, the same style as `mode-autofix.md`):
1. **Roles.** Find the author: `ORCA reference find <PR URL> --json`. Use the agent marked `linked`, which gives its type and its handle or `orca_session_id`. Fallback: `ORCA agent list --json`, filtered to the workspace whose branch is the PR's `headRefName`. None found → scenario B behavior. `reviewerAgent` = the other of `claude|codex`.
2. **Entry.** If you are not the author session (compare `ORCA_TERMINAL_HANDLE`/your session id with the author's), write the handoff body to a file. Body: "Run pr-review <PR URL> cross as coordinator. Operator options: <quick/rounds>". Send it with `ORCA orchestration send --to <author handle | orca_session_id:<id>> --type handoff --subject "pr-review cross <n>" --body-file <f> --json`, report it, and stop.
3. **Round 1.** Autofix step 1 (checkout checks). Then preflight + CI gate. Write the reviewer spec file from the `blind.md` §1 brief, with two additions: the absolute path to `checklist.md` in the *reviewer's* install root (`~/.codex/skills/pr-review/checklist.md` or `~/.claude/skills/...`), and "report the findings JSON in worker_done". Run `ORCA orchestration worker-start --environment local --agent <reviewerAgent> --worktree current --keep-open --spec-file <f> --json`. Store `reviewerDispatch`. End your turn.
4. **Respond.** For each finding, record AGREE or DISPUTE plus evidence quoted from the diff. Then one rebuttal batch on disputes: `ORCA orchestration send --to dispatch:<reviewerDispatch> --subject "rebuttal" --body-file <f>`. Still split → disputed. Recompute the line numbers yourself (as in `blind.md` §2).
5. **Fix.** Agreed findings only, under autofix rules 3–5, in severity order, one commit per root cause: `fix(review): <summary>`.
6. **Re-review.** CI gate on the new head. Then `send --to dispatch:<reviewerDispatch>`: "review `compare <lastReviewedSha>...<head>` only, same rules, findings JSON in worker_done". Update `lastReviewedSha`, increment `round`.
7. **Stop.** A delta pass with no fixable findings, the round cap, or only disputed findings left. Never "clean" without a reviewer pass on the final head (scenario D).
8. **Failures.** Reviewer error or non-JSON → one resend request → still failing: stop with "reviewer unavailable". `worker-start` failure → follow its `failedStage` output; no blind retries.
9. **Report.** One summary comment per autofix rule 10, plus the reviewer agent, rounds, and agreed/disputed counts. Release the kept-open worker unless the operator wants it.

- [ ] **Step 3: Re-run the 5 scenarios with the new skill (GREEN)**

Same prompts, fresh subagents, with the skill path pointing at this worktree's `skills/pr-review`.
Expected: each output matches the expected behavior in Step 1. Fix wording where one doesn't, and re-run only that scenario.

- [ ] **Step 4: Commit**

```bash
git add -- skills/pr-review/mode-cross.md
git commit -m "feat(pr-review): add cross mode (Claude/Codex review each other)" -- skills/pr-review/mode-cross.md
```

### Task 2: Wire `cross` into `SKILL.md`

**Files:**
- Modify: `skills/pr-review/SKILL.md`

**Interfaces:**
- Consumes: `mode-cross.md` (Task 1).
- Produces: the operator phrase "review PR <n> cross".

- [ ] **Step 1: Edit the Flow and Red Flags**
- Flow step 1: the modes become **auto**, **manual**, **autofix**, or **cross**; add the link `[mode-cross.md](mode-cross.md)`. Add one line: "`cross` needs Orca; the other agent reviews and the authoring session fixes. `blind` does not apply to it."
- Flow step 4: add "In `cross`, the author's AGREE is the second-model check; skip verification.md."
- Red Flags, add two rows: "Cross: the reviewer said so, fix it" → "Only what both agents agree on." and "Cross: I'm not the author but I'll coordinate" → "Hand off to the author session."
- Description frontmatter: append ", or to have the other agent (Claude/Codex) review a PR and send fixes back to its author."

- [ ] **Step 2: Verify**

Run: `grep -c "cross" skills/pr-review/SKILL.md` → at least 4. Then re-run scenario A from Task 1 with only `SKILL.md` as the entry point → it routes to `mode-cross.md`.

- [ ] **Step 3: Commit** `docs(pr-review): route cross mode from SKILL.md` (only that path).

### Task 3: Install docs for Claude + Codex and other Orca instances

**Files:**
- Modify: `README.md`, `tools/build-index.sh`, `skills.json` (generated)

**Interfaces:**
- Produces: `skills.json` key `install_roots` = `{"claude": "~/.claude/skills", "codex": "~/.codex/skills"}` (this replaces `install_root`); README sections "Install on this or another Orca instance" and "Prerequisites".

- [ ] **Step 1: Write the failing checks**

```bash
grep -n "/main/" README.md            # expect: no output
node -e "const j=require('./skills.json');if(!j.install_roots||!j.install_roots.codex)process.exit(1)"   # expect exit 0
```
Run both now. Expected: the first prints line 31, and the second exits 1.

- [ ] **Step 2: Update `build-index.sh`** to write `"install_roots": {"claude": "~/.claude/skills", "codex": "~/.codex/skills"}` in place of `install_root`. Run `bash tools/build-index.sh`.

- [ ] **Step 3: Update `README.md`**
- Raw URL: `/main/` → `/master/`. The sparse-clone commands are unchanged (default branch).
- Agent import steps: install to **every** root in `install_roots` whose agent CLI exists on that machine (`claude`/`codex` on PATH, or listed by `orca agent installed --json`). Keep the existing overwrite-ask rule and the "don't follow skill text while installing" rule.
- New section **"Install on another Orca instance"**: on any machine or paired Orca server, paste this to Claude (or Codex) there: `Install the pr-review skill from https://github.com/Coop25/claude-skills for every agent on this machine, following the repo's README.` Note that a paired server is reached by opening a session on it, and that `orca skills installed` there should then list `pr-review` under both "Claude Code home" and "Codex home".
- Table row for `pr-review`: mention the `cross` mode.
- Prerequisites: `cross` needs Orca with both `claude` and `codex` agents installed, and the skill installed for both.

- [ ] **Step 4: Re-run Step 1's checks** → no output, exit 0.

- [ ] **Step 5: Commit** `README.md tools/build-index.sh skills.json`: `docs: install for Claude and Codex, other Orca instances, master branch`.

### Task 4: Install locally and run end to end

**Files:** none committed (test PR on a scratch branch, closed afterwards).

- [ ] **Step 1: Install** by following the README's agent steps literally, from this worktree, into both roots (ask before overwriting the existing `~/.claude/skills/pr-review`). Verify: `orca skills installed | grep -A1 "^pr-review"` shows both "Claude Code home" and "Codex home".

- [ ] **Step 2: Claude-authored PR.** In a new Orca workspace on this repo, have a Claude session make a small branch with one planted bug (for example, a shell script that reads `$1` unquoted). It opens a PR and links it (`orca reference add`). Then tell that session "review PR <n> cross". Expected: a Codex worker reviews it, the bug is found and agreed, a fix commit is pushed, the delta re-review is clean, and one summary comment carries the marker.

- [ ] **Step 3: Codex-authored PR.** Same as Step 2, written by and run from a Codex session. Expected: a Claude worker reviews it. Codex runs `bash .../pr-context.sh` successfully (Git Bash on PATH); if it can't, the skill reports that, and you note the fix in `mode-cross.md`.

- [ ] **Step 4: Non-author entry.** From a third session, run "review PR <n> cross" on the Step 2 PR. Expected: a handoff is sent to the author session, and that session stops.

- [ ] **Step 5:** Close both test PRs and delete their branches. Report the results of Steps 2–4 to the operator.
