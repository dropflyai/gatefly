# Contributing to GateFly

Thanks for looking under the hood. The bar here is the tool's own thesis:
**green must be earned, not asserted** — and that applies to contributions
first.

## Ground rules

0. **Wire your clone.** `core.hooksPath` is local git config, so no clone
   ever arrives with it set — including this one:
   `git config core.hooksPath .gatefly/hooks`. Then
   `bash .gatefly/doctor.sh` will tell you what else isn't wired.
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

## Releasing

1. `VERSION` + a `CHANGELOG.md` entry for it (a gate check enforces the pair).
2. `bash .gatefly/verify.sh` → exit 0, and CI green on the merge commit.
3. Annotated tag: `git tag -a vX.Y.Z -m "…" && git push origin vX.Y.Z`,
   then `gh release create vX.Y.Z`.
4. **Re-point the floating tag for THAT major only.** A release of vX.Y.Z
   moves `vX` and nothing else:
   ```
   git tag -f -a vX -m "GateFly vX — floating major tag, currently vX.Y.Z" "$(git rev-parse vX.Y.Z^{commit})"
   git push -f origin vX
   ```
   Point it at the **commit**, not at the annotated tag object, or you get
   a nested tag. **Never advance an older major's tag across a breaking
   change** — someone pinned to `@v1` asked not to receive v2, and moving it
   would hand them the break they opted out of. Older floating tags stay
   frozen at their last release in that line.
5. Sanity-check the consumer's view, which is the only one that matters:
   `git clone --depth 1 --branch v1 <repo>` and confirm `action.yml` is
   there and lints clean.

Step 4 is a **documented procedure, not a gate** — deliberately. A check
comparing `v1` to `VERSION` would need tags fetched locally, and
`actions/checkout` fetches none by default, so in CI it would either error
on missing refs or pass without comparing anything. A check that can't run
where it matters is worse than an honest checklist item, because it looks
like protection (see `AGENTS.md` §3 on verification theater).

## Reporting

- Bugs and ideas: open an issue with a reproduction (the selftest fixture
  pattern in `selftest.sh` is a good template).
- Enforcement bypasses: see [SECURITY.md](SECURITY.md) — please report
  privately first.

## License

By contributing you agree your contributions are licensed under the
repository's MIT license.
