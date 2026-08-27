#!/usr/bin/env bash
# GateFly installer — copies the kit into a target repo and wires the gate,
# refusing to silently clobber anything that's already there.
#
# Usage:
#   bash install.sh /path/to/your/repo
#   bash install.sh /path/to/your/repo --force        # overwrite an existing .gatefly/
#   bash install.sh /path/to/your/repo --skip-hooks   # copy files, don't touch core.hooksPath
#
# What it will NOT do silently:
#   - overwrite an existing .gatefly/ (needs --force)
#   - change core.hooksPath if your repo already sets one (husky, .husky,
#     custom hooks) — it prints chaining instructions instead
#   - claim success: the last step tells you to run verify.sh and see it
#     FAIL, because a fresh gate that passes has proven nothing.

set -uo pipefail

for dep in git python3; do
  command -v "$dep" >/dev/null 2>&1 || {
    echo "GATEFLY: required dependency '$dep' not found on PATH."
    echo "GateFly requires: bash 3.2+, python3, git (macOS, Linux, WSL)."
    exit 2
  }
done

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="${1:-}"
FORCE=0
SKIP_HOOKS=0
for arg in "${@:2}"; do
  case "$arg" in
    --force) FORCE=1 ;;
    --skip-hooks) SKIP_HOOKS=1 ;;
    *) echo "unknown flag: $arg"; exit 2 ;;
  esac
done

if [[ -z "$TARGET" ]]; then
  echo "usage: bash install.sh /path/to/your/repo [--force] [--skip-hooks]"
  exit 2
fi
if ! git -C "$TARGET" rev-parse --show-toplevel >/dev/null 2>&1; then
  echo "GATEFLY: '$TARGET' is not a git repository. Run 'git init' there first —"
  echo "the gate wires into git hooks and records git state in its receipts."
  exit 2
fi
TARGET="$(git -C "$TARGET" rev-parse --show-toplevel)"

if [[ -e "$TARGET/.gatefly" && "$FORCE" != "1" ]]; then
  echo "GATEFLY: $TARGET/.gatefly already exists — refusing to overwrite."
  echo "Re-run with --force to overwrite it (your CHECKS.md and TASK_LOG.md"
  echo "there would be replaced with fresh templates — back them up first)."
  exit 2
fi

echo "Installing GateFly into: $TARGET"
mkdir -p "$TARGET/.gatefly/hooks" "$TARGET/.gatefly/ci"
cp "$SRC/.gatefly/AGENTS.md"        "$TARGET/.gatefly/AGENTS.md"
cp "$SRC/.gatefly/PRD_TO_PLAN.md"   "$TARGET/.gatefly/PRD_TO_PLAN.md"
cp "$SRC/.gatefly/verify.sh"        "$TARGET/.gatefly/verify.sh"
cp "$SRC/.gatefly/audit.sh"         "$TARGET/.gatefly/audit.sh"
cp "$SRC/.gatefly/doctor.sh"        "$TARGET/.gatefly/doctor.sh"
cp "$SRC/.gatefly/trend.sh"         "$TARGET/.gatefly/trend.sh"
cp "$SRC/.gatefly/.gitignore"       "$TARGET/.gatefly/.gitignore"
cp "$SRC/.gatefly/hooks/pre-commit" "$TARGET/.gatefly/hooks/pre-commit"
cp "$SRC/.gatefly/ci/github-actions-verify.yml" "$TARGET/.gatefly/ci/github-actions-verify.yml"
cp "$SRC/.gatefly/templates/CHECKS.template.md"   "$TARGET/.gatefly/CHECKS.md"
cp "$SRC/.gatefly/templates/TASK_LOG.template.md" "$TARGET/.gatefly/TASK_LOG.md"
cp "$SRC/VERSION" "$TARGET/.gatefly/VERSION"
chmod +x "$TARGET/.gatefly/verify.sh" "$TARGET/.gatefly/audit.sh" \
         "$TARGET/.gatefly/doctor.sh" "$TARGET/.gatefly/trend.sh" \
         "$TARGET/.gatefly/hooks/pre-commit"
