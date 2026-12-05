# Working with Claude — the 10-step flow

How to take **one piece of work** (a bug, a feature, a question) from "something is wrong"
to "fixed, tested, live, committed and documented" with Claude Code. It works for any
project and any stack.

Every step has a **gate**: don't move on until it's met. Each step also has a prompt you can
copy. The *italic* lessons come from real incidents — they're why the step exists.

---

## Big work: phases → steps → this flow

Anything bigger than a single fix is split up before any code is written:

1. **Phases.** Each phase delivers something usable on its own, with a clear **exit gate**
   (e.g. *Phase 1: works for 50 users → Phase 2: works for 500 → Phase 3: works for 5,000*).
   Don't start the next phase until the current gate is met.
2. **Steps.** Each phase is broken into numbered steps (*Step 1, Step 2, …*), each small
   enough to finish and verify on its own.
3. **The 10-step flow below** is run for **every step**.
4. **Track it in a plan file** in the repo: each step with checkboxes, its status, and a
   **sign-off line** (*who / date / notes*) when done. Mark steps done only when their gate
   is met, and log every change in a dated change log.

> **Prompt:** "Before any code, break this into phases with exit gates, and each phase into
> numbered steps. Put it in a plan file with checkboxes and sign-off lines."

*Lesson: a project split into numbered steps with sign-offs stayed clear for weeks; the
single-device test that hid a ~50-device limit shows why later phases need their own gates.*

---

## The two rules that apply to every step

### 1. Production must never be harmed
At no step — investigating, building, testing or deploying — may production be damaged,
slowed down, or have its data changed by accident.

- **Investigate with read-only actions only:** reads, `SELECT`s, log reads. No writes, no
  restarts, no config changes "just to check".
- **Test on test data / staging / a test account,** never on real customers' data. If the
  only way to test is in production, say so up front and agree on it first.
- **No destructive commands without a backup and a stated rollback:** deletes, overwrites,
  `reset --hard`, dropping tables, mass updates.
- **Respect the system's protections:** don't hammer APIs, don't trip rate limits or account
  lockouts, don't fire real alerts or messages at real users while testing.
- **Mind load:** a loop, a poll or a migration that is harmless on one record can take
  production down on thousands. Ask "what does this do at full scale?"
- **Every production change can be undone:** a backup or previous version, plus the exact
  rollback steps, written down **before** you change anything.

*Lesson: repeated failed `sudo` attempts locked the admin account out of a live server for 15
minutes. Nothing was broken, but it could have been during an incident.*

### 2. Every piece of work ships with test cases
No fix or feature is done without tests that prove it:
- a test that **fails before** the fix and **passes after** it (the bug can't silently
  return);
- tests for the **edge cases** found in Step 4;
- the **full existing suite** still passing.

If something truly can't be tested automatically (e.g. physical hardware), write down the
**manual test steps** and their expected results instead.

---

## Step 1 — Define the ask with the 5W (+H)

One task per conversation thread. Answer the **5W + H** before anything else:

| | Question | Example |
|---|---|---|
| **What** | What's wrong, or what's wanted? | Battery shows 100% while the device is offline |
| **Why** | Why does it matter? | Users trust a stale number during an outage |
| **Where** | Which screen / endpoint / module / environment? | Home card + details screen, production |
| **When** | When does it happen, and by when is it needed? | After the device drops offline; before rollout |
| **Who** | Who is affected, and who owns or signs off? | All customers; owner signs off |
| **How** | How will we know it's done? | The real state shows, tested on the real device |

> **Prompt:** "Here's the 5W+H: what …, why …, where …, when …, who …, done = …"

If something is unclear, ask Claude to fill the gaps:

> **Prompt:** "Give me the 5W+H for this problem from what you can find, and mark what you're
> unsure of."

**Gate:** all six answered, and Claude can repeat the task back without guessing.

*Lesson: "make it three rows instead of two", without naming the screen, cost a round trip.*

---

## Step 2 — Investigate, read-only

Claude finds the **root cause with evidence**: logs, database, server state, code, configs,
vendor docs. **Nothing is changed.**

> **Prompt:** "Read only — no code, no writes. Find why X happens. Show me the evidence (log
> lines, rows, code lines) and the reason."

**Gate:** a cause backed by evidence, not "probably". If it's a guess, keep investigating.

*Lesson: a confident guess ("the device only supports this for one alarm type") turned out
wrong; reading the firmware and permissions found the real cause.*

---

## Step 3 — Plan, still no code

Claude proposes the fix: options with a **recommendation**, the **files** that change, the
**risks to production**, the **tests** that will prove it, and the **rollback**.

