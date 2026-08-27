#!/usr/bin/env bash
# .gatefly/selftest/selftest.sh — proves the gate's own failure modes fail
# LOUDLY. Each mode builds a throwaway fixture repo, runs the real verify.sh
# against it, and asserts on the real exit code and output. Invoked by the
# ```check blocks in ../CHECKS.md, so this repo's own gate re-proves these
# properties on every run.
#
# The truncation and timeout modes are regression tests for two live
# bypasses found in adversarial review of the pre-1.0 kit:
#   - a literal ``` inside a check body ended the block early and SILENTLY
#     dropped every assertion after it (green run, nothing executed);
#   - a hung check blocked the commit path forever with no diagnostic.

set -uo pipefail
MODE="${1:?usage: selftest.sh <fail_first|truncation|timeout|green_and_audit|long_fence|dirty_drift|doctor|trend|every_line>}"
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
LOG="$(mktemp -d)"
trap 'rm -rf "$TMP" "$LOG"' EXIT

mkdir -p "$TMP/.gatefly"
cp "$KIT/verify.sh" "$KIT/audit.sh" "$TMP/.gatefly/"
git -C "$TMP" init -q
git -C "$TMP" -c user.email=selftest@gatefly.invalid -c user.name=selftest \
  commit -q --allow-empty -m fixture

run_verify() {
  (cd "$TMP" && bash .gatefly/verify.sh) > "$LOG/out.txt" 2>&1
  echo $?
}

die() { echo "SELFTEST[$MODE] FAILED: $1"; echo "--- verify.sh output ---"; cat "$LOG/out.txt" 2>/dev/null; exit 1; }

