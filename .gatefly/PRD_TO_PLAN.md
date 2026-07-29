# PRD → Gated Increment Plan (procedure)

> Invoked deliberately, not part of the default brief every agent reads.
> Use this when the task is specifically "turn this PRD/roadmap doc into a
> gated increment plan" — not for already-scoped work, which just follows
> `AGENTS.md` directly.
>
> This is a PROCEDURE an agent follows, not a deterministic parser. Sizing
> increments and detecting missing acceptance criteria are judgment calls —
> the same kind `AGENTS.md` §1 already asks of you for any task. What stays
> mechanical is everything downstream: every increment this produces still
> terminates in a `​```check` block that `verify.sh` runs exactly like any
> other. Judgment is upstream of the gate; the gate stays dumb.

## Output contract

- Writes `.gatefly/INCREMENT_PLAN.md`. Never writes directly into
  `.gatefly/TASK_LOG.md` (or a repo's own tracker) — that requires a
  human review step (see "What happens after," below).
- One row per increment. Every row has EITHER a concrete e2e check, OR is
  marked `NEEDS-CLARIFICATION` with the specific ambiguity stated in one
  sentence, OR is marked `N/A` with the specific reason it isn't a build item
  (see step 3). Zero rows are allowed to be silently blank on this.

## Procedure

**1. Intake.** Identify the PRD's top-level sections. For each one, classify
its task-type against `AGENTS.md` §2's table (UI change / API change / CLI /
scheduled job / notification-emitting / deploy claim / etc.) — PRD sections
rarely share one type, so do this per section, not once for the whole doc.

**2. Section walk — find the right grain.** The natural increment unit is
usually the numbered or bulleted **sub-requirement inside a section**, not
the whole section (too big — an epic, not an increment) and not individual
prose clauses (too small — no independent, user-observable outcome). Where a
PRD already gives you pre-chunked units — a locked-decisions table, a
feature-matrix, a per-row status column — treat each row as (up to) one
increment directly; that structure is doing your sizing for you. Where it's
unstructured prose, look for a single bullet or sentence that's actually
bundling multiple independent capabilities (e.g. one bullet that says
"extract from a Google Business link, or a website URL, or a social URL" is
three different integrations with three different failure modes — split by
source, not by bullet). Conversely, fold a clause that's a *constraint* on
another requirement (a validation rule, a formatting note) into the
increment it qualifies rather than promoting it to its own row — it has no
standalone e2e check.

*State-machine grain.* When a PRD describes something as a small number of
named, mutually exclusive states (a "Building / Preview / Editing / Live"
editor, a draft/pending/active status), each state is usually its own
increment, not one increment for "the state machine" and not one per
transition. The tell: does the PRD (or a sibling contract doc) already treat
each state as independently shippable — different build phases, different
owners, different risk — rather than one atomic feature? If so, that's
independent evidence the states are correctly grained as separate increments
already, not a sign you're over-splitting. Each state's e2e check should
assert what's observably true *in* that state (what's interactive, what's
locked, what renders), not the transition into it — transitions between
states, if they have their own behavior worth verifying, can be their own
increment on top.

*Cross-cutting mechanism vs. its state gates.* Don't confuse a mechanism
(e.g. "the AI chat editor") with the access-control state that unlocks it
(e.g. "paid users can use it"). If a PRD's state description says a
capability's *internals* belong to one increment and *whether the state gate
gives you access to it* is a separate, already-covered increment elsewhere,
don't re-verify the gate twice — say explicitly which row owns which
assertion.

**3. Acceptance-criteria check, per candidate increment.** Does the PRD state
or clearly imply a concrete, observable pass condition? 
- **Yes** → continue to step 4.
- **No** → do **not** invent one. Mark the row `NEEDS-CLARIFICATION` with the
  specific gap named (e.g. "states question *categories* but not exact
  copy/widget/validation — can't derive a UI check from this alone"). Give it
  no priority and no e2e check.
- **Exception — cosmetic-only ambiguity.** If the only unknown is pure
  presentation with no behavioral consequence (exact label wording, say) and
  guessing wrong only costs a copy edit — not a rebuild, and not a wrong
  e2e-check target — it's fine to proceed with a stated assumption
  ("assumed X, confirm with [owner]") rather than blocking on it. The test:
  if guessing wrong would change *what the e2e check even verifies*, flag it;
  if it only changes cosmetics, proceed and disclose the assumption inline.
- **`N/A` — a distinct disposition from `NEEDS-CLARIFICATION`.** Some PRD
  content is genuinely not a build item at all: an explicit non-goals/
  out-of-scope list, a capability the PRD's own status column marks as
  already shipped and merely confirmed-not-stale, or something the PRD
  itself defers to later with a stated reason (not an open question — a
  closed one). None of these are ambiguous, so don't mark them
  `NEEDS-CLARIFICATION` (that label means "can't derive a check because the
  PRD doesn't say enough" — the opposite of these cases, where the PRD says
  plenty, it just isn't asking for a build). Mark these rows `N/A`, still
  include them (per the "at least one row per top-level section" rule — a
  section can be legitimately covered by a single N/A row), and state the
  one-line reason it's N/A rather than leaving it to be inferred.

**4. Derive the e2e check.** For every increment that passed step 3, state
its check using the SAME decision table already in `AGENTS.md` §2 — that
file is the single normative copy this procedure travels with; the spec doc
is design history, not a second source of truth, so don't cross-reference
it here — do not invent a new verification taxonomy. Map the increment's
task-type from step 1 onto that table's rows
(UI → real browser session + DOM read-back after interaction; API → real
HTTP request against a running instance; etc.) and write the one-sentence
check the way that table's own examples are phrased.

**5. Carry forward the PRD's own signal, don't re-derive it.**
- A PRD status/progress column (✅ done / ⚠️ partial / ❌ not built) → carry
  as a "starting state" note on the row. Don't re-verify something the PRD
  itself already says exists.
- Explicit dependencies the PRD states itself (increment B is gated on
  decision D from increment A) → preserve as increment ordering. Don't infer
  new dependencies that aren't actually written.
- A PRD's own decision log (locked vs. still-open items) → maps directly to
  which increments can proceed without a check-in first.
- Drop: prioritization scoring frameworks (row order in the output already
  encodes priority — don't add a second, competing priority signal) and any
  narrative/background context that applies to every row equally (state it
  once at the top of the output, don't repeat it per increment).

**6. Write `.gatefly/INCREMENT_PLAN.md` and stop.** Table columns:
`PRD Section | Increment | Task-Type | Starting State | e2e Check | Notes`
(`Notes` carries `NEEDS-CLARIFICATION` + reason, `N/A` + reason, dependency
refs, or stated cosmetic assumptions). Do not write into `TASK_LOG.md`. Do
not start implementing any increment as part of this procedure — ingestion
produces a plan, it does not execute it.

## Promotion — what happens after ingestion

A human (or a separate review pass) reads `INCREMENT_PLAN.md` and decides
what gets promoted into a real tracker. This step has its own procedure,
because "copy the good rows over" is exactly the kind of task that looks
too simple to need one and then silently drops or corrupts a row anyway.

**Inputs required before promotion starts:** the increment plan, AND an
explicit accepted-row list (by PRD section + short title, matching this
procedure's own identification convention). **Never invent the accept/reject
decision yourself.** If no explicit accepted-list has been given — nobody
has actually reviewed the plan yet — refuse to promote and say so; "it looks
reasonable to me" is not a review.

**Procedure:**
1. Read the increment plan in full, and read the TARGET tracker file's
   actual current header/schema/existing rows first — don't assume it's
   `TASK_LOG.md`'s exact 4-column shape; a repo may have its own tracker
   with a different schema (per `AGENTS.md` §5, an existing repo convention
   takes priority over this kit's own `TASK_LOG.md`).
2. Never promote a row marked `NEEDS-CLARIFICATION` or `N/A` unless the
   accepted-list explicitly overrides that classification — and if it does,
   note the override in the promoted row so it stays traceable that a
   flagged item was promoted anyway, not silently reclassified.
3. For a partially-flagged row (part ready, part flagged — e.g. one PRD row
   that split into a checkable claim and an unchecked one per step 3's
   clause-folding), promote ONLY the checkable portion, and state explicitly
   in that row's target-tracker Context that the flagged portion is excluded.
   Never let a flagged sub-claim get silently absorbed into a "promoted" row.
4. Format each accepted row into the target's own schema. For `TASK_LOG.md`
   (or any equivalent-shaped tracker — same 4 fields under different naming):
   Priority = the PRD section reference (traceability, not an invented
   tier — row order/priority isn't something this procedure derives, per
   step 5's "don't add a second, competing priority signal"), Task = a
   concise title, Added = today's date, Context = task-type + starting state
   + the e2e check **verbatim from the source**, not paraphrased into
   something vaguer than what was actually derived — using the fixed format
   `<Task-Type>. Starting state: <state>. e2e check: <verbatim check text>.`
   so promotions stay consistent across different agents/runs rather than
   each one inventing its own concatenation style.
5. Replace a leftover template placeholder row when writing the first real
   rows in — don't leave `| — | — | — | — |` sitting alongside real rows.
6. Do not touch any other section of the target tracker file (its other
   status tables, its header, its how-to-use text).
7. Stop. Promotion produces tracker rows, it does not implement anything —
   same non-execution boundary as ingestion itself (step 6 above).

**This step's own e2e check (dogfooding rule still applies):** an
INDEPENDENT pass — a different agent/context than the one that promoted —
re-reads both the source plan and the target tracker from scratch (not from
a summary) and confirms: the exact accepted count is present, zero
non-accepted rows leaked (including partially-flagged portions), at least 3
promoted rows spot-checked as faithful to the source text, every other
section of the target file is untouched, and the resulting table is valid
markdown. This is the same "verifier ≠ builder, evidence not self-report"
rule as `AGENTS.md` §3, applied to promotion instead of implementation.

`INCREMENT_PLAN.md` intentionally carries more detail per row than a tracker
needs, because it exists to be reviewed, not to be the scannable day-to-day
log — dumping 15-30 PRD-derived rows straight into a tracker without this
procedure's discipline would bury whatever's already actively queued there,
or worse, silently promote something nobody actually reviewed.

## This procedure's own e2e check (dogfooding rule still applies)

Run this procedure by hand against a real PRD and produce a real
`INCREMENT_PLAN.md`. Pass condition, stated in advance:
1. At least one row per PRD top-level section.
2. Every row has a non-empty e2e-check field OR is explicitly
   `NEEDS-CLARIFICATION` with a stated reason — zero silently blank rows.
3. Spot-check at least 3 rows against the actual PRD text to confirm the
   increment is genuinely traceable to that section (guards against a
   fabricated/hallucinated increment — the PRD-ingestion analog of the
   hallucinated-dependency check in `AGENTS.md` §4).
4. At least one row actually hit the `NEEDS-CLARIFICATION` branch. Zero hits
   is evidence the ambiguity-detection step isn't firing, not evidence the
   source PRD was unusually clear — treat it as a fail and re-check your own
   work before concluding the PRD had no gaps.