> **Prompt:** "No code yet. Give me the plan: options, your recommendation, which files
> change, what could break in production, which tests you'll write, and how we undo it."

**Gate:** you approve the plan (or pick an option).

---

## Step 4 — "What am I missing?"

Before building, ask Claude to sweep for what you didn't mention.

> **Prompt:** "Before you build: what am I missing? Check other places that show or use the
> same thing, offline/error states, full-scale load, security, other teammates' recent work,
> and anything this could break in production."

**Gate:** the scope is agreed, with each extra item either included or written down for later.

*Lessons: one wrong value was displayed in five places, not one. A test on a single device
hid a limit that would have broken at ~50 devices.*

---

## Step 5 — Pre-flight (repo + environment)

Make sure you're building on the real current state, and that production is protected.

> **Prompt:** "Pre-flight: pull, confirm the working tree is clean, commit anything pending,
> confirm production matches the repo for the files we'll touch, and make a backup of
> anything we'll change."

**Gate:** clean tree on the latest main branch, production = repo for the files in scope,
backup in place.

*Lesson: a pull wiped two days of uncommitted fixes from a laptop; only the copy on the
server saved them.*

---

## Step 6 — Build, with test cases

Small changes in the style of the surrounding code, **plus the test cases**.

> **Prompt:** "Proceed with the plan. Keep changes minimal, and write the test cases: one
> that fails without the fix, and one for each edge case we agreed."

**Gate:** only the planned files changed (`git diff --stat` matches the plan), and the new
tests exist.

---

## Step 7 — Verify locally

> **Prompt:** "Run the linter/analyzer and the full test suite. Show me the results, and
> confirm the new tests fail without the fix."

**Gate:** clean analysis, **all** tests pass (old and new). Any failure is fixed or explained,
never skipped.

---

## Step 8 — Deploy (only committed code, production-safe)

1. **Commit and push first.** Never deploy uncommitted work.
2. **Backup / previous version** ready, with the rollback steps written down.
3. **Database migrations before** the code that uses them; backward-compatible where possible.
4. Deploy with the project's **standard deploy process**, which should validate before it
   changes anything.
5. Prefer **low-traffic times** for risky changes.
6. **Tell the team** what went live, so nobody overwrites it.

> **Prompt:** "Commit and push, then deploy with our standard process. Migrations first,
> backup ready. Show me the output and the rollback steps."

**Gate:** the deploy completes without errors, and production health (logs, error rate, jobs)
is normal right after.

*Lesson: two people deployed from different copies and silently overwrote each other's
changes on the live server.*

---

## Step 9 — Verify live, in the real environment

The real system is the judge, not the claim.

> **Prompt:** "It's deployed. I'll do <the real action>. Watch the logs and tell me what
> happened end to end."

**Gate:** you saw it work for real **and** the logs agree, with no side effects on other
users. If the fix is a **workaround**, label it temporary and record the real fix as a
follow-up.

---

## Step 10 — Close out

> **Prompt:** "Close out: show me git log to prove it's pushed, update the docs and the
> changelog, add it to the work log, move the tracker if it's finished, and list every loose end
> we left."

**Gate:** the commit is on main, nothing is uncommitted, the docs are updated, the work log has
its line, the tracker sits in the right folder (`completed/` only if nothing is open) and the
loose ends are written down.

*Lesson: "I made the commit, I hope it worked" — it hadn't. Check, don't hope.*

---

## Work log and reports

So the evening report or the month's report never means digging through chats and commits.

**Two files:**

| File | Where | What |
|---|---|---|
| `WORK_LOG.md` | root of **each** project | Every task, as it happens, under the day's heading. Local only. |
| `WORK_REPORTS\` folder | next to the projects (e.g. `StudioProjects\WORK_REPORTS\`) | The finished reports for **all** projects: `<YYYY-MM>\<YYYY-MM-DD>.md`, one file per day. |
| `WORK_REPORTS\chat_history\` | inside it | Every chat with Claude: `<YYYY-MM>\<YYYY-MM-DD>.md`, **one file per day**, a `## <project>` section per project. Only what you and Claude wrote. |

**How lines get into `WORK_LOG.md` (automatically):**

1. **Claude writes one line after each task**, because the project's `CLAUDE.md` tells it to
   (rule text below). Format: `- HH:MM [type] what was done — result (commit / files / deploy)`.
   Types: `feature` `fix` `deploy` `check` (read-only look) `server` (change on a server) `docs`
   `support` (customer / team help) `meeting` `pending` (started, not finished).
