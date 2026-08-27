# Checks — gatefly (this repo gates itself)

`.gatefly/verify.sh` reads this file and runs every declared check from the
repo root. This is GateFly's OWN gate: the selftests below re-prove, on every
commit and every CI run, that the gate's failure modes fail loudly — fresh
installs fail-first, fence truncation is refused, hung checks time out, and
the receipt/audit pair detects tampering.

Adopters: do NOT copy this file — `install.sh` gives you a fresh
`CHECKS.md` from `templates/CHECKS.template.md`. These checks are only
meaningful in the gatefly repo itself.

```check
# bash-syntax: every shipped script parses
bash -n .gatefly/verify.sh
bash -n .gatefly/audit.sh
bash -n .gatefly/hooks/pre-commit
bash -n .gatefly/selftest/selftest.sh
bash -n .gatefly/trend.sh
bash -n .gatefly/doctor.sh
bash -n docs/incidents/repro-2026-08-26.sh
bash -n install.sh
```

```check
# selftest fail-first: a fresh install (template placeholder) must FAIL
bash .gatefly/selftest/selftest.sh fail_first
```

```check
# selftest truncation: stray fence in a body = loud INTEGRITY FAIL, never silent green
bash .gatefly/selftest/selftest.sh truncation
```

```check
# selftest timeout: a hung check fails loudly within GATEFLY_CHECK_TIMEOUT
bash .gatefly/selftest/selftest.sh timeout
```

```check
# selftest receipt+audit: green run -> FRESH; tampered CHECKS.md -> STALE
bash .gatefly/selftest/selftest.sh green_and_audit
```

```check
# selftest long-fence: ````check bodies may contain literal ``` and still fully execute
bash .gatefly/selftest/selftest.sh long_fence
```

```check
# selftest dirty-drift: uncommitted post-run edits flip the audit to STALE
bash .gatefly/selftest/selftest.sh dirty_drift
```

```check
# root AGENTS.md stays byte-identical to the kit's copy
diff -q AGENTS.md .gatefly/AGENTS.md
```

```check
# action.yml: every inputs./steps. expression resolves (an undeclared one is a silent no-op)
python3 .gatefly/selftest/action_lint.py
```

```check
# selftest every-line: a body's FIRST failing line counts, and legitimate bodies still pass
bash .gatefly/selftest/selftest.sh every_line
```

```check
# selftest staged-only: the hook refuses to certify an unverified index, and touches nothing
bash .gatefly/selftest/selftest.sh staged_only
```

```check
# selftest doctor: an unwired install FAILs by name, wiring flips it, UNKNOWN is never a pass
bash .gatefly/selftest/selftest.sh doctor
```

```check
# selftest trend: signals when the repo outgrows the checks, reads its thresholds, excludes the kit
bash .gatefly/selftest/selftest.sh trend
```

```check
# install.sh ships every executable the kit documents
for f in verify.sh audit.sh doctor.sh trend.sh; do
  grep -q "cp \"\$SRC/.gatefly/$f\"" install.sh || { echo "install.sh never copies $f"; exit 1; }
done
echo "installer copies verify.sh, audit.sh, doctor.sh, trend.sh"
```

```check
# VERSION is stamped and the CHANGELOG has an entry for it
test -s VERSION
grep -q "^## v$(cat VERSION)" CHANGELOG.md
```
