# Changelog

All notable changes to GateFly. Versions follow [semver](https://semver.org).
The installed kit records its version in `.gatefly/VERSION`, and every run
receipt (`last_run.json`) carries `gatefly_version` — compare yours against
this file to know if a fix exists that you don't have.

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