case "$MODE" in

  fail_first)
    # A fresh install must FAIL until a real check replaces the template
    # placeholder — a kit that arrives green has proven nothing.
    cp "$KIT/templates/CHECKS.template.md" "$TMP/.gatefly/CHECKS.md"
    rc=$(run_verify)
    [ "$rc" = "1" ] || die "expected exit 1 on the template placeholder, got $rc"
    ;;

  truncation)
    # A stray ``` inside a 3-backtick body must be an INTEGRITY FAIL, not a
    # silently truncated check. The assertion after the stray fence
    # (test -f on a file that doesn't exist) was the part that used to get
    # dropped while the run reported green.
    {
      printf '# fixture checks\n\n'
      printf '```check\n'
      printf '# writes markdown then asserts\n'
      printf 'cat > /dev/null <<MD\n'
      printf '```\n'
      printf 'MD\n'
      printf 'test -f THIS_FILE_DOES_NOT_EXIST\n'
      printf '```\n'
    } > "$TMP/.gatefly/CHECKS.md"
    rc=$(run_verify)
    [ "$rc" = "1" ] || die "expected exit 1, got $rc (a silent green here is the exact bug this guards)"
    grep -q "INTEGRITY FAIL" "$LOG/out.txt" || die "expected a loud INTEGRITY FAIL in the output"
    ;;

  timeout)
    # A hung check must FAIL loudly, naming the check, within the timeout —
    # never brick the commit path.
    {
      printf '# fixture checks\n\n'
      printf '```check\n'
      printf '# hangs-forever\n'
      printf 'sleep 30\n'
      printf '```\n'
    } > "$TMP/.gatefly/CHECKS.md"
    start=$SECONDS
    rc=$( (cd "$TMP" && GATEFLY_CHECK_TIMEOUT=2 bash .gatefly/verify.sh) > "$LOG/out.txt" 2>&1; echo $? )
    elapsed=$(( SECONDS - start ))
    [ "$rc" = "1" ] || die "expected exit 1 on a hung check, got $rc"
    grep -q "TIMEOUT" "$LOG/out.txt" || die "expected a TIMEOUT diagnostic naming the check"
    [ "$elapsed" -lt 20 ] || die "gate took ${elapsed}s — the timeout did not actually bound the run"
    ;;

  green_and_audit)
    # The honest path: a real passing check → exit 0, receipt written,
    # audit.sh says FRESH. Then weaken CHECKS.md after the run → audit.sh
    # must flip to STALE (exit 1). This is the receipt/audit pair working.
    {
      printf '# fixture checks\n\n'
      printf '```check\n'
      printf '# real assertion against the fixture repo\n'
      printf 'test -d .gatefly\n'
      printf '```\n'
    } > "$TMP/.gatefly/CHECKS.md"
    rc=$(run_verify)
    [ "$rc" = "0" ] || die "expected exit 0 on a real passing check, got $rc"
    [ -f "$TMP/.gatefly/last_run.json" ] || die "no run receipt written"
    (cd "$TMP" && bash .gatefly/audit.sh) > "$LOG/audit.txt" 2>&1 \
      || die "audit.sh should report FRESH right after a green run: $(cat "$LOG/audit.txt")"
    grep -q "FRESH" "$LOG/audit.txt" || die "expected FRESH verdict"
    printf '\n' >> "$TMP/.gatefly/CHECKS.md"   # tamper after the run
    if (cd "$TMP" && bash .gatefly/audit.sh) > "$LOG/audit2.txt" 2>&1; then
      die "audit.sh certified a receipt whose CHECKS.md changed after the run"
    fi
    grep -q "STALE" "$LOG/audit2.txt" || die "expected STALE verdict after tamper"
    ;;

  long_fence)
    # The documented escape hatch: a ````check block MAY contain a literal
    # ``` in its body. Proof the body runs PAST the inner fence: the line
    # after it is `false`, so the check must FAIL (exit 1) — under the old
    # parser that line was silently dropped and the run stayed green.
    {
      printf '# fixture checks\n\n'
      printf '````check\n'
      printf '# same heredoc shape as the truncation attack, legally fenced\n'
      printf 'cat > /dev/null <<MD\n'
      printf '```\n'
      printf 'MD\n'
      printf 'false\n'
      printf '````\n'
    } > "$TMP/.gatefly/CHECKS.md"
    rc=$(run_verify)
    [ "$rc" = "1" ] || die "expected exit 1 — the assertion after the inner fence must actually execute (got $rc)"
    grep -q "INTEGRITY FAIL" "$LOG/out.txt" && die "a well-formed long fence should parse, not INTEGRITY FAIL"
    ;;

  dirty_drift)
    # HEAD can't see edits that were never committed. A green run followed
    # by MORE uncommitted edits must flip the audit to STALE via the
    # worktree binding — before v1.1.0 this case still read FRESH.
    {
      printf '# fixture checks\n\n'
      printf '```check\n'
      printf '# real assertion against the fixture repo\n'
      printf 'test -d .gatefly\n'
      printf '```\n'
    } > "$TMP/.gatefly/CHECKS.md"
    rc=$(run_verify)
    [ "$rc" = "0" ] || die "expected exit 0 on a real passing check, got $rc"
    (cd "$TMP" && bash .gatefly/audit.sh) > "$LOG/audit.txt" 2>&1 \
      || die "audit.sh should report FRESH right after the run: $(cat "$LOG/audit.txt")"
    grep -q "FRESH" "$LOG/audit.txt" || die "expected FRESH verdict before the drift"
    echo "post-run edit, never committed" > "$TMP/drifted.txt"   # HEAD unchanged
    if (cd "$TMP" && bash .gatefly/audit.sh) > "$LOG/audit2.txt" 2>&1; then
      die "audit.sh certified a receipt after the working tree drifted (HEAD unchanged)"
    fi
    grep -q "STALE" "$LOG/audit2.txt" || die "expected STALE verdict after worktree drift"
    ;;

  doctor)
    # doctor audits the INSTALLATION. An unwired install must FAIL and name
    # what's missing; wiring those things must flip it. A doctor that
    # blesses a half-installed repo is worse than no doctor — it certifies
    # the exact "looks enforced, enforces nothing" state.
    cp "$KIT/doctor.sh" "$TMP/.gatefly/"
    cp "$KIT/AGENTS.md" "$TMP/.gatefly/"
    cp "$KIT/templates/CHECKS.template.md" "$TMP/template-checks.md"
    printf 'last_run.json\n' > "$TMP/.gatefly/.gitignore"
    {
      printf '# fixture checks\n\n'
      printf '```check\n'
      printf '# real assertion against the fixture repo\n'
      printf 'test -d .gatefly\n'
      printf '```\n'
    } > "$TMP/.gatefly/CHECKS.md"

    # Bare install: no hook, no CI, no root AGENTS.md, no receipt.
    (cd "$TMP" && bash .gatefly/doctor.sh) > "$LOG/doc1.txt" 2>&1
    rc=$?
    [ "$rc" = "1" ] || die "doctor exited $rc on a completely unwired install — expected 1"
    for want in "no pre-commit hook runs the gate" \
                "no CI workflow runs the gate" \
                "nothing makes the protocol discoverable" \
                "no run receipt"; do
      grep -qF "$want" "$LOG/doc1.txt" \
        || die "doctor did not report '$want':\n$(cat "$LOG/doc1.txt")"
    done
    # UNKNOWN must never be laundered into a pass: the fixture has no
    # remote, so branch protection is unknowable and must say so.
    grep -q "UNKNOWN" "$LOG/doc1.txt" || die "expected an UNKNOWN for branch protection (no remote in the fixture)"
    grep -q "not counted as passing" "$LOG/doc1.txt" || die "doctor must state that UNKNOWNs are not passes"

    # A repo that merely MENTIONS .gatefly/AGENTS.md in ordinary docs (the
    # shipped CHECKS.md does exactly this) must still FAIL discoverability —
    # regression test for a real false positive: doctor's first version
    # grepped every *.md and blessed every fresh install.
    cp "$TMP/template-checks.md" "$TMP/mentions-it.md"
    (cd "$TMP" && bash .gatefly/doctor.sh) > "$LOG/doc_fp.txt" 2>&1
    grep -qF "nothing makes the protocol discoverable" "$LOG/doc_fp.txt" \
      || die "a doc merely MENTIONING .gatefly/AGENTS.md was accepted as a pointer:\n$(cat "$LOG/doc_fp.txt")"
    rm -f "$TMP/mentions-it.md"

    # A real pointer in a file a tool actually loads must count.
    printf 'Before any build task, read .gatefly/AGENTS.md and follow it.\n' > "$TMP/CLAUDE.md"
    (cd "$TMP" && bash .gatefly/doctor.sh) > "$LOG/doc_ptr.txt" 2>&1
    grep -qF "CLAUDE.md points at .gatefly/AGENTS.md" "$LOG/doc_ptr.txt" \
      || die "a genuine pointer in CLAUDE.md was not recognised:\n$(cat "$LOG/doc_ptr.txt")"
    rm -f "$TMP/CLAUDE.md"

    # Now wire the three local rungs it CAN verify, and watch each flip.
    mkdir -p "$TMP/.gatefly/hooks"
    cp "$KIT/hooks/pre-commit" "$TMP/.gatefly/hooks/pre-commit"
    chmod +x "$TMP/.gatefly/hooks/pre-commit"
    git -C "$TMP" config core.hooksPath .gatefly/hooks
    cp "$TMP/.gatefly/AGENTS.md" "$TMP/AGENTS.md"
    mkdir -p "$TMP/.github/workflows"
    printf 'jobs:\n  verify:\n    steps:\n      - run: bash .gatefly/verify.sh\n' \
      > "$TMP/.github/workflows/gatefly.yml"
    (cd "$TMP" && bash .gatefly/verify.sh) > "$LOG/out.txt" 2>&1 \
      || die "fixture gate should pass: $(cat "$LOG/out.txt")"

    (cd "$TMP" && bash .gatefly/doctor.sh) > "$LOG/doc2.txt" 2>&1
    rc=$?
    [ "$rc" = "0" ] || die "doctor still failing after the local rungs were wired:\n$(cat "$LOG/doc2.txt")"
    for want in "core.hooksPath = .gatefly/hooks" \
                "a workflow runs the gate" \
                "AGENTS.md is discoverable" \
                "FRESH"; do
      grep -qF "$want" "$LOG/doc2.txt" \
        || die "doctor did not confirm '$want':\n$(cat "$LOG/doc2.txt")"
    done

    # And a placeholder CHECKS.md must be caught even though it parses.
    cp "$TMP/template-checks.md" "$TMP/.gatefly/CHECKS.md"
    (cd "$TMP" && bash .gatefly/doctor.sh) > "$LOG/doc3.txt" 2>&1
    [ "$?" = "1" ] || die "doctor blessed an install still carrying the template placeholder"
    grep -q "template placeholder" "$LOG/doc3.txt" || die "expected the placeholder to be named"
    ;;

  trend)
    # The coverage report must distinguish "the repo grew and the checks
    # didn't" from "the checks kept pace" — and must never fail a build.
    cp "$KIT/trend.sh" "$TMP/.gatefly/"
    fixture_commit() {
      git -C "$TMP" add -A
      git -C "$TMP" -c user.email=selftest@gatefly.invalid -c user.name=selftest \
        commit -q -m "$1"
    }
    {
      printf '# fixture checks\n\n'
      printf '```check\n'
      printf '# real\n'
      printf 'test -d .gatefly\n'
      printf '```\n'
    } > "$TMP/.gatefly/CHECKS.md"
    fixture_commit "declare a check"

    # Repo grows, CHECKS.md does not.
    for i in 1 2 3; do
      printf 'line %s\n%s\n' "$i" "$(printf 'x%.0s' $(seq 1 40))" > "$TMP/src$i.txt"
      fixture_commit "grow the repo $i"
    done

    out="$(cd "$TMP" && GATEFLY_TREND_LINES=3 GATEFLY_TREND_COMMITS=99 bash .gatefly/trend.sh)"
    rc=$?
    [ "$rc" = "0" ] || die "trend.sh must never fail a build; got exit $rc"
    printf '%s' "$out" | grep -q "SIGNAL:" \
      || die "expected a SIGNAL when the repo grew and CHECKS.md did not:\n$out"

    # The threshold must actually be READ, not decorative: same history,
    # a threshold above the churn, no signal.
    out_hi="$(cd "$TMP" && GATEFLY_TREND_LINES=999999 GATEFLY_TREND_COMMITS=999999 bash .gatefly/trend.sh)"
    printf '%s' "$out_hi" | grep -q "keeping pace" \
      || die "a threshold above the churn should NOT signal (is the threshold read?):\n$out_hi"

    # The checks catch up: the signal must clear.
    printf '\n```check\n# another real check\ntest -f .gatefly/CHECKS.md\n```\n' \
      >> "$TMP/.gatefly/CHECKS.md"
    fixture_commit "grow the checks"
    out2="$(cd "$TMP" && GATEFLY_TREND_LINES=3 GATEFLY_TREND_COMMITS=99 bash .gatefly/trend.sh)"
    printf '%s' "$out2" | grep -q "keeping pace" \
      || die "after CHECKS.md grew, the signal should clear:\n$out2"
    printf '%s' "$out2" | grep -q "checks declared now .............. 2" \
      || die "expected 2 declared checks after growth:\n$out2"

    # Churn inside .gatefly/ is the KIT changing, not the repo it guards.
    # From the just-cleared state, a LARGE kit-only commit must still read
    # as "keeping pace" — otherwise editing the gate would look like the
    # guarded code had grown, and every kit upgrade would cry wolf.
    seq 1 60 | sed 's/^/kit line /' > "$TMP/.gatefly/PRD_TO_PLAN.md"
    fixture_commit "edit the kit only, heavily"
    out_kit="$(cd "$TMP" && GATEFLY_TREND_LINES=3 GATEFLY_TREND_COMMITS=99 bash .gatefly/trend.sh)"
    printf '%s' "$out_kit" | grep -q "keeping pace" \
      || die "60 lines of KIT-only churn was counted as repo growth:\n$out_kit"

    # Markdown mode must emit a table and the advisory disclaimer.
    out_md="$(cd "$TMP" && bash .gatefly/trend.sh --markdown)"
    printf '%s' "$out_md" | grep -q "GateFly — check coverage" || die "markdown mode lost its heading"
    printf '%s' "$out_md" | grep -q "never fails a build" \
      || die "markdown mode must state that this is advisory"
    ;;

  every_line)
    # EVERY line of a check body counts, not just the last. Before v2.0.0
    # bodies ran as `bash -c`, so `false` followed by anything successful
    # reported PASS — including in this repo's own bash-syntax check.
    {
      printf '# fixture checks\n\n'
      printf '```check\n'
      printf '# first line fails, last line succeeds\n'
      printf 'false\n'
      printf 'true\n'
      printf '```\n'
    } > "$TMP/.gatefly/CHECKS.md"
    rc=$(run_verify)
    [ "$rc" = "1" ] || die "a body whose FIRST line fails reported pass (exit $rc) — the masking bug is back"
    grep -q "0 passed, 1 failed" "$LOG/out.txt" \
      || die "expected the check to be counted as failed:\n$(cat "$LOG/out.txt")"

    # The other half of the contract: legitimate bodies must NOT start
    # failing. These are the idioms that -u and pipefail would break, and
    # breaking them would teach people to bypass the gate — so they are
    # asserted, not assumed.
    {
      printf '# fixture checks\n\n'
      printf '```check\n'
      printf '# guarded miss, optional var, and a pipe into head\n'
      printf 'grep -q ZZZ_DOES_NOT_EXIST .gatefly/CHECKS.md || echo "handled, not fatal"\n'
      printf 'echo "optional=${GATEFLY_NOT_SET_ANYWHERE:-}"\n'
      printf 'yes | head -2 > /dev/null\n'
      printf 'true\n'
      printf '```\n'
    } > "$TMP/.gatefly/CHECKS.md"
    rc=$(run_verify)
    [ "$rc" = "0" ] || die "a legitimate body failed (exit $rc) — over-strict flags cause false failures:\n$(cat "$LOG/out.txt")"
    ;;

  staged_only)
    # git commits the INDEX. Before v2.0.0 the hook ran the gate against the
    # WORKING TREE, so staging a broken file and fixing it on disk produced a
    # green gate on code that was never run. The hook must refuse to certify
    # what it cannot verify — and must never modify the user's files doing it.
    cp "$KIT/hooks/pre-commit" "$TMP/.gatefly/hooks/pre-commit" 2>/dev/null \
      || { mkdir -p "$TMP/.gatefly/hooks"; cp "$KIT/hooks/pre-commit" "$TMP/.gatefly/hooks/pre-commit"; }
    chmod +x "$TMP/.gatefly/hooks/pre-commit"
    git -C "$TMP" config core.hooksPath .gatefly/hooks
    gc() { git -C "$TMP" -c user.email=selftest@gatefly.invalid -c user.name=selftest "$@"; }
    {
      printf '# fixture checks\n\n'
      printf '```check\n'
      printf '# the real check\n'
      printf 'bash subject.sh\n'
      printf '```\n'
    } > "$TMP/.gatefly/CHECKS.md"
    printf 'exit 0\n' > "$TMP/subject.sh"
    printf 'wip\n' > "$TMP/notes.txt"
    gc add -A >/dev/null 2>&1
    gc commit -q -m baseline >/dev/null 2>&1 || die "fixture baseline commit failed"
    base_n="$(gc rev-list --count HEAD)"

    # Stage broken, fix on disk — the exact reproduction.
    printf 'exit 1\n' > "$TMP/subject.sh"
    gc add subject.sh >/dev/null 2>&1
    printf 'exit 0\n' > "$TMP/subject.sh"
    printf 'PRECIOUS WIP\n' >> "$TMP/notes.txt"
    before="$(shasum "$TMP/subject.sh" "$TMP/notes.txt" | shasum)"

    gc commit -m "must be refused" > "$LOG/h1.txt" 2>&1
    [ "$(gc rev-list --count HEAD)" = "$base_n" ] \
      || die "a commit was created whose staged content the gate never ran:\n$(cat "$LOG/h1.txt")"
    grep -q "cannot verify what you are committing" "$LOG/h1.txt" \
      || die "expected the hook to say it cannot verify the commit:\n$(cat "$LOG/h1.txt")"

    # And it must have touched NOTHING. The first attempt at this fix stashed
    # for the user and destroyed an on-disk edit; refusing is the honest
    # failure, and this assertion is what keeps it honest.
    after="$(shasum "$TMP/subject.sh" "$TMP/notes.txt" | shasum)"
    [ "$before" = "$after" ] || die "the hook MODIFIED the working tree (data loss risk)"
    [ "$(cat "$TMP/subject.sh")" = "exit 0" ] || die "the on-disk fix was lost"
    grep -q "PRECIOUS WIP" "$TMP/notes.txt" || die "unstaged work was lost"

    # The documented escape hatch runs anyway, labelled honestly.
    GATEFLY_ALLOW_DIRTY=1 gc commit -m "dirty allowed" > "$LOG/h2.txt" 2>&1
    [ "$(gc rev-list --count HEAD)" = "$((base_n + 1))" ] \
      || die "GATEFLY_ALLOW_DIRTY=1 did not allow the commit:\n$(cat "$LOG/h2.txt")"
    grep -q "does not certify the commit" "$LOG/h2.txt" \
      || die "the dirty escape hatch must say the result does not certify the commit"

    # With everything staged the gate is authoritative again: bad blocked...
    printf 'exit 1\n' > "$TMP/subject.sh"
    gc add -A >/dev/null 2>&1
    gc commit -m "all staged, broken" > "$LOG/h3.txt" 2>&1
    [ "$(gc rev-list --count HEAD)" = "$((base_n + 1))" ] \
      || die "a failing gate did not block a fully-staged commit:\n$(cat "$LOG/h3.txt")"
    # ...and good allowed.
    printf 'exit 0\n' > "$TMP/subject.sh"
    gc add -A >/dev/null 2>&1
    gc commit -m "all staged, good" > "$LOG/h4.txt" 2>&1
    [ "$(gc rev-list --count HEAD)" = "$((base_n + 2))" ] \
      || die "a passing gate blocked a clean commit:\n$(cat "$LOG/h4.txt")"
    [ "$(gc show HEAD:subject.sh)" = "exit 0" ] || die "the wrong content was committed"
    ;;

  *)
    echo "unknown selftest mode: $MODE"; exit 1 ;;
esac

echo "SELFTEST[$MODE] OK"
