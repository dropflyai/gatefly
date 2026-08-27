#!/usr/bin/env bash
# Reproduce GateFly's two v1 defects, and watch v2 refuse them.
#   bash repro.sh v1    # the frozen, defective major
#   bash repro.sh v2    # the fix
set -uo pipefail
REF="${1:?usage: repro.sh v1|v2}"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
git clone -q --depth 1 --branch "$REF" https://github.com/dropflyai/gatefly.git "$W/kit" 2>/dev/null
mkdir -p "$W/repo"; cd "$W/repo"
git init -q .
gc() { git -c user.email=r@r.invalid -c user.name=repro "$@"; }
gc commit -q --allow-empty -m init
bash "$W/kit/install.sh" . >/dev/null 2>&1
printf 'exit 0\n' > suite.sh
printf '```check\n# our test suite\nbash suite.sh\n```\n' > .gatefly/CHECKS.md
gc add -A; gc commit -q -m baseline

echo "=== gatefly@$REF ==="
echo ""
echo "── DEFECT 1 — a check whose FIRST line fails ──"
printf '```check\n# lint, then test\nfalse\ntrue\n```\n' > .gatefly/CHECKS.md
bash .gatefly/verify.sh > "$W/v.txt" 2>&1; code=$?
grep -E "^RESULT" "$W/v.txt" | sed 's/^/   /'
if [ "$code" = "0" ]; then echo "   gate exit 0 — THE FAILING LINE WAS MASKED"
else echo "   gate exit $code — the failing line was caught"; fi

echo ""
echo "── DEFECT 2 — stage broken code, fix it only on disk ──"
printf '```check\n# our test suite\nbash suite.sh\n```\n' > .gatefly/CHECKS.md
gc add -A; gc commit -q -m checks --no-verify
printf 'exit 1\n' > suite.sh; gc add suite.sh    # stage the BROKEN suite
printf 'exit 0\n' > suite.sh                     # "fix" it only in your editor
before="$(gc rev-list --count HEAD)"
gc commit -m "ship it" > "$W/c.txt" 2>&1
after="$(gc rev-list --count HEAD)"
if [ "$after" = "$before" ]; then
  echo "   commit REFUSED:"
  grep -E "COMMIT BLOCKED|cannot verify" "$W/c.txt" | head -1 | sed 's/^/     /'
else
  echo "   commit ALLOWED — and HEAD now contains: $(gc show HEAD:suite.sh)"
  echo "     (the gate reported PASS on a file that was never the file being committed)"
fi
