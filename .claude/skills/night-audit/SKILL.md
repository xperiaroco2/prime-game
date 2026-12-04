---
name: night-audit
description: One read-only audit lens a night for prime-game (docs drift, decisions vs docs, coverage, flaky tests, dead code, lessons from the week's decisions, by weekday), every finding re-checked by a skeptic before it becomes an issue, and a summary on the "Night jobs" issue. Started each night by the Desktop scheduled task `night-audit` (23:30 local), or by hand when the engineer says "night audit" or runs /night-audit with a lens (a missed night, a lens on its own).
argument-hint: "[docs-drift | decisions | coverage | flaky | dead-code | lessons]"
allowed-tools:
  - Bash(tools/run.sh *)
  - PowerShell(tools\run.cmd *)
  - Bash(git fetch origin)
  - PowerShell(git fetch origin)
  - Bash(git switch --detach origin/main)
  - PowerShell(git switch --detach origin/main)
  - Bash(git status*)
  - PowerShell(git status*)
  - Bash(git rev-parse *)
  - PowerShell(git rev-parse *)
  - Bash(git worktree list*)
  - PowerShell(git worktree list*)
  - Bash(git log *)
  - PowerShell(git log *)
  - Bash(git show *)
  - PowerShell(git show *)
  - Bash(gh issue list *)
  - PowerShell(gh issue list *)
  - Bash(gh issue view *)
  - PowerShell(gh issue view *)
  - Bash(gh issue create *)
  - PowerShell(gh issue create *)
  - Bash(gh issue comment *)
  - PowerShell(gh issue comment *)
  - Bash(gh pr list *)
  - PowerShell(gh pr list *)
  - Bash(gh pr view *)
  - PowerShell(gh pr view *)
  - Bash(gh run list *)
  - PowerShell(gh run list *)
  - Bash(gh run view *)
  - PowerShell(gh run view *)
---

# Night audit (docs/AGENT_WORKFLOW.md §15)

Unattended: nobody answers at night, so never ask in chat and never wait for a reply. Lens: $ARGUMENTS (empty: by
weekday below). Work in English. Root `CLAUDE.md` applies in full.

## Bounds (state them in the summary)
- **One lens** a run. **At most 2 agents**: you (the auditor) and one `night-skeptic` subagent.
  **About 100 tool calls** together: you about 70, the skeptic about 30. About $10 list a night.
- **Read-only on the repo:** never Edit or Write a tracked file, never commit, push, open a PR, run `publish` or
  `start`, and never close, reopen or edit an issue. The only writes: `gh issue create` (confirmed findings, at most
  5 a night) and `gh issue comment` on the "Night jobs" issue. Issue bodies go in the gitignored `tests/scratch/`
  of your worktree (`tests/scratch/night-audit/`), nowhere else.
- **Out of budget** (about 70 of your calls used): stop collecting; re-check the strongest 8 candidates at most; the
  rest go in the summary as "not re-checked", never as issues.
- Lenses beyond docs drift are the first thing to drop: the engineer drops them by setting every weekday below to
  `docs-drift`.

## Scheduled
The Desktop scheduled task `night-audit` (daily at 23:30 local) starts a session that follows the steps below itself,
with the subagent of step 4. It starts in acceptEdits: a tool call outside this skill's `allowed-tools` stops on a
permission card nobody answers at night, so stay inside the steps and tools here (the audit edits no tracked file).
By hand, the same steps in a session started in a detached worktree at `origin/main`.

## Steps
1. **Where you are.** Find the Night jobs issue first: `gh issue list --state open --search "\"Night jobs\"
   in:title" --json number,title`, the one titled exactly "Night jobs" (none: create it as in step 6 when you first
   need it). `git rev-parse --git-dir` and `git rev-parse --git-common-dir` must differ (a linked worktree).
   If they are equal, or `git status --porcelain` shows changes, comment
   "night-audit skipped: not in a clean worktree of its own" on the Night jobs issue and stop. Otherwise
   `git fetch origin` and `git switch --detach origin/main`: you audit what is on `main`.
2. **The lens.** An argument names it; else the local weekday: Monday, Thursday `docs-drift`; Saturday `decisions`;
   Tuesday `coverage`; Wednesday `flaky`; Friday `dead-code`; Sunday `lessons`. If today's summary comment
   ("night-audit <lens>, <today's date>") is already on the Night jobs issue (a catch-up run after a missed one), stop.
3. **Candidates.** Follow the lens below. Each candidate: one claim, the file and line, and the evidence (what the
   doc or code says, and the command or file that shows otherwise). Mechanical evidence first (a missing path, an
   empty search); judgement second. Skip anything an open or closed issue already reports: `gh issue list --state
   all --search "<file or name> in:body"`.
4. **Skeptic.** One subagent of type `night-skeptic` (read-only by its frontmatter; it may run `git log/show`,
   `gh run list/view`, `gh issue list/view` and `gh pr list/view`, also in the art repo), all candidates numbered in one prompt with the lens, the
   origin/main sha and "about 30 tool calls". Paste the evidence verbatim into each candidate (the command and its
   output lines), so a log the skeptic cannot fetch again is still judged. It answers CONFIRMED, REFUTED or UNSURE
   per candidate. Only CONFIRMED becomes an issue; UNSURE and REFUTED go in the summary.
5. **Issues.** One per confirmed finding, `gh issue create --title "<area>: <lens>: <what>" --label area:<x>
   --body-file tests/scratch/night-audit/<k>.md` (docs drift, decisions: add `--label documentation`). The area is the
   owner of the path to fix: `core/` core, `server/` server, `net/` net, `client/` client, `voice/` voice, `content/`
   `docs/GDD.md` `docs/design/` content, `levels/` level, and `tools/ .github/ .claude/ CLAUDE.md
   docs/AGENT_WORKFLOW.md` tooling; `tests/<x>/` and an `ARCHITECTURE.md` section take the area of the code they
   cover. Body: `## Finding` (one sentence), `## Evidence` (file:line, commands and their output), `## Suggested fix`
   (one or two sentences; a content-area path says "on the engineer's word": content changes only on it), the
   skeptic's verdict line, and last
   `Found by: night-audit <lens> (<date>, origin/main <short sha>)`.
   The `lessons` lens instead: title `lesson: <what>`, `--label lesson` (a repeat adds `--label repeat` and the title
   `lesson repeat: <class>`) and the area of the fix, the body the sections of `.github/ISSUE_TEMPLATE/lesson.md`,
   then the verdict and `Found by:` lines.
6. **Summary** on the Night jobs issue (`gh issue comment <n> --body-file ...`); if no issue has that exact title,
   create it once with `--label area:tooling` and the body the nightly workflow uses. First line
   `night-audit <lens>, <date>, origin/main <short sha>`, then: candidates, confirmed (issue links), refuted,
   unsure and not re-checked (one line each), inputs that were missing, tool calls used by you and the skeptic.

## Lenses
Not findings in any lens: history (git, an ADR's Context and Alternatives; only the `lessons` lens reads the week's
history, as its subject), items marked as later or open (`[M0]`, "later", open questions, 👤 steps), style, and
`addons/`.

**docs-drift** (first; the default). Docs that say something the code or the repo no longer does. Start from what
changed: `git log --since=7.days --name-only --format= origin/main`, then the docs that name those files, commands
or classes: root and nested `CLAUDE.md`, `.claude/rules/`, `.claude/skills/`, `.claude/agents/`,
`docs/AGENT_WORKFLOW.md`, `docs/ARCHITECTURE.md`, `docs/ROADMAP.md`. Checks: a path in backticks that does not exist;
a runner command or flag missing from `tools/run.sh <command> --help`; a class, function, signal or constant the
code no longer has (Grep); a number (timeout, port, budget, count) that differs from the code's constant; a link
to a missing file; a "Tests" line naming a test that does not exist.

**decisions.** An engineer's answer of the last 7 days that changes a documented flow, rule or number while an ADR,
a doc, a skill or a `CLAUDE.md` on `main` still says the old thing. List the answers (`<date>`:
7 days ago). The list cuts silently at `--limit` and at each issue's first 100 comments: on `issues: 100` or a
timeout, split the week by `updated:<from>..<to>` ranges; on each `refetch #<n>`, run the same comment filter on
`gh issue view <n> --json comments`, which returns them all:
```bash
gh issue list --state all --search "\"The engineer's answer\" in:comments updated:>=<date>" --limit 100 \
  --json number,comments --jq '"issues: \(length)", (.[] | select(.comments | length >= 100) | "refetch #\(.number)"),
  (.[].comments[] | select(.createdAt >= "<date>") | select(.body | split("\n")[0] | test("engineer.s answer"; "i"))
  | .url + " " + (.body[0:300] | gsub("\n"; " ")))'
```
Skip a choice inside one task (an option, an approval, a scene); read the others whole. Each: grep `docs/`,
`.claude/` and the `CLAUDE.md` files for the old rule's words; still there, and no open issue or PR carries the change
(the docs task the answer links, or `gh issue list --search "<words> in:body"`): a candidate, with the answer's link
and lines and the doc's file:line.

**coverage.** Behaviour with no test, in files changed in the last 14 days (`git log --since=14.days`): a public
class or method in `core/ server/ net/ client/ voice/` that no test under `tests/` names, a runner command or rule
in `tools/runner/` with no test in `tools/runner/tests/`, a "Tests" line in `ARCHITECTURE.md` that claims more than
the tests do. A finding names the behaviour and the test to add, never a percentage.

**flaky.** Tests or steps that failed and then passed on the same content, last 14 days. Sources: the nightly runs
(`gh run list --workflow nightly.yml --limit 14 --json databaseId,conclusion,createdAt,headSha,url`; for a failed
one, `gh run view <id> --log` lines with `flaky:` or `failed in every run:` from `test --repeat`); CI reruns that
turned green on the same `headSha` (`gh run list --workflow ci.yml --limit 50 --json
databaseId,attempt,conclusion,headSha,url`); and the verify history `tools/out/logs/verify-history.jsonl` of the
main checkout and every worktree (`git worktree list`): one JSON line per `verify` with `start`, `worktree`,
`branch`, `head`, `tree` (only with a clean tree), `status` and `steps` (`name`, `lane`, `status`, `seconds`). A
step FAILED and then passed with the same `tree` is evidence. A missing history file goes in the summary.

**dead-code.** A class, function, signal, constant, scene or resource that nothing references outside its own
file (Grep the name across the repo, without `addons/`), or a runner function with no caller.
Content API classes and anything loaded by name from `.tres`, `.tscn` or a string path are alive when such a
reference exists. A finding shows the definition and the empty search.

**lessons** (`docs/AGENT_WORKFLOW.md` §7.4). The week's decisions against what followed them (`<date>`: 7 days
ago), in both repos: the game's and, with `--repo xperiaroco2/prime-game-art`, the art repo's. Run the `--jq`
commands in the Bash tool (PowerShell 5.1 strips their inner quotes, §2.2). Lessons are filed in the game repo only.
- **Outcomes first** (they are fewer): fix and revert PRs opened since `<date>` (`gh pr list --state all --search
  "created:>=<date> fix in:title" --limit 100 --json number,title,url,body`, again with `revert`); reverts on `main`
  (`git log --since=7.days --oneline --grep "^Revert" origin/main`); his corrections (the `decisions` lens's query,
  answers that reject or correct a result; and issues opened since `<date>` that quote or relay him, `gh issue list
  --state all --search "created:>=<date> \"the engineer\" in:body"`, since most of his corrections arrive that way); reopened issues (`gh issue list --state open --search "updated:>=<date>"
  --limit 200 --json number,title,stateReason --jq '.[] | select(.stateReason == "REOPENED")'`).
- **Back to the decision.** Each outcome names what it fixes (`#n`, `art#n`, its card). That earlier piece is a
  decision if it was merged, called done in a PR or a note, or taken by recommendation: the "Choices taken by
  recommendation" of the "Handover to a fresh director" comments on #507 since `<date>`, and the recommendation,
  "For you" and "Needs the engineer" lines of the week's merged PRs (`gh pr list --state merged --search
  "merged:>=<date>" --limit 200 --json number,title,url,body`). A fix inside the same PR before it was called done
  is no lesson.
- **Candidates:** a decision with a bad outcome (his correction, an escaped defect, a check's false alarm) that no
  `lesson` issue covers (`gh issue list --label lesson --state all --search "<#n or words>"`). Evidence: both links
  and the lines that show the decision and the outcome.
- **Repeats:** the closed lessons (`gh issue list --label lesson --state closed --limit 100 --json
  number,title,body,closedAt`); a candidate of the same "Class", after that lesson closed, is a repeat: its check
  failed. The evidence adds the closed lesson and the PR that closed it.
- **Summary** adds the decisions read, the outcomes traced, and open lessons older than 14 days (`gh issue list
  --label lesson --state open --search "created:<<14 days ago>" --limit 100 --json number,title,createdAt`).
