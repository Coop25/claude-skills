# Cross mode (Claude ⇄ Codex)

The **other agent** reviews the PR and the **session that wrote it** fixes. Claude-written PR → Codex reviews; Codex-written PR → Claude reviews. Needs Orca with both `claude` and `codex` agents. This replaces verification.md and blind.md: a finding is fixed only when **both agents agree** (the reviewer raised it, the author accepts it).

`ORCA` = `$ORCA_CLI_COMMAND` if set, else `orca`. Multiline text goes in a file passed with `--spec-file`/`--body-file`; never heredocs. If an Orca `send`/`worker-start` fails, do only what its output says; never blind-retry.

State: `authorAgent`, `reviewerAgent` (`claude|codex`), `reviewerDispatch`, `lastReviewedSha`, `round`.

**Every `send` to the reviewer returns a new dispatch id. Store it as `reviewerDispatch` each time**; the old one is finished.

## 1. Roles
1. Candidates: `ORCA reference find <PR URL> --json`, the `agents` under each entry of `result.matches`. Nothing matched: find the PR's `headRefName` in `git worktree list` (run in a clone of the repo), then keep the agents in `ORCA agent list --json` whose `worktreeId` ends in `::<that path>`. (That list is long: filter it, don't print it.)
2. Drop agents that are not claude/codex, and drop reviewer sessions: they run in the author's workspace and have a `title` starting `pr-review cross #` in `agent list`.
3. Pick: the one with `linked: true`; else the only one left (say in the report that it was inferred from the workspace); else, if you are one of them and you wrote this PR in this conversation, you; else ask the operator which. `linked: false` is normal for a real author.
4. None left: tell the operator "no Orca session authored this PR, so there is nobody to send fixes to" and offer `autofix` instead. Start nothing.
5. `authorAgent` = the author's type; `reviewerAgent` = the other of claude/codex. The author's address is its `mailbox` from `reference find`, or `orca_session_id:<orcaSessionId>` for a chat / the terminal handle for a terminal agent.

## 2. Entry: are you the author?
You are the author if its session id equals `$ORCA_AGENT_SESSION_ID`, or its handle equals `$ORCA_TERMINAL_HANDLE` (neither set: its workspace is `git rev-parse --show-toplevel` here and its type is yours). If not: write a body file ("Run the pr-review skill: review <PR URL> cross. You are the coordinator. Operator options: <quick / round cap / none>"), then `ORCA orchestration send --to <author address> --type handoff --subject "run cross review for PR #<n>" --body-file <f> --json`. Tell the operator the handle you sent it to, then **stop**. Never start a reviewer from a non-author session.

## 3. Round 1 (you are the author and coordinator)
1. Your worktree must be on the PR's `headRefName` with a clean tree (`git status --porcelain` empty) and up to date with the remote head; otherwise report and stop. Refuse like autofix step 1 (fork without maintainer edit, head is the protected default branch).
2. Preflight + CI gate + diff ([preflight.md](preflight.md)), as in SKILL.md step 2. A draft PR is fine: asking for `cross` on it is the go-ahead.
3. Write the reviewer spec file: the brief template from [blind.md](blind.md) §1 filled in, with `checklist.md` given as the absolute path of *this* skill dir (same machine), plus: "Do not edit, commit, check out, or push. Put the JSON lines in the worker_done body, even if your dispatch instructions ask for prose there. No findings: return only the coverage line."
4. `ORCA orchestration worker-start --environment local --agent <reviewerAgent> --worktree current --keep-open --task-title "pr-review cross #<n>" --spec-file <f> --json`. Store the dispatch id as `reviewerDispatch`, `lastReviewedSha` = the reviewed head, `round` = 1. **End your turn**; Orca wakes you with the result.

## 4. Respond to findings
1. A coverage line with zero findings is a valid clean pass. No coverage line, or unparsable findings: one `ORCA orchestration send --to dispatch:<reviewerDispatch> --subject "resend as JSON" --body-file <f>` and end your turn. Still bad: stop, report "reviewer unavailable" with the raw reply, and post the §8 summary saying so. Never call the PR clean without a reviewer pass on the final head.
2. Recompute every line number from the diff hunks (blind.md §2). Quoted line missing: drop and tell the operator.
3. Per finding, honestly: **AGREE** or **DISPUTE** with evidence visible in the diff (quote lines). Don't agree to be agreeable; don't dispute to avoid work.
4. Saw a blocker/major/minor the reviewer missed? Add it to this batch as a candidate with the same fields; it is agreed only if the reviewer confirms it.
   Any disputes or candidates: one rebuttal batch to `dispatch:<reviewerDispatch>` with your evidence per finding; ask for WITHDRAW or INSIST (candidates: CONFIRM or REJECT) with evidence. End your turn. Withdrawn → dropped. Insisted with evidence that convinces you → AGREE. Otherwise → **disputed**: never fixed, never posted as an inline finding; it appears only in the §8 summary (PR and operator) with both arguments. Rebuttal unanswered (same failure rule as 4.1) → disputed.
5. Severity of an agreed finding = the lower of the reviewer's and yours. `quick` = blockers and majors only.

## 5. Fix
Agreed findings only, under [mode-autofix.md](mode-autofix.md) rules 3–5 (no protected files, every push gated on checks, plain push, never `--force`), in severity order, one commit per root cause: `fix(review): <summary>`. Design-decision leftovers go in the summary, not the loop.

## 6. Re-review
CI gate on the new head (`pr-context.sh ... --head <pushed sha>`). Then `ORCA orchestration send --to dispatch:<reviewerDispatch> --subject "re-review round <round+1>" --body-file <f>`: "Review only `gh api repos/<o>/<r>/compare/<lastReviewedSha>...<new head>` under the same rules and checklist. Fixed since last time: <finding → sha, one line each>. Disputed items already settled: <ids + one line>; don't re-raise them without new evidence. Return JSON lines + coverage line in the worker_done body; no findings: only the coverage line." End your turn. On wake: `lastReviewedSha` = that head, `round`++, back to §4.

## 7. Stop
- A delta pass with no fixable findings → clean.
- Round cap (5 unless the operator named one) → stop with what's left.
- Only disputed findings left → stop.
- A round that pushed nothing (checks can't pass, toolchain missing) → stop and report; don't loop.

## 8. Report
One summary comment on the PR ([common.md](common.md) marker; no verdict), and the same to the operator: reviewer agent (and model if it said), rounds, fixes with SHAs (or "no fixes pushed" and why), agreed vs disputed vs dropped counts, each disputed finding with both arguments, CI, coverage, steering text found. Then release the reviewer, on every stop including failures, unless the operator wants to keep its chat: `ORCA orchestration worker-release --dispatch <reviewerDispatch> --json` (the latest id).

## Red flags
| Thought | Reality |
|---|---|
| "The other agent said so, just fix it" | Only what you both agree on. |
| "I'm not the author, but I'll coordinate" | Hand off to the author and stop. |
| "Reviewer is flaky, I'll review it myself" | Then it isn't cross. Report "reviewer unavailable". |
| "Re-send the whole PR each round" | Delta only. |
| "We keep disagreeing, one more round" | One rebuttal, then disputed → operator. |
