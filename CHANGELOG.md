# Changelog

All notable changes to GateFly. Versions follow [semver](https://semver.org).
The installed kit records its version in `.gatefly/VERSION`, and every run
receipt (`last_run.json`) carries `gatefly_version` — compare yours against
this file to know if a fix exists that you don't have.

## v2.0.0 — 2026-08-26

**Two ways this gate could report green on code it never ran. Both are
closed. Both were present in v1.0.0.** They were found by an adversarial
three-judge review commissioned against the project's own release, and
neither was caught by the 13 checks the repo gates itself with — a fact
worth more than the fixes.

### BREAKING — a check body's every line now counts

Bodies ran as `bash -c body`, so bash reported only the **last** line's exit
status. `false` followed by `true` was a PASS. This hit GateFly itself: its
`bash-syntax: every shipped script parses` check runs `bash -n` on five
scripts, and only the fifth decided the verdict — a syntax error in
`verify.sh` passed its own gate. Bodies now run under `bash -e`.

*Migration:* a body that relied on continuing past a failing line now fails
at that line. That is the point; split independent assertions into separate
checks, or guard the ones that may legitimately fail (`cmd || true`).

Flags were chosen by measurement: `-o pipefail` turns the everyday
`cmd | head` into exit 141 (SIGPIPE) and `-u` fails a body echoing an
optional variable. Both would fail correct checks, and a gate that cries
wolf teaches people to bypass it, so strictness stops where correctness
stops. Pipelines keep standard shell semantics.

### BREAKING — the hook no longer certifies an index it didn't verify

Git commits the **index**; the hook ran the gate against the **working
tree**. Staging a broken file and fixing it on disk produced a green gate
and a broken commit:

```
echo 'exit 1' > t.sh && git add t.sh   # stage broken
echo 'exit 0' > t.sh                   # fix only on disk
git commit                             # ✓ gate passed — HEAD has exit 1
```

When the working tree and index differ, the hook now **refuses**, names the
files, and offers three deliberate ways forward: stage everything, stash
your WIP yourself, or `GATEFLY_ALLOW_DIRTY=1` to run against the working
tree with the result explicitly labelled as not certifying the commit.

*It does not stash for you, by design.* The first attempt at this fix did,
and destroyed an on-disk edit in testing — the stash was consumed and the
user's fix survived only as a dangling commit. Doing it safely is more
machinery than a hook should own; refusing is the honest failure. The
selftest asserts, byte for byte, that the hook modifies nothing.

*Migration:* commit with everything staged (already the normal agent flow),
or set `GATEFLY_ALLOW_DIRTY=1` knowingly. `AGENTS.md` §4 forbids an agent
from setting it for itself, as with `--no-verify`.

### Checks: 13 → 15

- `every_line` — bite-proven **both** directions: reverting to `bash -c`
  fails it, and over-correcting to `-euo pipefail` fails it too. The second
  assertion exists so nobody later "hardens" this into a false-failure
  machine.
- `staged_only` — the original reproduction refuses; the escape hatch works
  and says what it means; a fully-staged bad commit is blocked and a good
  one passes; and the working tree is byte-identical afterwards. Bite-proven
  against the v1.0.0 hook and against a "helpful" stashing variant.

## v1.5.0 — 2026-08-26

- **`bash .gatefly/trend.sh` — the check-coverage signal, measured instead
  of asserted.** The README has always conceded that nothing forces
  `CHECKS.md` to grow. This makes the concession actionable: the report
  shows when the check file last changed and how far the repo has moved
  since — commits, files, and lines **excluding `.gatefly/`**, so editing
  the kit can never masquerade as growth in the guarded code — and says so
  past a threshold (`GATEFLY_TREND_LINES` default 2000,
  `GATEFLY_TREND_COMMITS` default 50).
  - **It is a report, not a gate, on purpose, and cannot become one:** it
    exits 0 always, its own docs forbid wiring it into `CHECKS.md`, and the
    action step is `|| true`. A coverage floor you can satisfy by adding
    `true` as a check turns a judgment call into a number to game — the
    same green-by-default failure this kit refuses everywhere else.
  - **Shallow clones say UNKNOWN, not zero.** CI checks out at depth 1 by
    default, where there is no history to measure; the report names that
    and prints the `fetch-depth: 0` fix rather than reporting "no churn".
- **Action input `coverage-report`** writes the trend to the GitHub job
  summary, where a reviewer actually sees it. This repo's own workflow now
  uses it (with `fetch-depth: 0`).
- Shipped by `install.sh`; the installer-completeness check covers it.
- **New check (13 total):** the trend selftest — signals when the repo
  outgrows the checks, clears when they catch up, actually reads its
  thresholds, and excludes kit-only churn. All three properties
  bite-proven against deliberately broken copies (never-signal,
  hardcoded thresholds, exclusion removed).

## v1.4.0 — 2026-08-26

- **`bash .gatefly/doctor.sh` — audits the installation, not the code.**
  `verify.sh` answers "did the declared checks pass?"; doctor answers the
  question nobody was asking out loud: "is any of this actually wired?" It
  checks that real checks are declared (not the template placeholder), that
  a pre-commit hook runs the gate, that CI does, that the protected branch
  requires it *with* `enforce_admins`, that the protocol is discoverable to
  an agent, and that the last receipt is fresh — printing the fixing
  command for every FAIL. Shipped by `install.sh` and suggested as step 5
  of a fresh install.
  - **Three verdicts, and UNKNOWN is never a pass.** Branch protection
    can't be read without a GitHub remote and `gh`; that reports UNKNOWN,
    is counted separately, and is stated as not-passing. Doctor is a
    diagnostic, not a fourth enforcement rung, and says so.
  - **A false positive was found and fixed before release**, by the
    selftest: the discoverability check first grepped every `*.md`, so it
    matched the kit's own docs — including the `CHECKS.md` that ships with
    every fresh install — and would have told *every new adopter* the
    protocol was discoverable when nothing pointed at it. It now only
    accepts a root `AGENTS.md` or a pointer inside a file a tool actually
    loads. Both directions are permanent selftest assertions.
- **Floating `v1` tag** so workflows can pin `uses: dropflyai/gatefly@v1`
  and receive v1.x fixes without edits. Re-pointing it is a documented
  release step in CONTRIBUTING, deliberately *not* a gate check: CI
  checkouts fetch no tags, so such a check would either error or pass
  without comparing anything — verification theater either way.
- **New checks (12 total):** the doctor selftest, and one asserting
  `install.sh` copies every executable the kit documents (bite-proven by
  deleting the `doctor.sh` copy line and watching the gate name it).
- CONTRIBUTING now opens with `git config core.hooksPath .gatefly/hooks` —
  found by running doctor against this repo, which correctly reported that
  a fresh clone has no hook wired.

## v1.3.0 — 2026-08-26

- **GateFly is now a GitHub Action.** `uses: dropflyai/gatefly@v1.3.0` runs
  the gate as one step: it executes YOUR repo's `.gatefly/verify.sh` (it
  never downloads or substitutes a gate), uploads the receipt, optionally
  attests it, exposes `result`/`passed`/`failed`/`receipt-path` as outputs,
  and fails the job when the gate fails. Inputs: `working-directory`,
  `check-timeout`, `upload-receipt`, `receipt-name`, `attest`. The copyable
  workflow template remains for anyone who'd rather own the YAML, and the
  one-line port to non-GitHub CI is unchanged.
  - This repo's own CI now gates itself **through the action** (`uses: ./`),
    so a broken `action.yml` breaks our CI before an adopter's.
  - Missing `.gatefly/verify.sh` exits 2 with a sentence naming the likely
    cause, rather than a raw shell error.
