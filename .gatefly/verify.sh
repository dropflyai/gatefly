#!/usr/bin/env bash
# .gatefly/verify.sh — the GateFly gate.
#
# Generic by design: this script knows nothing about what a specific repo
# needs to check. It reads .gatefly/CHECKS.md, runs every declared
# ```check block from the repo root, and reports PASS/FAIL per check plus
# one overall exit code.
#
#   Exit 0 = every declared check passed.
#   Exit 1 = at least one check failed, OR zero checks are declared yet
#            (an empty gate is not a passing gate — it's proof of nothing).
#   Exit 2 = environment problem (missing dependency), not a check verdict.
#
# Implemented via an embedded Python parser rather than bash arrays/mapfile
# so it runs unmodified on the stock bash 3.2 that ships on macOS.
#
# Tamper-evidence (hardened across two adversarial reviews):
#   - Prints each check's actual command body, not just its name, so a
#     gutted check is visible in whatever output gets pasted as "evidence".
#   - Rejects any block whose body is empty or comment-only (`# exit 1` as
#     a body would otherwise exit 0 and read as a pass).
#   - Line-scanner fence parser: ANY fence line in CHECKS.md that is not a
#     well-formed check opener/closer is a loud INTEGRITY FAIL. This kills
#     the silent-truncation bypass where a literal ``` inside a check body
#     (e.g. a heredoc that writes markdown) ended the block early and
#     silently dropped the assertions after it. If a check body must
#     contain a literal ```, open the block with four backticks
#     (````check … ````) — longer fences may contain shorter ones.
#   - Per-check timeout (default 300s, override with GATEFLY_CHECK_TIMEOUT):
#     a hung check is a loud FAIL naming the check, never a padlocked repo.
#   - Check bodies run under `bash -e`: EVERY line's failure counts, not just
#     the last one. Without this a multi-line body silently reported the
#     status of its final command.
#
# Run receipt: every run writes .gatefly/last_run.json binding the result
# to a SHA-256 of CHECKS.md, the git HEAD, and a hash of the uncommitted
# working-tree state at run time (so "passed, then kept editing without
# committing" is detectable too).
# This is NOT cryptographic proof — an agent with write access can forge
# the file — it is a staleness/tamper detector: `audit.sh` reports STALE if
# CHECKS.md was weakened after the run, or if the code changed since,
# catching the lazy/stale lies that are the common case. The only truly
# unforgeable run is CI, which happens outside the agent's control — see
# .gatefly/ci/ and the README's enforcement ladder.
#
# Usage: bash .gatefly/verify.sh

set -uo pipefail

# Requirements preflight — fail with a sentence, not a stack trace.
for dep in python3 git; do
  if ! command -v "$dep" >/dev/null 2>&1; then
    echo "GATEFLY: required dependency '$dep' not found on PATH."
    echo "GateFly requires: bash 3.2+, python3, git — POSIX systems"
    echo "(macOS, Linux, WSL). Native Windows without WSL/Git-Bash is not"
    echo "supported. Install '$dep' and re-run."
    exit 2
  fi
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 2

echo "========================================"
echo "GATEFLY — verify.sh"
echo "========================================"

python3 -u - "$ROOT/.gatefly/CHECKS.md" "$ROOT" <<'PY'
import os, re, subprocess, sys, hashlib, json
from datetime import datetime, timezone

checks_path = sys.argv[1]
root = sys.argv[2]
receipt_path = root + "/.gatefly/last_run.json"

def _git(args):
    try:
        out = subprocess.run(["git", "-C", root] + args,
                             capture_output=True, text=True, timeout=10)
        return out.stdout.strip() if out.returncode == 0 else None
    except Exception:
        return None

def _version():
    for p in (root + "/.gatefly/VERSION", root + "/VERSION"):
        try:
            return open(p).read().strip()
        except Exception:
            continue
    return None

def worktree_sha256():
    """Hash the uncommitted state: tracked-file diffs (content) plus the
    porcelain status (which also names untracked files). Binding the receipt
    to this catches 'passed, then kept editing without committing' — a case
    HEAD alone can't see. Boundary stated honestly: untracked files are
    bound by name, not content. The receipt file itself is excluded — it is
    written after this hash is taken, and hashing it would make every
    receipt self-invalidating."""
    status = _git(["status", "--porcelain"])
    diff = _git(["diff", "HEAD", "--", ".", ":(exclude).gatefly/last_run.json"])
    if status is None:
        return None
    status = "\n".join(l for l in status.split("\n")
                       if ".gatefly/last_run.json" not in l)
    material = status + "\0" + (diff or "")
    return hashlib.sha256(material.encode("utf-8", "replace")).hexdigest()

