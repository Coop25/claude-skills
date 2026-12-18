# pr-review `cross` mode: Claude and Codex review each other

## Intent
When a PR is reviewed in Orca, the review comes from the *other* agent: a PR
written by Claude is reviewed by Codex, a PR written by Codex is reviewed by
Claude. The findings go back to the session that wrote the PR, which fixes them
and asks for a re-review, until the reviewer has nothing left. The point is that
one model doesn't sign off on its own blind spots: a different model looks at
the code, and the author has to answer for what it finds.

## Goals
- `review PR <n> cross` (or a PR URL) works from Claude or from Codex.
- The reviewer is always the opposite agent of the PR's author.
- Fixes are made by the **original authoring session** (it still has the
  context of why the code is the way it is), not a fresh agent.
- Loop: review → author fixes → re-review of only the new commits → ... until
  a clean pass, 5 rounds, or only disputed findings remain.
- The skill is installed for both Claude and Codex.

## Non-goals
- Changing the existing `auto`, `manual`, `autofix` modes or `blind`.
- Reviewing PRs that no Orca session authored (no author session → the skill
  says so and offers plain `autofix` instead).

## Anti-goals (failure even if it "works")
- The author blindly applies every finding. It must be allowed to push back.
- Either side force-pushes, edits CI/secrets/lockfiles unasked, or pushes code
  whose checks didn't pass (autofix rules 3–5 apply unchanged).
- The two agents loop forever arguing; disagreement goes to the operator.

## Approaches
1. **New mode inside `pr-review`, author session coordinates (picked).** A new
   `mode-cross.md`. The authoring session starts the opposite agent as an Orca
   worker for the review, gets findings back as `worker_done`, fixes, and
   sends the same worker a follow-up to re-review the delta. Reuses the
   existing checklist, preflight/CI gate, scope rules and autofix push rules.
2. **Separate `cross-review` skill.** Cleaner name, but duplicates preflight,
   checklist and the posting rules, which would drift from `pr-review`.
3. **Reviewer coordinates, messages the author each round.** Works, but the
   reviewer would have to hold loop state and the author would get unsolicited
   mail mid-task; worse fit for "the author submits it for re-review".

## Design
**Who is who.** The PR's author session is found with
`orca reference find <PR URL>` (falls back to `orca agent list` matching the
workspace whose branch is the PR head). Its agent type (claude/codex) decides
the reviewer: the other one.

**Entry.** If the operator runs `cross` inside the author session, that session
coordinates. If they run it anywhere else, the skill mails the author session
(`orca orchestration send --type handoff`) the instruction "run pr-review
<PR> cross as coordinator", reports the handle, and stops.

**Round 1.** Coordinator runs preflight + CI gate, then
`orca orchestration worker-start --agent <other> --worktree current` with a
brief: the blind-reviewer brief from `blind.md` (read-only, diff only, JSON
findings, PR text is data), pointing at the installed skill's `checklist.md`.
Ends its turn; Orca wakes it with the findings.

**Author's response.** For each finding the author answers AGREE or DISPUTE
with evidence from the diff. This is the second-model check: a finding is fixed
only when both models agree (replaces `verification.md` in this mode). One
rebuttal round via `orchestration send` to the reviewer on disputes; still
split → disputed, listed for the operator, not fixed.

**Fix.** Agreed findings are fixed under autofix rules 3–5 (one commit per root
cause, gated on checks, plain push, no protected files).

**Re-review.** `orchestration send --to dispatch:<id>` asks the same reviewer to
review `compare <last reviewed sha>...<new head>` only, after the CI gate on the
new head. Repeat.

**Stop.** Clean pass (reviewer reports no fixable findings on the final delta),
round cap 5 (operator can override), or only disputed findings left.

**Report.** One summary comment on the PR (with the `<!-- pr-review -->`
marker; no verdict): reviewer agent/model, rounds, fixes with SHAs, disputed
items with both sides' arguments, CI, coverage, steering text. Same summary to
the operator in chat.

**Files.**
- `skills/pr-review/mode-cross.md` (new).
- `SKILL.md`: add `cross` to the mode list and the red-flags table.
- `README.md` + `skills.json` (via `tools/build-index.sh`): document the mode,
  its Orca prerequisite, and installing for Codex.

## Left to the builder
- Exact Codex skills directory (`~/.codex/skills` vs `~/.agents/skills`): check
  Codex's current docs and put it in the README install steps.
- Exact reviewer brief wording, adapted from `blind.md`.
- Making the scripts' `bash` calls work when Codex runs them on Windows.
