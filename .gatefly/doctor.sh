#!/usr/bin/env bash
# .gatefly/doctor.sh — audits the INSTALLATION, not the code.
#
# verify.sh answers "did the declared checks pass?". This answers the
# question nobody was asking out loud: "is any of this actually wired?"
# A perfectly green gate that no hook invokes, no CI re-runs, and no branch
# protection requires is a gate in name only — the exact failure this kit
# exists to refuse, one level up.
#
# Three verdicts per item, and the distinction is the point:
#   OK      — verified wired.
#   FAIL    — verified NOT wired. Prints the command that fixes it.
#   UNKNOWN — could not be determined here (no network, no gh, not a
#             GitHub remote). NEVER silently counted as OK.
#
#   Exit 0 = no FAILs. Exit 1 = at least one FAIL.
#
# Read that exit code honestly: doctor is a DIAGNOSTIC, not an enforcement
# rung. Exit 0 means "nothing I could check is broken", and any UNKNOWNs
# are printed and counted so an unverifiable item can't read as a pass.
# The gate is verify.sh; the enforcement is the hook, CI, and branch
# protection this script tells you about.
#
# Usage: bash .gatefly/doctor.sh

set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 2

OK=0; FAILED=0; UNKNOWN=0
say_ok()   { echo "  OK       $1"; OK=$((OK+1)); }
say_fail() { echo "  FAIL     $1"; [ -n "${2:-}" ] && echo "           fix: $2"; FAILED=$((FAILED+1)); }
say_unk()  { echo "  UNKNOWN  $1"; [ -n "${2:-}" ] && echo "           to check: $2"; UNKNOWN=$((UNKNOWN+1)); }

echo "========================================"
echo "GATEFLY — doctor (installation audit)"
echo "========================================"
echo ""
echo "-- the kit --"

if [ -f .gatefly/verify.sh ]; then
  say_ok "the gate exists (.gatefly/verify.sh)"
else
  say_fail "no .gatefly/verify.sh — the kit is not installed here" \
           "bash /path/to/gatefly/install.sh ."
fi

# --- Checks declared, and not still the template placeholder. ---
if [ ! -f .gatefly/CHECKS.md ]; then
  say_fail "no .gatefly/CHECKS.md — verify.sh has nothing to run" \
           "declare one real check: a \`\`\`check block holding your test/build/typecheck command"
else
  n_checks="$(grep -cE '^`{3,}check[ \t]*$' .gatefly/CHECKS.md 2>/dev/null || true)"
  n_checks="${n_checks:-0}"
  if [ "$n_checks" -eq 0 ]; then
    say_fail "CHECKS.md declares zero checks (an empty gate proves nothing)" \
             "add a \`\`\`check block with your real test/build command"
  elif grep -q 'EXAMPLE — replace me' .gatefly/CHECKS.md 2>/dev/null; then
    say_fail "CHECKS.md still contains the template placeholder — the gate is failing by design, not passing" \
             "replace the EXAMPLE block with your repo's real check"
  else
    say_ok "$n_checks check(s) declared in CHECKS.md"
  fi
fi

if [ -f .gatefly/.gitignore ] && grep -q 'last_run.json' .gatefly/.gitignore 2>/dev/null; then
  say_ok "the run receipt is gitignored (it's a local artifact, not source)"
else
  say_fail "last_run.json is not ignored — receipts will be committed as noise" \
           "echo last_run.json >> .gatefly/.gitignore"
fi