def write_receipt(result, passed, failed, checks_text):
    """Bind the run's verdict to the exact CHECKS.md content and git state
    it ran against, so a verifier can later detect a stale/tampered claim.
    Best-effort: never let receipt-writing failure change the gate's own
    exit code."""
    try:
        head = _git(["rev-parse", "HEAD"])
        dirty = _git(["status", "--porcelain"])
        receipt = {
            "generated": datetime.now(timezone.utc).isoformat(),
            "gatefly_version": _version(),
            "result": result,
            "passed": passed,
            "failed": failed,
            "checks_sha256": hashlib.sha256(
                (checks_text or "").encode("utf-8")).hexdigest(),
            "git_head": head,
            "git_dirty": bool(dirty) if dirty is not None else None,
            "worktree_sha256": worktree_sha256(),
            # When the gate runs in GitHub Actions, record which run — so a
            # downloaded receipt can be correlated with the workflow run
            # that attested it (see README: attested receipts).
            "ci": ({
                "provider": "github",
                "repo": os.environ.get("GITHUB_REPOSITORY"),
                "run_id": os.environ.get("GITHUB_RUN_ID"),
                "run_attempt": os.environ.get("GITHUB_RUN_ATTEMPT"),
                "workflow": os.environ.get("GITHUB_WORKFLOW"),
            } if os.environ.get("GITHUB_RUN_ID") else None),
        }
        with open(receipt_path, "w") as fh:
            json.dump(receipt, fh, indent=2)
            fh.write("\n")
    except Exception as e:
        print(f"(note: could not write run receipt: {e})")

try:
    text = open(checks_path).read()
except FileNotFoundError:
    write_receipt("FAIL", 0, ["CHECKS.md missing"], "")
    print("\nNo .gatefly/CHECKS.md found — nothing declared to verify.")
    print("This is a FAIL, not a pass-by-default: a gate with zero checks")
    print("declared is not proof of anything. Add at least one ```check block.")
    sys.exit(1)

# ---- Fence parsing: line scanner, fail-loud on anything irregular. ----
#
# Grammar: a check opens with a line that is exactly N backticks (N >= 3)
# followed by the word `check`, and closes with a line that is exactly N
# backticks. Inside a block, a shorter fence line is body content; an
# equal-or-longer fence line that isn't the exact closer is an error.
# Outside a block, ANY fence line that isn't a well-formed opener is an
# error — CHECKS.md may contain only check fences (prose goes unfenced).
# This is what makes truncation loud: if a stray ``` inside a 3-backtick
# body closes the block early, the author's real closer becomes an orphan
# fence outside any block — INTEGRITY FAIL, not a silent green.

OPEN_RE  = re.compile(r"^(`{3,})check[ \t]*\r?$")
FENCE_RE = re.compile(r"^(`{3,})")
BARE_RE  = re.compile(r"^(`{3,})[ \t]*\r?$")

blocks, errors = [], []
state_open = None   # (backtick_count, opened_at_line) when inside a block
cur = []
for num, line in enumerate(text.split("\n"), 1):
    m_fence = FENCE_RE.match(line)
    if state_open is None:
        if not m_fence:
            continue
        m_open = OPEN_RE.match(line)
        if m_open:
            state_open = (len(m_open.group(1)), num)
            cur = []
        else:
            errors.append(
                f"line {num}: fence '{line.strip()[:40]}' outside any check "
                f"block — CHECKS.md may contain ONLY ```check fences. If this "
                f"is the tail of a truncated check, a stray ``` inside its "
                f"body closed it early: reopen that check with ````check "
                f"(four backticks) so the body may contain literal ```.")
    else:
        n_open, opened_at = state_open
        m_bare = BARE_RE.match(line)
        if m_bare and len(m_bare.group(1)) == n_open:
            blocks.append("\n".join(cur))
            state_open = None
            cur = []
        elif m_fence and len(FENCE_RE.match(line).group(1)) >= n_open:
            errors.append(
                f"line {num}: fence '{line.strip()[:40]}' inside the check "
                f"opened at line {opened_at} — a fence this long would be "
                f"ambiguous with the closer. Open the check with a longer "
                f"fence (e.g. ````check) than anything its body contains.")
            cur.append(line)
        else:
            cur.append(line)