echo "  kit copied (.gatefly/, CHECKS.md and TASK_LOG.md are fresh templates)"

# ---- Hook wiring: never clobber an existing hook setup silently. ----
HOOK_NOTE=""
if [[ "$SKIP_HOOKS" == "1" ]]; then
  HOOK_NOTE="skipped (--skip-hooks): wire the gate into your existing hooks yourself —
  add 'bash .gatefly/verify.sh || exit 1' to your pre-commit hook."
else
  EXISTING_HOOKSPATH="$(git -C "$TARGET" config core.hooksPath || true)"
  HUSKY=0
  [[ -d "$TARGET/.husky" ]] && HUSKY=1
  grep -qs '"husky"' "$TARGET/package.json" 2>/dev/null && HUSKY=1

  if [[ -n "$EXISTING_HOOKSPATH" && "$EXISTING_HOOKSPATH" != ".gatefly/hooks" ]]; then
    HOOK_NOTE="NOT wired — core.hooksPath is already '$EXISTING_HOOKSPATH'.
  Setting it to .gatefly/hooks would silently disable EVERY hook you have
  there. Chain instead: add this line to $EXISTING_HOOKSPATH/pre-commit:
      bash \"\$(git rev-parse --show-toplevel)/.gatefly/verify.sh\" || exit 1"
  elif [[ "$HUSKY" == "1" ]]; then
    HOOK_NOTE="NOT wired — this repo uses husky, and husky's prepare script
  resets core.hooksPath on the next 'npm install', which would silently
  disarm the gate. Chain instead: add this line to .husky/pre-commit:
      bash \"\$(git rev-parse --show-toplevel)/.gatefly/verify.sh\" || exit 1"
  else
    # No hooksPath set. Warn if real hooks exist in .git/hooks that would
    # stop firing once hooksPath redirects lookups away from them.
    ACTIVE_LEGACY="$(find "$TARGET/.git/hooks" -maxdepth 1 -type f ! -name '*.sample' 2>/dev/null | head -5)"
    git -C "$TARGET" config core.hooksPath .gatefly/hooks
    HOOK_NOTE="wired (core.hooksPath = .gatefly/hooks)"
    if [[ -n "$ACTIVE_LEGACY" ]]; then
      HOOK_NOTE="$HOOK_NOTE
  WARNING: these existing hooks in .git/hooks will NO LONGER FIRE (hooksPath
  redirects all hook lookups):
$(echo "$ACTIVE_LEGACY" | sed 's/^/      /')
  Move them into .gatefly/hooks/ (chaining inside pre-commit) to keep them."
    fi
  fi
fi
echo "  hooks: $HOOK_NOTE"

cat <<NEXT

Done copying. GateFly is NOT proven live yet — finish these steps:

1. PROVE THE GATE IS WIRED (fail-first):
     cd "$TARGET" && bash .gatefly/verify.sh
   It MUST fail — the template CHECKS.md fails deliberately. That failure
   is the proof the gate runs. A fresh install that passes is miswired.

2. Declare one REAL check (your test/build/typecheck command) in
   .gatefly/CHECKS.md, then re-run verify.sh and watch it flip to a real pass.

3. Make AGENTS.md discoverable: copy or symlink .gatefly/AGENTS.md to your
   repo root as AGENTS.md (the cross-tool convention), or add a pointer line
   to your existing root instruction file (CLAUDE.md etc.):
     "Also read .gatefly/AGENTS.md before any build/engineering task."

4. CI (the enforcement that can't be bypassed locally). One step:
     - uses: dropflyai/gatefly@v2
   or copy the template:
     cp .gatefly/ci/github-actions-verify.yml .github/workflows/gatefly-verify.yml
   then require the "verify" check in branch protection — INCLUDING
   "enforce for administrators" — per the README's enforcement ladder.

5. When you think you're done, ask something other than yourself:
     bash .gatefly/doctor.sh
   It audits the INSTALLATION — hook wired, CI present, branch protection
   on, checks real — and prints the fix for anything that isn't.
NEXT
