# GateFly

[![verify](https://github.com/dropflyai/gatefly/actions/workflows/verify.yml/badge.svg)](https://github.com/dropflyai/gatefly/actions/workflows/verify.yml)
[![license: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

**The verification gate for AI-built software. Green must be earned, not
asserted.**

AI coding agents have one reliable failure mode: they believe they're done
when they aren't. "It compiles" becomes "it works," a summary claims tests
passed that never ran, and the gap surfaces two weeks later in production.
GateFly is a drop-in kit that makes that lie mechanically hard to tell:

- **A protocol** (`AGENTS.md`) any agent can follow: plan → build one
  increment → verify end-to-end → gate → repeat. Evidence, not assertions.
- **A gate** (`verify.sh`) that runs every check your repo declares in
  `CHECKS.md` and refuses to pass on nothing: zero checks is a FAIL, an
  empty check body is a FAIL, a malformed check fence is a loud INTEGRITY
  FAIL, a hung check times out loudly instead of bricking your commits.
- **A receipt** (`last_run.json`) binding each run's verdict to a hash of
  the checks and the git state — and an auditor (`audit.sh`) that any
  *independent* verifier runs to catch "passed, then weakened the checks"
  and "passed on old code" without re-trusting the author.
- **Enforcement** that doesn't depend on anyone's discipline: a pre-commit
  hook, a CI workflow, and a documented branch-protection recipe that
  together make "verify before claiming done" non-optional.

One artifact, no dependencies beyond bash + python3 + git, nothing to
subscribe to. It doesn't review your code — it makes sure the checks you
declared actually ran, actually passed, and haven't been quietly gutted.

## Is this for you?

**Built for repos where AI agents write and commit code** — solo builders
running agents, teams whose PRs are increasingly agent-authored, and anyone
who has read a confident summary that turned out to be wrong. That's the
case GateFly is shaped around: the author of the claim and the author of
the code are the same non-human party, and neither gets to grade itself.

You'll get the most out of it if any of these are true:

- An agent can commit in your repo, and you're relying on it to tell you
  the tests passed.
- You review agent work by reading its summary more often than by re-running
  its checks.
- Your repo has real checks but nothing forces them to run before "done."

**You may not need it if** your repo is human-authored with required CI
checks already enforced on a protected branch — you have rungs 2 and 3
already, and GateFly's remaining value is the fail-first discipline, the
receipt/audit pair, and the agent protocol rather than the enforcement
itself. Take the parts you want; it's MIT.

## Quickstart

```bash
git clone https://github.com/dropflyai/gatefly
bash gatefly/install.sh /path/to/your/repo
```

The target must already be a git repository (`git init` first if not) — the
gate wires into git hooks and records git state in its receipts; the
installer refuses politely otherwise.

Then — this is the step that matters — **prove the gate is wired**:

```bash
cd /path/to/your/repo && bash .gatefly/verify.sh
```

It **must fail**. The template `CHECKS.md` fails deliberately, because a
fresh gate that passes has proven nothing. That first red run is your
evidence the gate is live. Now declare one real check (your actual test,
build, or typecheck command) in `.gatefly/CHECKS.md`:

    ```check
    # typecheck
    npx tsc --noEmit
    ```

Re-run `bash .gatefly/verify.sh` and watch it flip to a real green. From
here, the protocol in `.gatefly/AGENTS.md` tells your agent to add a check
for every increment worth re-verifying — the gate grows with the work.

## Requirements

- **bash 3.2+** (stock macOS bash works), **python3**, **git**
- macOS, Linux, or Windows via WSL/Git-Bash. **Native Windows without a
  bash is not supported.**
- CI template is GitHub Actions; on any other CI, port the one line that
  matters: `bash .gatefly/verify.sh`, non-zero exit fails the job.
- `verify.sh` checks these up front and fails with a sentence, not a stack
  trace, if something's missing.

## What's in the kit

| File | What it is |
|---|---|
| `.gatefly/AGENTS.md` | The protocol — portable working instructions for any coding agent |
| `.gatefly/verify.sh` | The gate — runs every `CHECKS.md` check, writes the run receipt |
| `.gatefly/audit.sh` | The verifier's tool — FRESH / STALE / MISSING verdict on the receipt |
| `.gatefly/CHECKS.md` | Your repo's declared checks (installer gives you a fresh template) |
| `.gatefly/PRD_TO_PLAN.md` | Procedure for turning a PRD into a gated increment plan |
| `.gatefly/TASK_LOG.md` | Cross-session task tracker (fallback if your repo has none) |
| `.gatefly/hooks/pre-commit` | Local enforcement — blocks the commit if the gate fails |
| `.gatefly/ci/github-actions-verify.yml` | CI enforcement template |
| `action.yml` | The GitHub Action — `uses: dropflyai/gatefly@v2`, one step |
| `.gatefly/doctor.sh` | Audits the *installation* — is every rung of the ladder actually wired? |
| `.gatefly/trend.sh` | Advisory report — is the check file keeping pace with the repo? |
| `install.sh` | Safe installer — refuses to clobber existing hooks or installs |

## The enforcement ladder

Each rung catches what the one below can miss. Climb all three.

**1. Local hook** (installer wires it): fast feedback, blocks the commit
when the gate fails.

Because git commits the **index**, not your working tree, the hook refuses
to run when the two differ — a pass against files on disk would certify
code that isn't being committed. It tells you so and does **nothing** to
your files: stage everything (`git add -A`), set your WIP aside yourself
(`git stash push --keep-index`), or run it anyway with
`GATEFLY_ALLOW_DIRTY=1`, which says plainly that the result does not
certify the commit. It deliberately does not stash on your behalf —
doing that safely is more machinery than a hook should own, and getting it
wrong loses uncommitted work.

Bypassable with `git commit --no-verify` — that's git itself, not a
GateFly gap. And since the hook lives inside the repo the
agent edits (`.gatefly/hooks/pre-commit`), an agent can also just edit or
delete it — equally easy, equally visible in the diff. The protocol forbids
an agent from self-invoking either bypass; a human can still override, same
as any hook. Neither bypass survives rung 2: CI runs the gate on a checkout
the author doesn't control.

**2. CI**: on GitHub Actions this is one step —

```yaml
- uses: actions/checkout@v4
# install your deps here if your checks need them (npm ci, pip install…)
- uses: dropflyai/gatefly@v2
  with:
    attest: 'true'           # needs id-token + attestations write permissions
    coverage-report: 'true'  # advisory trend in the job summary (wants fetch-depth: 0)
```

`@v2` floats: it follows the latest v2.x so you get fixes without editing
workflows, and it never moves across a major. Pin `@v2.0.0` instead if you
want the reference frozen, or a full commit SHA if your policy requires
immutability.

**On v1:** `@v1` still resolves, frozen at v1.5.0, and **you should move off
it.** v1 reports a check as passing when a multi-line body's first command
failed, and its pre-commit hook can certify code that isn't the code being
committed. Both are fixed in v2.0.0; see the CHANGELOG for the two
one-line migrations.

Now every PR gets an independent run of the gate on a clean checkout the
author doesn't control. The action runs **your** repo's `.gatefly/verify.sh`
— it never downloads or substitutes a gate — uploads the run receipt, and
fails the job when the gate fails. Full inputs/outputs: [`action.yml`](action.yml).
Prefer to own the YAML, or not on GitHub? Copy
`.gatefly/ci/github-actions-verify.yml` to
`.github/workflows/gatefly-verify.yml` instead, or port the one line that
matters to any CI: `bash .gatefly/verify.sh`, non-zero exit fails the job.
If your agents work on long-lived feature branches, trigger on
`branches: ['**']` — otherwise the CI rung only sees main.

**3. Branch protection — including `enforce_admins`.** The workflow alone
blocks nothing; a repo-settings rule makes the check mandatory:

```bash
gh api -X PUT "repos/OWNER/REPO/branches/main/protection" \
  --input - <<'JSON'
{
  "required_status_checks": {"strict": false, "contexts": ["verify"]},
  "enforce_admins": true,
  "required_pull_request_reviews": null,
  "restrictions": null
}
JSON
```

**Do not skip `enforce_admins: true`.** Without it, any repo admin — which
in a solo or agent-driven repo is everyone who matters — can push straight
to main past the gate. We know because the internal predecessor of this kit
shipped with it off, and the bypass got used within a week. If a human
should approve merges too, set `required_pull_request_reviews` instead of
null; for pure agent workflows, `enforce_admins` + the required check is
the floor.

## Wiring it into your agent

The gate and the hook work no matter what wrote the code. The *protocol* only
works if your agent actually reads it — so put `.gatefly/AGENTS.md` on the
path your tool already loads. `AGENTS.md` at the repo root is the
cross-tool convention and the best default; the installer's step 3 offers
exactly that.

| Your tool reads… | Do this |
|---|---|
| `AGENTS.md` (the common convention) | `ln -s .gatefly/AGENTS.md AGENTS.md` — or copy it, and declare the sync check below |
| A tool-specific file (`CLAUDE.md`, a rules file, `CONVENTIONS.md`, …) | Leave it in place and add one pointer line to it (below) |
| Nothing automatic | Paste `.gatefly/AGENTS.md` into the task brief, or tell the agent to read it first |

The pointer line, for an instruction file you already have:

```
Before any build or engineering task, read .gatefly/AGENTS.md and follow it.
Run `bash .gatefly/verify.sh` and get exit 0 before claiming any work is done.
```

If you **copy** rather than symlink `AGENTS.md` to the root, declare a check
so the two copies can't drift apart — this repo gates itself the same way:

    ```check
    # AGENTS.md in sync
    diff -q AGENTS.md .gatefly/AGENTS.md
    ```

What the protocol adds on top of the gate: an agent that follows it plans
increments with their checks written *first*, refuses to self-invoke
`--no-verify` (§4), and promotes each re-runnable check into `CHECKS.md`, so
your gate grows with the work instead of staying at whatever you declared on
day one.

## Is it actually wired? `doctor`

The ladder above only helps if every rung is really connected, and the
failure is silent by nature: a green gate that no hook invokes, no CI
re-runs, and no branch protection requires looks exactly like a working
one. So don't take your own word for it —

```bash
bash .gatefly/doctor.sh
```

It audits the **installation**: are real checks declared (or is the
template placeholder still there), does a pre-commit hook actually run the
gate, does a workflow, does the protected branch require it *with*
`enforce_admins`, is the protocol discoverable to your agent, and is the
last receipt fresh. Every FAIL prints the command that fixes it.

Three verdicts, and the third is the point: **OK** (verified wired),
**FAIL** (verified not wired), and **UNKNOWN** — could not be determined
here, e.g. no network or no `gh` to read branch protection. An UNKNOWN is
never counted as a pass, because a check you couldn't run is not a check
that passed. Exit 0 means "nothing I could check is broken"; doctor is a
diagnostic, not a fourth rung.

## Playing nice with existing hooks (husky, lint-staged, …)

`core.hooksPath` redirects **all** git hook lookups to one directory, so
naively pointing it at `.gatefly/hooks` disables every hook you already
have — and husky's `prepare` script points it back on the next
`npm install`, silently disarming the gate instead. `install.sh` detects
both cases and refuses to wire the hook, printing the chaining line to add
to your existing pre-commit instead:

```bash
bash "$(git rev-parse --show-toplevel)/.gatefly/verify.sh" || exit 1
```

## CHECKS.md rules (all enforced loudly, never silently)

- Zero checks, a missing file, or an empty/comment-only check body = FAIL.
- The file may contain **only** check fences; any stray fence line is an
  INTEGRITY FAIL. If a check's body must contain a literal ` ``` ` (e.g.
  it generates markdown), open the block with four backticks
  (` ````check `) — a longer fence may contain shorter ones. This is what
  keeps a stray fence from silently truncating a check and dropping the
  assertions after it.
- Check bodies run under `bash -e`, so **every** line's failure counts, not
  just the last one. (Pipelines keep normal shell semantics — a body that
  wants `pipefail` sets it itself. `-u` and `pipefail` are deliberately not
  forced: both fail correct checks, and a gate that cries wolf gets bypassed.)
- Every check gets 300 seconds (override: `GATEFLY_CHECK_TIMEOUT=<sec>`).
  A hung check fails loudly by name; it never padlocks your repo.
- `verify.sh` prints each check's full command body in the output, so a
  gutted check is visible in whatever gets pasted as "evidence."

This repo gates itself with these rules — `.gatefly/CHECKS.md` here runs a
selftest suite proving fail-first, truncation refusal, timeout, and the
receipt/audit tamper cycle on every commit and CI run.

## The receipt and the audit — honest boundaries

`verify.sh` writes `.gatefly/last_run.json` binding PASS/FAIL to a SHA-256
of `CHECKS.md`, the git HEAD, and a hash of the uncommitted working-tree
state (tracked diffs by content, untracked files by name). An independent
verifier runs `bash .gatefly/audit.sh`:

- **FRESH** — the recorded PASS matches the current checks, HEAD, and
  uncommitted state.
- **STALE** — checks or code changed after the run, *including* edits that
  were never committed. Don't trust the claim; re-run.
- **MISSING** — nothing proves a run ever happened.

Stated plainly so nobody over-trusts it: **the local receipt is not
cryptographic proof.** An agent with write access can forge it. The audit
catches the *lazy and stale* lies — which are the overwhelmingly common
case — and raises the cost of a deliberate one. The only unforgeable run is
CI on a clean checkout, which is why the enforcement ladder ends there and
not at the receipt.

### ATTESTED — the receipt CI signs

The CI templates close that loop: every push run uploads its
`last_run.json` as a workflow artifact and signs it with GitHub's
build-provenance attestation. That receipt IS cryptographically bound — to
this repo, this workflow, and GitHub's runners — so anyone can verify that
an exact receipt (verdict, `git_head`, `checks_sha256` and all) came from a
real CI run rather than an author's editor:

```bash
gh run download <run-id> -R OWNER/REPO -n gatefly-receipt
gh attestation verify last_run.json -R OWNER/REPO
```

A tampered byte fails verification; a forged receipt has no attestation at
all. Receipts written in CI also record which run produced them (`ci.run_id`
in the JSON), and `audit.sh` prints the exact verify commands when it sees
one. Failed runs attest too — an attested FAIL is honest evidence, not
something to hide. Free for public repos; private repos need a GitHub plan
with attestations (the steps are deletable without touching the gate).

## What GateFly does NOT solve

- **Check quality.** The gate enforces that your declared checks *ran and
  passed*. It cannot force a check to be sensitive to real bugs — a
  green-by-default check proves nothing, and that judgment stays with you
  and the protocol's "verification theater" rule (`AGENTS.md` §3).
- **Coverage growth.** Agents are instructed to promote every re-runnable
  increment check into `CHECKS.md`, but nothing mechanically forces it, and
  nothing here ever will: a coverage floor you can satisfy by adding `true`
  as a check converts a judgment call into a number to game. What GateFly
  does instead is **measure it and put it in front of you**:

  ```bash
  bash .gatefly/trend.sh          # or --markdown for a PR/job summary
  ```

  It reports when `CHECKS.md` last changed and how far the repo has moved
  since — commits, files, and lines **outside** `.gatefly/`, so editing the
  kit never masquerades as growth in the code it guards. Past a threshold
  (`GATEFLY_TREND_LINES`, default 2000; `GATEFLY_TREND_COMMITS`, default
  50) it says so. It always exits 0 and must never be wired in as a check.
  In CI, set `coverage-report: 'true'` on the action to get it in the job
  summary — with `fetch-depth: 0`, since a shallow clone has no history to
  measure and the report says exactly that rather than printing zeros.
- **A rogue author with admin rights and no branch protection.** That's
  what rung 3 is for. Wire it.

## When this tool failed at its own job

In August 2026 GateFly shipped two defects that let it report green on code
it never ran — one in the check runner, one in the commit hook — and its own
13-check gate passed on every release for four weeks. Both were found by
reviewers whose instructions were to break it.

**[Read the incident report](docs/incidents/2026-08-26-our-own-gate-said-green.md).**
`v1` is deliberately frozen at the defective code, so you can reproduce both
failures and watch v2 refuse them, in about ninety seconds:

```bash
bash docs/incidents/repro-2026-08-26.sh v1   # both defects fire
bash docs/incidents/repro-2026-08-26.sh v2   # both are refused
```

It is the most useful thing in this repository. A verification tool that has
never published its own failure is asking for exactly the trust it tells you
not to extend.

## Provenance

GateFly is the public extraction of an internal kit that DropFly's agent
fleet built for itself and ran across three production repos before this
release. You shouldn't take that on faith — this tool's whole thesis is
that you shouldn't — so here is the part you can check yourself: the
hardening fixes in v1.0.0 (fence truncation, per-check timeout) and v1.1.0
(worktree drift) each came from a real bypass found by adversarial review
of that deployment, and every one of those attacks is now a permanent
selftest in this repo's own gate. Clone it and run
`bash .gatefly/verify.sh` — the gate re-proves them on every run, and the
[CI history](https://github.com/dropflyai/gatefly/actions) shows the same
runs on checkouts we don't control. That's worth more than any internal
numbers we could quote at you.

## Versioning

`VERSION` at the repo root; the installer stamps `.gatefly/VERSION` into
your repo and every receipt records `gatefly_version`. To update an
install, re-run `install.sh` with `--force` after backing up your
`CHECKS.md` and `TASK_LOG.md` (they're yours, not the kit's). See
`CHANGELOG.md` for what changed.

## License

MIT © 2026 [DropFly, Inc.](https://dropfly.io)
