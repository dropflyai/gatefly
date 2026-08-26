# Changelog

All notable changes to GateFly. Versions follow [semver](https://semver.org).
The installed kit records its version in `.gatefly/VERSION`, and every run
receipt (`last_run.json`) carries `gatefly_version` — compare yours against
this file to know if a fix exists that you don't have.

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