2. **A git `post-commit` hook adds every commit** by itself, even ones made without Claude:
   `- 14:05 [commit] 2822f8c V:1.2.296 … (auto)`.
3. **Changed but not committed** (yours, by hand, or left uncommitted for days): the script
   `work_log_snapshot.sh` (next to the `WORK_REPORTS` folder) runs every hour 10:00–24:00 from Windows Task
   Scheduler ("Work log snapshot"; when the laptop was off, as soon as it's on). It writes the files
   git sees as changed, under the **day each file was last changed**:
   `- 18:42 [uncommitted] changed, not committed yet: lib/a.dart, docs/b.md (auto)`.
   Never the same line twice; files older than 7 days are skipped. Claude also runs it before a report.
4. **Work with no file at all** (a call, a site visit, a meeting): say "work log mein daal do: …" or
   add the line yourself.

**Chat history (automatic):** in the same hourly run, `chat_history_export.pl` (next to
`work_log_snapshot.sh`) reads Claude Code's saved sessions (`~/.claude/projects/`) and writes each
day's chats into `WORK_REPORTS\chat_history\<YYYY-MM>\<YYYY-MM-DD>.md`: one file per day, a section
per project, only your and Claude's messages (no tool output, thinking or subagents), IST times. It
rewrites the last 3 days each run; `perl chat_history_export.pl 2026-11-01` rebuilds from a date.
Claude Code deletes saved sessions after about 30 days, so these files are the lasting copy. They may
hold passwords typed in chat: local only.

**Making the report:** "aaj ki work report do" / "work report 18 Nov" / "November ki work report".
Claude runs the snapshot, reads every project's `WORK_LOG.md` for those dates (an `[uncommitted]`
line counts as work on that day, and a commit made later doesn't move it) and that day's chat
history (for work that left no file), writes the report into
that day's file in `WORK_REPORTS\<YYYY-MM>\` (format: `Date:-`, the day's work, `In night:-` after about 6 pm, `Team:-` for teammates by name), and shows it.

**Setting it up in a project (5 minutes):**

1. Create `WORK_LOG.md` in the repo root (title, the entry format, then `## YYYY-MM-DD`).
2. Keep it out of git without touching `.gitignore`: add `/WORK_LOG.md` to `.git/info/exclude`.
3. Add the hook as `.git/hooks/post-commit` (Git Bash runs it on Windows too):

   ```sh
   #!/bin/sh
   # Work log: add every commit to WORK_LOG.md under today's date. Never fails the commit.
   root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
   log="$root/WORK_LOG.md"
   [ -f "$log" ] || exit 0
   today=$(date +%F)
   line="- $(date +%H:%M) [commit] $(git log -1 --format='%h %s' 2>/dev/null) (auto)"
   last=$(grep -E '^## [0-9]{4}-[0-9]{2}-[0-9]{2}' "$log" | tail -n 1 | cut -c4-13)
   [ "$last" != "$today" ] && printf '\n## %s\n\n' "$today" >> "$log"
   printf '%s\n' "$line" >> "$log"
   exit 0
   ```

4. Nothing to do for the snapshot: it picks up every `StudioProjects\*\WORK_LOG.md` by itself. (On a
   new laptop: copy `work_log_snapshot.sh` and add the scheduled task again, hourly 10:00–24:00,
   "run as soon as possible after a missed start", action
   `wscript.exe //B //Nologo "<path>\work_log_snapshot_hidden.vbs"`. The `.vbs` starts Git Bash with
   the window hidden: started any other way (even `powershell -WindowStyle Hidden`), a black window
   flashes every hour.)