if state_open is not None:
    errors.append(f"unterminated check block opened at line {state_open[1]} "
                  f"— missing its closing fence at end of file.")

if errors:
    write_receipt("FAIL", 0, ["integrity: malformed check fences"], text)
    print(f"\nINTEGRITY FAIL: CHECKS.md fence structure is broken — refusing "
          f"to run a file whose checks may be silently truncated or dropped.")
    for e in errors:
        print(f"  - {e}")
    sys.exit(1)

if not blocks:
    write_receipt("FAIL", 0, ["zero check blocks declared"], text)
    print("\nCHECKS.md exists but declares zero ```check blocks.")
    print("An empty gate is a FAIL, not a pass-by-default.")
    sys.exit(1)

timeout_s = 300
raw_timeout = os.environ.get("GATEFLY_CHECK_TIMEOUT", "")
if raw_timeout.strip():
    try:
        timeout_s = max(1, int(raw_timeout))
    except ValueError:
        print(f"(note: ignoring non-integer GATEFLY_CHECK_TIMEOUT={raw_timeout!r})")

print(f"\n-- {len(blocks)} check(s) declared (per-check timeout: {timeout_s}s) --")

passed, failed = 0, []
for raw in blocks:
    lines = raw.rstrip("\n").split("\n")
    if lines and lines[0].strip().startswith("#"):
        name = lines[0].lstrip("#").strip()
        body_lines = lines[1:]
    else:
        name = "(unnamed check)"
        body_lines = lines
    body = "\n".join(body_lines)

    # Tamper-evidence: print the actual command, not just the name, so a
    # gutted check (body commented out, or emptied) is visible in whatever
    # gets pasted as verification evidence — not just its innocuous label.
    print(f"\n>>> {name}")
    printable_body = body.strip() or "(empty)"
    for line in printable_body.split("\n"):
        print(f"    | {line}")

    # A body that's blank, or entirely comment lines, is not a check — it's
    # a name with nothing behind it. `bash -c '# exit 1'` exits 0, which
    # would otherwise read as a silent pass.
    executable_lines = [
        l for l in body_lines if l.strip() and not l.strip().startswith("#")
    ]
    if not executable_lines:
        print(f"  ✗ {name} — INVALID: empty or comment-only body, nothing to run")
        failed.append(f"{name} (invalid: no executable command)")
        continue

    try:
        # `-e` is load-bearing, not style. Without it bash reports only the
        # LAST line's status, so a multi-line body whose first command fails
        # reports PASS — the exact "green means nothing" failure this gate
        # exists to refuse. It bit this repo's own bash-syntax check, which
        # runs `bash -n` on five scripts: only the fifth decided the verdict.
        #
        # Deliberately NOT -u or -o pipefail, decided by measurement rather
        # than taste: `-u` fails a body that echoes an optional variable, and
        # pipefail turns the everyday `cmd | head` into exit 141 (SIGPIPE).
        # Both would fail correct checks, and a gate that cries wolf teaches
        # people to bypass it. A pipeline still reports its last command's
        # status, as in any shell; a body that wants pipefail can set it.
        result = subprocess.run(["bash", "-e", "-c", body], timeout=timeout_s)
    except subprocess.TimeoutExpired:
        print(f"  ✗ {name} — TIMEOUT after {timeout_s}s. A hung check is a "
              f"FAIL, not a wait: fix the check (no watchers, no prompts, no "
              f"dead network waits) or raise GATEFLY_CHECK_TIMEOUT.")
        failed.append(f"{name} (timeout {timeout_s}s)")
        continue
    if result.returncode == 0:
        print(f"  ✓ {name}")
        passed += 1
    else:
        print(f"  ✗ {name} (exit {result.returncode})")
        failed.append(name)

print("\n========================================")
print(f"RESULT: {passed} passed, {len(failed)} failed")
if failed:
    print("FAILED:", ", ".join(failed))
print("========================================")

write_receipt("PASS" if not failed else "FAIL", passed, failed, text)
print(f"(run receipt written to .gatefly/last_run.json)")

sys.exit(1 if failed else 0)
PY
