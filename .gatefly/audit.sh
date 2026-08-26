#!/usr/bin/env bash
# .gatefly/audit.sh — the verifier's counterpart to verify.sh.
#
# verify.sh writes .gatefly/last_run.json binding a PASS/FAIL verdict
# to a hash of CHECKS.md and the git state at run time. This script is what
# an INDEPENDENT verifier (a human reviewing, or a different agent than the
# one that built) runs to answer: does that recorded "it passed" actually
# correspond to the CURRENT code and the CURRENT checks — or is it stale?
#
# It catches the common lazy/stale lies a prose claim can't:
#   - "ran, then weakened the checks"  -> CHECKS.md hash no longer matches
#   - "ran on old code, then changed it" -> git HEAD no longer matches
#   - "ran, then kept editing without committing" -> worktree hash no
#     longer matches (HEAD alone can't see uncommitted edits)
# and the baldest one: no receipt at all -> nothing was ever run.
#
# What it does NOT do, stated plainly: prove the run was honest. An agent
# with write access can forge last_run.json with consistent hashes. This is
# a staleness/tamper detector and a cost-raiser, not cryptographic proof.
# The only unforgeable run is CI (outside the agent's control). The right
# use of a STALE/MISSING result is: don't trust the claim, re-run verify.sh
# yourself and read the real result.
#
#   Exit 0 = FRESH: receipt exists, PASS, and matches current checks + HEAD.
#   Exit 1 = STALE / MISSING / FAIL — do not trust the claim, re-run.
#
# Usage: bash .gatefly/audit.sh

set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 2

python3 -u - "$ROOT" <<'PY'
import sys, json, hashlib, subprocess

root = sys.argv[1]
receipt_path = root + "/.gatefly/last_run.json"
checks_path = root + "/.gatefly/CHECKS.md"

print("== GateFly — run-receipt audit ==")

try:
    receipt = json.load(open(receipt_path))
except FileNotFoundError:
    print("MISSING: no .gatefly/last_run.json exists.")
    print("Nothing here proves verify.sh was ever run. Re-run it yourself.")
    sys.exit(1)
except Exception as e:
    print(f"MISSING: last_run.json unreadable ({e}). Re-run verify.sh.")
    sys.exit(1)

def _git(args):
    try:
        out = subprocess.run(["git", "-C", root] + args,
                             capture_output=True, text=True, timeout=10)
        return out.stdout.strip() if out.returncode == 0 else None
    except Exception:
        return None

problems = []

# 1. The recorded verdict itself.
result = receipt.get("result")
print(f"recorded result: {result} ({receipt.get('passed')} passed, "
      f"{len(receipt.get('failed') or [])} failed) at {receipt.get('generated')}")
if result != "PASS":
    problems.append(f"the recorded run was {result}, not PASS")

# 2. Checks unchanged since the run?
try:
    current_checks_hash = hashlib.sha256(open(checks_path).read().encode()).hexdigest()
except FileNotFoundError:
    current_checks_hash = None
    problems.append("CHECKS.md is now missing entirely")
recorded_checks_hash = receipt.get("checks_sha256")
if current_checks_hash is not None:
    if current_checks_hash == recorded_checks_hash:
        print("checks:  MATCH — CHECKS.md is unchanged since the recorded run")
    else:
        print("checks:  STALE — CHECKS.md has changed since the recorded run")
        problems.append("CHECKS.md was edited after the run (checks may have "
                        "been weakened after passing)")

# 3. Code unchanged since the run?
current_head = _git(["rev-parse", "HEAD"])
recorded_head = receipt.get("git_head")
if current_head is None:
    print("code:    (not a git repo / git unavailable — cannot compare HEAD)")
elif current_head == recorded_head:
    print("code:    MATCH — git HEAD is unchanged since the recorded run")
else:
    print("code:    STALE — git HEAD moved since the recorded run")
    problems.append(f"code changed since the run (recorded {recorded_head}, "
                    f"now {current_head})")

# 4. Uncommitted work unchanged since the run? HEAD can't see edits that
#    were never committed — the worktree hash (tracked diffs by content,
#    untracked files by name) is what catches "passed, then kept editing".
def _worktree_sha256():
    # Must mirror verify.sh's computation exactly, incl. excluding the
    # receipt file itself (written after the hash is taken).
    status = _git(["status", "--porcelain"])
    diff = _git(["diff", "HEAD", "--", ".", ":(exclude).gatefly/last_run.json"])
    if status is None:
        return None
    status = "\n".join(l for l in status.split("\n")
                       if ".gatefly/last_run.json" not in l)
    material = status + "\0" + (diff or "")
    return hashlib.sha256(material.encode("utf-8", "replace")).hexdigest()

recorded_tree = receipt.get("worktree_sha256")
if recorded_tree is None:
    print("tree:    (receipt has no worktree binding — written by gatefly "
          "<1.1.0; re-run verify.sh to upgrade it)")
else:
    current_tree = _worktree_sha256()
    if current_tree is None:
        print("tree:    (git unavailable — cannot compare the working tree)")
    elif current_tree == recorded_tree:
        print("tree:    MATCH — uncommitted state is unchanged since the run")
    else:
        print("tree:    STALE — the working tree changed since the recorded run")
        problems.append("uncommitted changes differ from the ones the run saw "
                        "(code was edited after the pass, without a commit "
                        "moving HEAD)")

# 5. Was the run against uncommitted changes at all? (normal for local dev,
#    but it means the receipt isn't reproducible from a clean checkout.)
if receipt.get("git_dirty"):
    print("note:    the recorded run was against a DIRTY working tree — it "
          "reflects uncommitted changes, so CI on a clean checkout is the "
          "reproducible check.")

print("")
if problems:
    print("VERDICT: STALE — do not trust the recorded pass. Reasons:")
    for p in problems:
        print(f"  - {p}")
    print("Re-run `bash .gatefly/verify.sh` and read the real result.")
    sys.exit(1)

print("VERDICT: FRESH — the recorded PASS matches the current checks and code.")
ci = receipt.get("ci") or {}
if ci.get("provider") == "github" and ci.get("run_id"):
    print(f"(This receipt was written IN CI — run {ci.get('run_id')} of "
          f"{ci.get('repo')}. To escalate FRESH to unforgeable, verify its "
          f"attestation:")
    print(f"    gh run download {ci.get('run_id')} -R {ci.get('repo')} "
          f"-n gatefly-receipt")
    print(f"    gh attestation verify last_run.json -R {ci.get('repo')} )")
else:
    print("(Still not proof of honesty — see this script's header. For an "
          "unforgeable run, check CI: an ATTESTED receipt from the workflow "
          "is the strongest form — see the README.)")
sys.exit(0)
PY
