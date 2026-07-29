#!/usr/bin/env bash
# .gatefly/audit.sh — the verifier's counterpart to verify.sh.
#
# verify.sh writes .gatefly/last_run.json binding a PASS/FAIL verdict
# to a hash of CHECKS.md and the git state at run time. This script is what
# an INDEPENDENT verifier (a human reviewing, or a different agent than the
# one that built) runs to answer: does that recorded "it passed" actually
# correspond to the CURRENT code and the CURRENT checks — or is it stale?
#
# It catches the two common lazy/stale lies a prose claim can't:
#   - "ran, then weakened the checks"  -> CHECKS.md hash no longer matches
#   - "ran on old code, then changed it" -> git HEAD no longer matches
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

# 4. Was the run against uncommitted changes? (normal for local dev, but it
#    means the receipt isn't reproducible from a clean checkout — flag it.)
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
print("(Still not proof of honesty — see this script's header. For an "
      "unforgeable run, check CI.)")
sys.exit(0)
PY
