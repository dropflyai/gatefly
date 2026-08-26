# Contributing to GateFly

Thanks for looking under the hood. The bar here is the tool's own thesis:
**green must be earned, not asserted** — and that applies to contributions
first.

## Ground rules

1. **The gate gates this repo too.** Before pushing, run
   `bash .gatefly/verify.sh` and get exit 0. CI runs the same gate on every
   push and PR, and `main` requires the `verify` check with
   `enforce_admins` on — there is no path around it, including for
   maintainers.
2. **Never `--no-verify`.** If the gate is wrong, fix the gate in the same
   PR and say so in the PR description. (See `AGENTS.md` §4.)
3. **A fix to the gate ships with the attack as a selftest.** Every past
   bypass (fence truncation, hung checks, worktree drift) is a permanent
   mode in `.gatefly/selftest/selftest.sh`, wired into `CHECKS.md`. If your
   change closes a hole, add the mode that would have caught it — and
   confirm the new selftest FAILS against the pre-fix code before you trust
   it. A test you've never watched fail proves nothing.
4. **Keep the platform contract.** bash 3.2 (stock macOS), python3, git —
   nothing else. No bash 4 arrays/mapfile, no GNU-only flags, no new
   dependencies, no network calls.
5. **Docs move with behavior, in the same commit.** README, CHANGELOG, and
   the script headers must describe what the code actually does. Root
   `AGENTS.md` must stay byte-identical to `.gatefly/AGENTS.md` (a check
   enforces this).

## Reporting

- Bugs and ideas: open an issue with a reproduction (the selftest fixture
  pattern in `selftest.sh` is a good template).
- Enforcement bypasses: see [SECURITY.md](SECURITY.md) — please report
  privately first.

## License

By contributing you agree your contributions are licensed under the
repository's MIT license.
