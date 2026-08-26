# Security Policy

GateFly is an enforcement tool, so a bypass of its enforcement is a
security bug even though the kit itself handles no secrets and makes no
network calls.

## Reporting a vulnerability

Use [GitHub private vulnerability reporting](https://github.com/dropflyai/gatefly/security/advisories/new)
on this repository, or email **dropflyai@gmail.com** with `[gatefly
security]` in the subject. You'll get an acknowledgment within 7 days.
Please don't open a public issue for an unpatched bypass.

## In scope

- Any way to make `verify.sh` exit 0 without every declared check actually
  running and passing (parser tricks, fence smuggling, timeout evasion,
  encoding games in `CHECKS.md`).
- Any way to make `audit.sh` report **FRESH** for a run that a verifier
  should not trust, beyond the documented boundaries below.
- `install.sh` doing something destructive or privilege-relevant it
  documents itself as refusing (clobbering hooks, escaping the target repo).
- The CI template certifying a run it didn't perform.

## Out of scope (documented design boundaries, not vulnerabilities)

- **Receipt forgery by an author with write access.** `last_run.json` is a
  staleness/tamper detector, not cryptographic proof — stated in the README
  and in both scripts' headers. The unforgeable rung is CI.
- `git commit --no-verify`, or editing/deleting the local hook — git-level
  bypasses the enforcement ladder's CI + branch-protection rungs exist to
  catch.
- Checks that are green-by-default or insensitive to real bugs — check
  quality stays with the adopter (README: "What GateFly does NOT solve").
- Untracked-file *content* changes evading the worktree hash (untracked
  files are bound by name, not content — stated in `verify.sh`).

## Supported versions

Only the latest release receives fixes. `audit.sh` and every receipt record
`gatefly_version`; compare yours against `CHANGELOG.md`.