# --- Is the protocol reachable by an agent? ---
#
# Only a file some TOOL actually loads counts as a pointer. The first
# version of this check grepped every *.md in the repo, so it matched the
# kit's own documentation — including the CHECKS.md that ships with every
# fresh install — and reported "discoverable" for repos where nothing
# pointed anywhere. A check that passes for the wrong reason is worse than
# no check at all. .gatefly/ is excluded for exactly that reason.
pointer_file=""
for f in CLAUDE.md GEMINI.md CONVENTIONS.md .cursorrules \
         .github/copilot-instructions.md .cursor/rules/*.mdc \
         .clinerules .windsurfrules; do
  if [ -f "$f" ] && grep -qs 'gatefly/AGENTS\.md' "$f"; then
    pointer_file="$f"
    break
  fi
done

if [ -e AGENTS.md ]; then
  if diff -q AGENTS.md .gatefly/AGENTS.md >/dev/null 2>&1; then
    say_ok "AGENTS.md is discoverable at the repo root and in sync"
  else
    say_fail "root AGENTS.md has DRIFTED from .gatefly/AGENTS.md" \
             "diff AGENTS.md .gatefly/AGENTS.md — then re-sync, and declare a check so it can't drift again"
  fi
elif [ -n "$pointer_file" ]; then
  say_ok "$pointer_file points at .gatefly/AGENTS.md"
else
  say_fail "nothing makes the protocol discoverable to an agent" \
           "ln -s .gatefly/AGENTS.md AGENTS.md   (or add a pointer line to your CLAUDE.md/rules file)"
fi

echo ""
echo "-- rung 1: the local hook --"

hooks_path="$(git config core.hooksPath 2>/dev/null || true)"
chained=0
if [ -n "$hooks_path" ] && [ -f "$hooks_path/pre-commit" ]; then
  grep -q 'gatefly/verify.sh' "$hooks_path/pre-commit" 2>/dev/null && chained=1
fi
[ -f .husky/pre-commit ] && grep -q 'gatefly/verify.sh' .husky/pre-commit 2>/dev/null && chained=1
[ -f .git/hooks/pre-commit ] && grep -q 'gatefly/verify.sh' .git/hooks/pre-commit 2>/dev/null && chained=1

if [ "$hooks_path" = ".gatefly/hooks" ] && [ -x .gatefly/hooks/pre-commit ]; then
  say_ok "core.hooksPath = .gatefly/hooks and the pre-commit hook is executable"
elif [ "$chained" = "1" ]; then
  say_ok "the gate is chained into an existing pre-commit hook"
else
  say_fail "no pre-commit hook runs the gate — a failing gate won't stop a commit" \
           "git config core.hooksPath .gatefly/hooks   (or chain: bash \"\$(git rev-parse --show-toplevel)/.gatefly/verify.sh\" || exit 1)"
fi

echo ""
echo "-- rung 2: CI --"

ci_file=""
if [ -d .github/workflows ]; then
  ci_file="$(grep -rls -e 'gatefly/verify.sh' -e 'dropflyai/gatefly' .github/workflows 2>/dev/null | head -1 || true)"
fi
if [ -n "$ci_file" ]; then
  say_ok "a workflow runs the gate ($ci_file)"
  if grep -q 'attest' "$ci_file" 2>/dev/null; then
    if grep -q 'id-token: write' "$ci_file" 2>/dev/null; then
      say_ok "receipt attestation is enabled with the required id-token permission"
    else
      say_fail "the workflow attests but never grants 'id-token: write' — attestation will fail at runtime" \
               "add permissions: {id-token: write, attestations: write} to $ci_file"
    fi
  fi
else
  say_fail "no CI workflow runs the gate — nothing re-runs it outside your machine" \
           "add: - uses: dropflyai/gatefly@v2   (or copy .gatefly/ci/github-actions-verify.yml)"
fi

echo ""
echo "-- rung 3: branch protection --"

remote_url="$(git config --get remote.origin.url 2>/dev/null || true)"
slug=""
case "$remote_url" in
  *github.com[:/]*)
    slug="$(printf '%s' "$remote_url" | sed -e 's#.*github\.com[:/]##' -e 's#\.git$##')" ;;
esac

if [ -z "$slug" ]; then
  say_unk "not a GitHub remote — branch protection can't be inspected from here" \
          "if your host has required checks, verify the gate is one of them"
elif ! command -v gh >/dev/null 2>&1; then
  say_unk "gh CLI not installed — cannot read branch protection for $slug" \
          "install gh, then: gh api repos/$slug/branches/main/protection"
else
  branch="$(git symbolic-ref --quiet --short HEAD 2>/dev/null || echo main)"
  default_branch="$(gh repo view "$slug" --json defaultBranchRef --jq .defaultBranchRef.name 2>/dev/null || true)"
  [ -n "$default_branch" ] && branch="$default_branch"
  prot="$(gh api "repos/$slug/branches/$branch/protection" 2>/dev/null || true)"
  if [ -z "$prot" ]; then
    say_unk "could not read protection for $slug@$branch (no access, or none configured)" \
            "gh api repos/$slug/branches/$branch/protection"
  else
    if printf '%s' "$prot" | grep -q '"contexts"'; then
      say_ok "$branch requires status checks before merge"
    else
      say_fail "$branch has protection but requires NO status checks" \
               "add required_status_checks with your gate's job name (\"verify\")"
    fi
    if printf '%s' "$prot" | grep -qE '"enforce_admins"[^}]*"enabled"[[:space:]]*:[[:space:]]*true'; then
      say_ok "enforce_admins is ON — an admin cannot push past the gate"
    else
      say_fail "enforce_admins is OFF — any admin (in a solo/agent repo, everyone) can push straight past the gate" \
               "gh api -X PUT repos/$slug/branches/$branch/protection --input - (see the README's enforcement ladder)"
    fi
  fi
fi

echo ""
echo "-- the last run --"
if [ -f .gatefly/last_run.json ] && [ -f .gatefly/audit.sh ]; then
  if bash .gatefly/audit.sh >/dev/null 2>&1; then
    say_ok "the recorded run is FRESH (matches current checks and code)"
  else
    say_fail "the recorded run is STALE or FAILED — the last receipt doesn't certify this code" \
             "bash .gatefly/verify.sh   (then read bash .gatefly/audit.sh)"
  fi
else
  say_fail "no run receipt — nothing proves the gate has ever run here" \
           "bash .gatefly/verify.sh"
fi

echo ""
echo "========================================"
echo "RESULT: $OK ok, $FAILED failed, $UNKNOWN unknown"
if [ "$UNKNOWN" -gt 0 ]; then
  echo "($UNKNOWN item(s) could NOT be verified here and are not counted as passing.)"
fi
if [ "$FAILED" -gt 0 ]; then
  echo "Your gate is not fully wired. Each FAIL above prints its fix."
fi
echo "========================================"
[ "$FAILED" -eq 0 ]