- **New gate check: `action.yml` structural lint.** Every `inputs.*` /
  `steps.*.outputs.*` expression must resolve — GitHub substitutes an empty
  string for an undeclared reference, so a typo like `upload-recepit`
  silently disables a step while CI stays green. Bite-proven three ways
  (typo'd input inside a compound expression, unknown step id, output read
  but never written). Writing it caught two real bugs in the lint itself:
  it only matched references at the *start* of an expression, and missed
  outputs written from a python heredoc.
- **Docs: who this is for.** A "Is this for you?" section naming the
  audience (repos where agents write and commit) — including an honest "you
  may not need it if" — and a "Wiring it into your agent" section mapping
  `AGENTS.md`, tool-specific instruction files, and the copy-vs-symlink
  sync check.

## v1.2.0 — 2026-08-26

**Attested receipts — the receipt's documented weakness, closed at the CI
rung.** The README has always said a local receipt is forgeable and only CI
is unforgeable; now the CI run produces a receipt you can prove came from
CI:

- Both workflows (this repo's and the adopter template) upload the run's
  `last_run.json` as a `gatefly-receipt` artifact and sign it with GitHub's
  build-provenance attestation (`actions/attest-build-provenance`).
  Verification is two commands (`gh run download` + `gh attestation
  verify`) documented in the README. A tampered receipt fails verification;
  a forged one has no attestation.
- Failed runs attest too — an attested FAIL is honest evidence. Attestation
  is skipped on `pull_request` events (fork PRs have no OIDC token) and on
  plans without attestations; the two steps are deletable without touching
  the gate.
- Receipts written in CI now record the producing run
  (`ci.{repo,run_id,run_attempt,workflow}`), and a FRESH verdict from
  `audit.sh` on such a receipt prints the exact verify commands to escalate
  FRESH to unforgeable.

## v1.1.0 — 2026-08-26

Trust-hardening release, driven by an external-style audit of the public
repo (three independent review lenses + a literal stranger install-trial).

- **Worktree drift closed.** `audit.sh` used to report FRESH after code was
  edited *without committing* — the receipt bound CHECKS.md and HEAD, and
  HEAD can't see uncommitted edits. Receipts now also record
  `worktree_sha256` (tracked diffs by content, untracked files by name,
  the receipt file itself excluded), and the audit flips to STALE when the
  uncommitted state changes after the run. The attack is a permanent
  selftest (`dirty_drift`), proven failing against the pre-fix audit before
  being trusted. Boundary stated honestly: untracked file *content* changes
  are bound by name only. Pre-1.1.0 receipts lack the field; the audit says
  so and asks for a re-run rather than guessing.
- **Selftest fixtures write their logs outside the fixture repo** — the old
  in-repo `out.txt`/`audit.txt` scratch files would have read as drift
  under the new binding (found by the new selftest itself).
- **SECURITY.md** (report a gate bypass privately; scope vs documented
  design boundaries) and **CONTRIBUTING.md** (the gate gates this repo too;
  every closed hole ships with its attack as a selftest).
- **README**: CI + license badges; the local-hook section now names the
  edit-the-hook bypass alongside `--no-verify` (CI is the rung that
  catches both); quickstart notes the target must already be a git repo;
  the Provenance section now points at what an outsider can verify (the
  selftests and public CI history) instead of quoting internal numbers.
- **Template**: recommends declaring an `AGENTS.md` sync check in adopting
  repos, so a root copy can't silently drift from the kit's.

## v1.0.0 — 2026-07-29

First public release. GateFly is the productized, hardened extraction of an
internal verification kit ("Engineering Harness") that ran in production
across three agent-driven repos at DropFly for 2.5 weeks before release —
where its CI gate logged 20+ enforced runs, blocked a deliberately bad merge
in a negative test, and one repo's check file organically grew from 1 to 10
real checks as agents added gates for their own work.

Hardening over the internal kit (both bugs were found by adversarial audit
and are now permanent selftests the repo's own gate re-proves on every run):

- **Fence-truncation bypass closed.** A literal ``` inside a check body used
  to end the block early and silently drop every assertion after it — a
  green run in which nothing ran. The parser is now a line scanner that
  refuses irregular fences with a loud INTEGRITY FAIL, and ` ````check `
  long fences are the documented escape hatch for bodies that legitimately
  contain fences.
- **Per-check timeout.** A hung check (watcher mode, interactive prompt,
  dead network wait) used to block every commit forever with no diagnostic.
  Checks now fail loudly after 300s (override: `GATEFLY_CHECK_TIMEOUT`).
- **Requirements preflight.** Missing `python3`/`git` now produces a
  one-sentence explanation and exit 2 instead of a raw bash error inside a
  pre-commit hook.
- **Safe installer.** `install.sh` refuses to overwrite an existing install,
  never silently clobbers an existing `core.hooksPath` or husky setup
  (prints chaining instructions instead), and warns when legacy `.git/hooks`
  would stop firing.
- **Versioned receipts.** `last_run.json` now records `gatefly_version`.
- Docs state the platform contract (bash 3.2+, python3, git; macOS/Linux/WSL;
  GitHub Actions template with a one-line port to other CI) and the full
  enforcement ladder including `enforce_admins` — without which an admin can
  push straight past the gate.
