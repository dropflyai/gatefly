# Our own gate said green

**2026-08-26 · GateFly v1.0.0 – v1.5.0 · fixed in v2.0.0**

GateFly exists to stop software from claiming it was verified when it
wasn't. For four weeks it shipped two defects that let it do exactly that,
and its own 13-check gate passed on every one of those releases.

You do not have to take this write-up on faith. `v1` is deliberately frozen
at the defective code, so both failures reproduce in about ninety seconds:

```bash
curl -sO https://raw.githubusercontent.com/dropflyai/gatefly/main/docs/incidents/repro-2026-08-26.sh
bash repro-2026-08-26.sh v1    # both defects fire
bash repro-2026-08-26.sh v2    # both are refused
```

---

## Defect 1 — a check reported only its last line

Check bodies ran as `bash -c body`. Bash reports the exit status of the
*last* command it ran, so any body with more than one line silently
discarded every earlier failure:

```
```check
# lint, then test
false      ← the linter fails
true       ← the test passes
```
```

```
RESULT: 1 passed, 0 failed        (exit 0)
```

A repo with a `lint && typecheck && test` check was being told its lint
passed because its tests did.

**It hit us, in the check that guards the tool itself.** GateFly's own
`bash-syntax: every shipped script parses` runs `bash -n` on five scripts.
Only the fifth ever decided the verdict. A syntax error in `verify.sh` —
the gate itself — passed the gate. We proved it after the fix by planting an
error in `audit.sh`, the second of the five: it now fails, and before it
passed.

**Fixed** by running bodies under `bash -e`.

We deliberately stopped there. `-o pipefail` turns the everyday `cmd | head`
into exit 141 (SIGPIPE), and `-u` fails any body that echoes an optional
variable. Both would fail *correct* checks, and a gate that cries wolf is a
gate people learn to bypass — which is the failure this project is about,
wearing a different hat. Strictness stops where correctness stops.

That call was not theoretical: while writing the reproduction script for
*this document*, `pipefail` plus SIGPIPE silently broke its detection logic
and it reported a passing case as failing. The rejected flag bit us inside
the write-up about the flag.

---

## Defect 2 — the hook verified your files, git committed your index

Git commits the **index**. The pre-commit hook ran the gate against the
**working tree**. Those are the same thing right up until the moment they
aren't — and the moment they aren't is the ordinary "stage the broken thing,
keep editing" workflow:

```bash
echo 'exit 1' > suite.sh && git add suite.sh   # stage the broken suite
echo 'exit 0' > suite.sh                       # fix it only in your editor
git commit -m "ship it"                        # ✓ gate passed
git show HEAD:suite.sh
exit 1                                         # ← what actually landed
```

The gate ran, honestly reported that the files on disk passed, and certified
a commit containing code it had never executed. For an agent-driven repo
this is not an edge case: staging a change and continuing to edit is what a
coding agent does all day.

**Fixed** by refusing. When the working tree and the index differ, the hook
now stops, names the files, and offers three deliberate ways forward: stage
everything, stash your own work in progress, or set `GATEFLY_ALLOW_DIRTY=1`
to run against the working tree with the result explicitly labelled as *not*
certifying the commit.

---

## The fix that was worse than the bug

The obvious repair for Defect 2 is to stash the unstaged changes, verify the
staged tree, and restore. We wrote that first: `git stash push --keep-index`
with a `trap` to pop it back on every exit path.

It destroyed a file in testing.

The test staged a broken `test.sh` and fixed it on disk. After the hook ran,
the working tree contained the **broken** version. The stash had been
consumed by the pop, and the developer's on-disk fix survived only as a
dangling commit that no ordinary user would ever think to look for.

We caught it because the test asserted the working tree was **byte-identical**
afterwards, rather than merely asserting that the bad commit was blocked. The
weaker assertion — the one we would have written if we were only thinking
about the bug — passes on the version that eats your work.

So GateFly does not stash for you, and it says so in the hook. Doing it
safely is more machinery than a git hook should own; tools that do it well
spend hundreds of lines on it. Refusing touches nothing and is the honest
failure. There is now a permanent test asserting the hook modifies nothing,
and it was proven against a "helpful" stashing variant so this cannot come
back by good intentions.

---

## Why our own gate never caught either one

This is the part worth your attention, because it generalises past us.

Both defects passed 13 checks, including a suite of adversarial self-tests
written specifically to prove the gate's failure modes fail loudly. Those
tests are real: they cover fence truncation, hung checks, receipt staleness,
uncommitted drift, and a `UNKNOWN`-counted-as-pass regression, and they catch
those by name.

An independent reviewer planted four plausible maintainer bugs in the kit.
**Two escaped**, including deleting the rule that rejects comment-only check
bodies — after which a commented-out test suite certifies as a pass.

The pattern is exact:

> Our tests were adversarial about the failure modes we had already thought
> of, and blind to the invariants nobody had written a story for.

Nobody had ever written down "a body's first line must count" or "the hook
must verify the index," so nothing tested them, so they were free to be
wrong for four weeks while every run stayed green. This is the same shape as
the thing GateFly is built to prevent, one level up: the checks that exist
really did pass. The gate was not lying. It was just smaller than the
promise written on the box.

It also survived a full trust audit of this repository ten hours before the
review that found it. That audit graded the project 8.6/10 and called its
mechanics verified. It tested the documented paths and the documented failure
modes — the same blind spot, by the same author, in the same day.

**The lesson we are keeping:** an author cannot grade their own gate. Every
check here was written by someone who already believed the code worked. The
two defects were found in an afternoon by three reviewers whose instructions
were to break the tool, not to evaluate it — and the single most valuable
instruction was "assume the gate is lying and prove it."

---

## What changed in v2.0.0

- Check bodies run under `bash -e`; every line's failure counts.
- The hook refuses to certify an index it did not verify, and never modifies
  your files.
- Checks 13 → 15. Both new tests are proven in **both** directions: reverting
  the fix fails them, and so does over-correcting it. The second half exists
  because the over-correction (`-euo pipefail`) is the tempting mistake.

`@v1` still resolves and stays frozen at v1.5.0 — it is the code described
above. Move to `@v2`.

## What we are not claiming

That we have found the last of these. The defects were in the two most
central pieces of the tool — the check runner and the commit hook — and they
were found by outsiders, not by us. What we can claim is narrower and, we
think, more useful: both are now permanent tests, the reproduction is public,
and the frozen `v1` tag means you can verify every sentence above yourself
rather than believing us.

If you find the third one, [open an issue](https://github.com/dropflyai/gatefly/issues)
or see [SECURITY.md](../../SECURITY.md).

---

### Timeline

| | |
|---|---|
| 2026-07-29 | v1.0.0 released. Both defects present from the first commit. |
| 2026-08-26 | Five releases (v1.1.0 – v1.5.0) add worktree-drift receipts, attested CI receipts, an Action, `doctor`, coverage trend. Gate green throughout. |
| 2026-08-26 | Trust audit of the repo: 8.6/10, mechanics "verified". Misses both. |
| 2026-08-26 | Three adversarial reviewers, told to kill the tool, reproduce both within an afternoon. |
| 2026-08-26 | First fix for Defect 2 destroys a file in testing; abandoned in favour of refusing. |
| 2026-08-26 | v2.0.0 released. Checks 13 → 15. |
