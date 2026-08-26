# Checks — <YOUR REPO NAME>

`.gatefly/verify.sh` reads this file and runs every declared check from the
repo root. Format: a fenced ` ```check ` block per check. If the first line
inside the block starts with `#`, it's used as the check's short name;
everything after it is the shell command(s) actually executed. The block's
exit code determines pass/fail.

Rules verify.sh enforces about THIS file (all fail loudly, never silently):

- An empty or missing CHECKS.md is a FAIL, not a pass-by-default — a gate
  that never runs anything hasn't proven anything.
- This file may contain ONLY check fences. Any other fenced code block (or
  a stray ``` line) is an INTEGRITY FAIL — put examples in prose instead.
- If a check's body must contain a literal ``` (e.g. it generates markdown),
  open the block with four backticks (````check … ````) — a longer fence may
  contain shorter ones. A stray fence inside a normal block is refused
  loudly rather than silently truncating the check.
- Each check gets 300s to finish (override: GATEFLY_CHECK_TIMEOUT=<seconds>).
  A hung check is a FAIL naming the check, never a blocked repo.

Right after installing the kit, run `bash .gatefly/verify.sh` and confirm it
FAILS: that failure is the proof the gate is wired. Then declare one real
check below and confirm the run flips to a real pass.

Declare your repo's REAL checks — the ones that catch real bugs. A typecheck,
your test command, a build, a lint. NOT a check that's green-by-default (that
proves nothing). If a check needs installed dependencies, make sure your CI
workflow installs them before running the gate (see ci/ and the README).

If you copied `.gatefly/AGENTS.md` to your repo root as `AGENTS.md` (the
install's recommended step 3), also declare a sync check so the two copies
can't silently drift: a check named `# AGENTS.md in sync` whose body is
`diff -q AGENTS.md .gatefly/AGENTS.md`.

Replace the example below with your own:

```check
# EXAMPLE — replace me: your repo's real test/build/typecheck command
# e.g. for a TS repo:  npx tsc --noEmit
# e.g. for a Python repo:  python -m pytest -q
false  # deliberately fails until you replace it — an unproven gate is a fail
```