5. Paste this into the project's `CLAUDE.md`:

   ```markdown
   ## Work log: write down every task
   - After each task that did or found something (feature, fix, deploy, a change on a server, a
     read-only check with a result, docs, an answer the user may report), add one line to
     `WORK_LOG.md` in the repo root, under today's `## YYYY-MM-DD` heading (add it if missing):
     `- HH:MM [type] what was done — result (commit / files / deploy)`. Types: feature fix deploy
     check server docs support meeting pending. Time from `date +%H:%M`. One line, no secrets.
   - Commits are added by the post-commit hook; don't repeat them.
   - WORK_LOG.md is local only (.git/info/exclude): never commit it.
   - Work report: first run `bash <path>/work_log_snapshot.sh`, then read WORK_LOG.md in every
     project folder for those dates ([uncommitted] lines count on their day), write the report
     into <path>/WORK_REPORTS/<YYYY-MM>/<YYYY-MM-DD>.md (one file per day, "Date:- … In night:- … Team:-"), and show it.
   ```

*Lesson: a month's report had to be rebuilt from 40 days of chat history and two git logs; a
one-line-per-task log makes it a two-minute job.*

---

## Trackers: completed / pending / working_on

Every feature or task bigger than a quick fix gets a tracker file: what was asked, the decisions
(who, when), the items with checkboxes, the tests and a dated log. They live in `trackers/` with
three folders, so it's clear at a glance what's done, what's being done and what's left for later:

| Folder | What's in it | Moves out when |
|---|---|---|
| `trackers/working_on/` | Being built or tested now, or waiting on a test / deploy / an answer | All done and checked live → `completed/`; put on hold → `pending/` |
| `trackers/pending/` | Left for later: planned, not started, or parked with items open (and why) | Work starts → `working_on/` |
| `trackers/completed/` | Every item done, deployed and seen working; nothing open | Never: a follow-up gets a new tracker that links back |

- A new tracker starts in `working_on/` (or `pending/` if it's only a plan).
- **Move it the day its state changes**, with `git mv` (keeps history) and a dated log line
  (`- 20 Nov 2026: completed, last item checked live`). Fix links that pointed to it; the file name
  stays the same so a search by name still finds it.
- `completed/` means nothing is open. Leftover "nice to haves" go to a new tracker in `pending/`.
- Don't move a tracker another person or Claude session is writing right now.
- Rules for the folder: `trackers/README.md` in each project.

> **Prompt:** "Trackers dekho: jo poore ho gaye completed mein, jo ruke hain pending mein, baaki
> working_on mein. Har move ki ek line uske log mein."

*Lesson: 20 trackers in two folders with no status made "what's still open?" a half-hour search;
finished and parked work looked the same.*

---

## Starting a new project with Claude

Do these once, before the first feature:

0. ☐ **Rules for every project** live in `C:\Users\<you>\.claude\CLAUDE.md` (language, approvals,
   production safety, work log, trackers, and this whole file imported with
   `@<path>/WORKING_WITH_CLAUDE.md`). Claude reads it in every project, so a new project starts
   with them already on. Keep it short; the project's own `CLAUDE.md` adds the project's details.
1. ☐ **`CLAUDE.md`** in the repo root with the house rules: sync with GitHub before each task,
   commit / push only when asked, versioning and commit title format, the language for replies
   and for docs, the work-log rule (above), and anything that must never be touched.
2. ☐ **`.gitignore`** for secrets before the first commit: `.env*`, keys (`*.jks`, `*.pem`,
   `key.properties`), a private `docs/` folder if it will hold access sheets.
3. ☐ **Access sheet** from the template (`SERVER_ACCESS_AND_SSL_TEMPLATE.md`), filled in, kept out
   of git.
4. ☐ **Work log**: `WORK_LOG.md` + the commit hook (above).
4b. ☐ **Trackers**: `trackers/working_on`, `trackers/pending`, `trackers/completed` and
   `trackers/README.md` (copy it from another project).
5. ☐ **`WORKING_WITH_CLAUDE.md`** copied in (this file) and linked from `CLAUDE.md`.
6. ☐ **Test setup** that can't touch production: a test database / staging copy and how to run the
   full suite in one command.
7. ☐ **Deploy note file** (e.g. `PENDING_DEPLOY.md`) if the project has a server: every change is
   written there as `NOT DEPLOYED`, and becomes `DEPLOYED <date time>` only after checking the
   server (which files, which md5s, what wasn't checked).

---

## Talking with Claude

- **Approvals are per action.** "Commit kro" is a yes for this commit, not the next one. Push and
  deploy need their own yes ("commit push deploy" covers all three).
- **Batches of 4–5.** For step-by-step work, Claude does 4–5 items, reports, and asks **one**
  question to go on. Long lists of questions get half-answered.
- **One tracker per feature** (`trackers/working_on/FEATURE_TRACKER.md`): what was asked, decisions
  with who and when, items with checkboxes, tests, a dated log. A new session (or a teammate) can
  pick it up cold. Finished → `completed/`, parked → `pending/` (see "Trackers").
- **Say what you want back:** "no code, just tell me", "read-only", "how many seconds exactly",
  "explain in Hinglish". It changes how much Claude does.
- **Give the real-world result back** after testing on a device ("door khola, 4 s mein dikha"), so
  the tracker and the log hold the truth, not the estimate.

---

## Several Claude sessions at once

Two chats can work in the same repo (e.g. one on the backend, one on the support portal).

- Before committing, Claude runs `git status` and commits **only the files of its own task**,
  listed by path (`git add path1 path2`), never `git add -A` / `git add .`.
- A file it didn't create (e.g. another session's tracker) is left alone: not edited, not
  committed, not deleted, and mentioned in the reply.
- Before deploying, compare the live server with the package: if the server has a file or a
  change that isn't in the package, **stop** — someone else deployed something.

*Lesson: a second session's tracker appeared mid-work; committing "everything" would have shipped
its half-done portal changes.*

---

## Secrets and access

- Passwords live in **one** access sheet, out of git. Claude reads it to log in to servers but
  never prints a password in a reply, a commit, a doc that goes to git, or a request to an outside
  service.
- Hashed passwords (bcrypt) **can't be shown**, only reset, and only with the account owner's okay.
- Give each person their own login (server user, portal user) instead of sharing one, so access can
  be removed later.
- An access sheet sent to someone goes as a file to that person, not into a group chat or email
  body. If it leaks, change every password in it.

---

## Long sessions and handovers

- Long chats get **summarised** automatically when they fill up; small details can drop out. The
  trackers, the deploy note and the work log are what survive, so keep them current as you go.
- Starting a new chat on old work: "read `<FEATURE>_TRACKER.md` and `WORK_LOG.md`, then tell me
  where we are" before anything else.
- Rules that should hold in every chat go into `CLAUDE.md` (or Claude's memory with "yaad rakhna:
  …"), not just into one conversation.

---

## Before a store release (apps)

- Version and build number bumped and the same everywhere (pubspec / build.gradle / Xcode).
- Release signing: the keystore / certificates present locally and **not** in git.
- iOS: export-encryption answer in App Store Connect (and `ITSAppUsesNonExemptEncryption` in
  `Info.plist`), privacy labels, permission texts for every permission used.
- Android: target SDK at the Play Store's current minimum, data-safety form updated.
- The server side the release needs is **deployed first** and checked (deploy note says DEPLOYED).
- Testing team's sign-off on a real device, written in the tracker.

---

## Ground rules

| Rule | Why |
|---|---|
| **Production is never harmed** — read-only investigation, test data, backups, rollback ready | A fix that breaks production isn't a fix |
| **Big work goes phase by phase, step by step** — each with a gate and a sign-off | Keeps scope clear; nothing gets marked done before it is |
| **Start every task with the 5W + H** | Vague asks cost round trips |
| **Every change ships with test cases** — failing-before / passing-after, plus edge cases | Bugs that aren't tested come back |
| **"Read-only" means nothing changes** — no writes, restarts or deploys | Investigation must be safe |
| **Root cause over workaround** | Workarounds become cleanup debt |
| **The real system is the judge** | Claims can be wrong; real results aren't |
| **Commit right after each verified fix** | Uncommitted work gets wiped |
| **Deploy only committed main, and announce it** | Prevents silent overwrites |
| **Test breadth, not just depth** — think at full scale | One working instance ≠ thousands |
| **Respect protections:** rate limits, lockouts, real users' alerts | Testing must not trip them |
| **Secrets stay in secret storage; never paste them in chat** | Rotate any that were shared |
| **Keep a running TODO of loose ends** | Many threads mean forgotten half-done work |
| **Every task gets a line in `WORK_LOG.md`** — commits by the hook, the rest by Claude | Reports take minutes, not a day of digging |
| **A yes is for one action** — commit, push and deploy each need their own | Nothing ships that wasn't meant to |
| **Commit only your own files, by path** | Parallel sessions don't ship each other's half-done work |
| **"Deployed" only after checking the server** | A deploy note on word alone has been wrong before |
| **Trackers sit in `working_on` / `pending` / `completed`, moved the day their state changes** | Done, doing and later never look the same |

---

## One-screen checklist

0. ☐ Big work? Split into **phases** (exit gates) → **numbered steps**, tracked in a plan file
   with sign-offs
1. ☐ Ask defined with the **5W + H** (what / why / where / when / who / how-done)
2. ☐ Root cause found, read-only, with evidence — production untouched
3. ☐ Plan approved (options, files, production risks, tests, rollback)
4. ☐ "What am I missing?" — scope agreed
5. ☐ Pre-flight: pulled, clean, production = repo, backup made
6. ☐ Built **with test cases** (fails before / passes after, edge cases)
7. ☐ Analyzer + **all** tests pass
8. ☐ Committed + pushed → migrations → standard deploy → team told; rollback ready
9. ☐ Seen working for real, logs agree, no side effects
10. ☐ Push confirmed in git log, docs updated, loose ends listed
11. ☐ Line in `WORK_LOG.md` (what, result, commit / deploy)
12. ☐ Tracker in the right folder: `completed/` if nothing is open, else `working_on/` or `pending/`
