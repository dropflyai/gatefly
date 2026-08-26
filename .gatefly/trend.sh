#!/usr/bin/env bash
# .gatefly/trend.sh — is the gate keeping up with the repo?
#
# The one thing GateFly cannot mechanically force is that CHECKS.md GROWS.
# An agent is told to promote every re-runnable increment check into it,
# but a repo can accumulate thousands of lines while its check file sits at
# whatever was declared on day one — and every run stays green, because the
# checks that exist really do pass. Nothing is lying; the gate is just
# shrinking relative to the thing it guards.
#
# So this is a REPORT, deliberately not a check:
#
#   Exit 0 always (except 2 on a missing environment). It never fails a
#   build, and it must never be wired into CHECKS.md as a gate. A coverage
#   floor you can satisfy by adding `true` as a check is worse than no
#   floor at all — it converts a judgment call into a number to game, and
#   this kit already refuses green-by-default checks (README, "What
#   GateFly does NOT solve"). The number goes in front of a human at
#   review time; the human decides.
#
# Usage: bash .gatefly/trend.sh            # human-readable
#        bash .gatefly/trend.sh --markdown # for a PR/job summary

set -uo pipefail

for dep in git; do
  command -v "$dep" >/dev/null 2>&1 || { echo "GATEFLY: '$dep' not found."; exit 2; }
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 2

MD=0
[ "${1:-}" = "--markdown" ] && MD=1

CHECKS=".gatefly/CHECKS.md"
count_checks() { grep -cE '^`{3,}check[ \t]*$' 2>/dev/null || true; }

now_count="$( [ -f "$CHECKS" ] && count_checks < "$CHECKS" || echo 0 )"
now_count="${now_count:-0}"

emit() { if [ "$MD" = "1" ]; then echo "$1"; else echo "$2"; fi; }

if [ "$MD" = "1" ]; then
  echo "### GateFly — check coverage"
  echo ""
else
  echo "========================================"
  echo "GATEFLY — check-coverage trend"
  echo "========================================"
  echo ""
fi

# --- History is required, and a shallow clone genuinely doesn't have it. ---
# CI checkouts default to depth 1, so this is the common case, not an edge
# case. Say so instead of reporting zeros that look like "no churn".
shallow="$(git rev-parse --is-shallow-repository 2>/dev/null || echo unknown)"
head_ok="$(git rev-parse --quiet --verify HEAD >/dev/null 2>&1 && echo yes || echo no)"

if [ "$head_ok" != "yes" ]; then
  emit "UNKNOWN — no commits yet, so there is no trend to measure." \
       "UNKNOWN: no commits yet, so there is no trend to measure."
  echo ""
  emit "\`$now_count\` check(s) declared." "$now_count check(s) declared."
  exit 0
fi

if [ "$shallow" = "true" ]; then
  emit "**UNKNOWN — shallow clone.** Git history isn't present, so churn since the last \`CHECKS.md\` change can't be measured. In GitHub Actions add \`fetch-depth: 0\` to \`actions/checkout\`." \
       "UNKNOWN: shallow clone — no history to measure against.
         fix: actions/checkout with fetch-depth: 0 (CI defaults to depth 1)"
  echo ""
  emit "\`$now_count\` check(s) declared right now." "$now_count check(s) declared right now."
  exit 0
fi

last_sha="$(git log -1 --format=%H -- "$CHECKS" 2>/dev/null || true)"

if [ -z "$last_sha" ]; then
  emit "**UNKNOWN** — \`$CHECKS\` has no commit history here (never committed?). $now_count check(s) declared." \
       "UNKNOWN: $CHECKS has no commit history here (never committed?).
         $now_count check(s) declared."
  exit 0
fi

last_date="$(git log -1 --format=%ad --date=short "$last_sha" 2>/dev/null || echo '?')"
last_epoch="$(git log -1 --format=%ct "$last_sha" 2>/dev/null || echo 0)"
now_epoch="$(date +%s)"
days=$(( (now_epoch - last_epoch) / 86400 ))

# Churn OUTSIDE .gatefly/ since the check file last changed. The kit's own
# files don't count as repo growth — otherwise editing the gate would look
# like the code it guards had grown.
commits="$(git rev-list --count "$last_sha"..HEAD 2>/dev/null || echo 0)"
stat="$(git diff --shortstat "$last_sha"..HEAD -- . ':(exclude).gatefly' 2>/dev/null || true)"
files="$(printf '%s' "$stat" | grep -oE '[0-9]+ file' | grep -oE '[0-9]+' || echo 0)"
ins="$(printf '%s' "$stat" | grep -oE '[0-9]+ insertion' | grep -oE '[0-9]+' || echo 0)"
dels="$(printf '%s' "$stat" | grep -oE '[0-9]+ deletion' | grep -oE '[0-9]+' || echo 0)"
files="${files:-0}"; ins="${ins:-0}"; dels="${dels:-0}"
churn=$(( ins + dels ))

# What the file looked like the last time it changed, and one step before —
# so "it changed" can be distinguished from "it GREW".
prev_count="$(git show "$last_sha^:$CHECKS" 2>/dev/null | count_checks || echo "")"
prev_count="${prev_count:-}"

if [ "$MD" = "1" ]; then
  echo "| | |"
  echo "|---|---|"
  echo "| checks declared | **$now_count** |"
  echo "| \`CHECKS.md\` last changed | \`${last_sha:0:9}\` · $last_date ($days days ago) |"
  echo "| since then, outside \`.gatefly/\` | $commits commit(s), $files file(s), +$ins/-$dels |"
  echo ""
else
  echo "  checks declared now .............. $now_count"
  if [ -n "$prev_count" ] && [ "$prev_count" != "$now_count" ]; then
    echo "  (was $prev_count before ${last_sha:0:9})"
  fi
  echo "  CHECKS.md last changed .......... ${last_sha:0:9} on $last_date ($days days ago)"
  echo "  since then, outside .gatefly/ ... $commits commit(s), $files file(s), +$ins/-$dels"
  echo ""
fi

# --- The signal. Thresholds are explicit, overridable, and advisory. ---
LINES_T="${GATEFLY_TREND_LINES:-2000}"
COMMITS_T="${GATEFLY_TREND_COMMITS:-50}"

if [ "$churn" -ge "$LINES_T" ] || [ "$commits" -ge "$COMMITS_T" ]; then
  emit "**Worth a look.** The repo moved $churn line(s) across $commits commit(s) without \`CHECKS.md\` changing. If any of that work is re-runnable, it probably deserves a check. (Thresholds: \`GATEFLY_TREND_LINES=$LINES_T\`, \`GATEFLY_TREND_COMMITS=$COMMITS_T\` — advisory, never a build failure.)" \
       "SIGNAL: the repo moved $churn line(s) across $commits commit(s) with no
        change to CHECKS.md. If any of that is re-runnable, it deserves a check.
        (thresholds GATEFLY_TREND_LINES=$LINES_T GATEFLY_TREND_COMMITS=$COMMITS_T;
         advisory only — this never fails a build)"
else
  emit "The check file is keeping pace with the repo ($churn line(s) since it last changed)." \
       "OK: the check file is keeping pace ($churn line(s) of churn since it last changed)."
fi

if [ "$MD" = "1" ]; then
  echo ""
  echo "<sub>Advisory. GateFly never fails a build for check coverage — a floor you can satisfy with a green-by-default check is worse than none.</sub>"
fi
exit 0
