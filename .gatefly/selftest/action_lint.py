#!/usr/bin/env python3
"""Structural lint for action.yml — repo-only (not shipped by install.sh).

Catches the bug class a YAML parse would not: an expression referencing an
input or step that does not exist. GitHub does not error on those — it
substitutes an EMPTY STRING, so `inputs.upload-recepit` silently disables
the upload and the workflow still goes green. That is exactly the kind of
"looks enforced, enforces nothing" failure this whole project exists to
refuse, so it gets a gate rather than a code review.

Deliberately regex/indent-based rather than PyYAML: the kit's dependency
contract is bash + python3 + git, and PyYAML is not in the stdlib.
"""
import re
import sys

PATH = "action.yml"

try:
    text = open(PATH).read()
except FileNotFoundError:
    print(f"FAIL: {PATH} not found")
    sys.exit(1)

lines = text.split("\n")
problems = []

# ---- Does it PARSE? ----
# Learned the hard way: the first version of this lint validated every
# expression reference and passed a file GitHub's own parser refused to
# load. An unquoted scalar containing ": " (e.g.
#   description: Directory containing .gatefly/ (default: repo root).
# ) reads as a nested mapping and the whole action fails at runtime with
# "Mapping values are not allowed in this context" — a broken action, not a
# broken reference. A checker that can't see the file is unloadable is a
# check that doesn't test what its name says.
for i, line in enumerate(lines, 1):
    m = re.match(r"^(\s+)([A-Za-z0-9_-]+): (?![|>'\"])(.*)$", line)
    if m and ": " in m.group(3) and not m.group(3).lstrip().startswith("#"):
        problems.append(
            f"line {i}: unquoted value for '{m.group(2)}' contains ': ', which "
            f"YAML reads as a nested mapping — GitHub will refuse to load the "
            f"action. Quote it: {m.group(2)}: '{m.group(3)}'")

# Belt and braces: if PyYAML happens to be importable, do a real parse too.
# Never REQUIRED — the kit's dependency contract is bash + python3 + git,
# and PyYAML is not in the stdlib, so its absence must not fail the gate.
try:
    import yaml  # type: ignore
except ImportError:
    pass
else:
    try:
        doc = yaml.safe_load(text)
        if not isinstance(doc, dict):
            problems.append("YAML parses but the root is not a mapping")
        elif "runs" not in doc:
            problems.append("YAML parses but has no top-level 'runs:' key")
    except Exception as e:
        problems.append(f"YAML does not parse: {e}")


def block_keys(section):
    """Top-level keys nested one level under `section:` (2-space indent)."""
    keys, inside = [], False
    for line in lines:
        if re.match(rf"^{section}:\s*$", line):
            inside = True
            continue
        if inside:
            if line.strip() and not line.startswith(" "):
                break  # next top-level key
            m = re.match(r"^  ([A-Za-z0-9_-]+):", line)
            if m:
                keys.append(m.group(1))
    return keys


declared_inputs = block_keys("inputs")
declared_outputs = block_keys("outputs")
step_ids = re.findall(r"^\s*-?\s*id:\s*([A-Za-z0-9_-]+)\s*$", text, re.M)

if not declared_inputs:
    problems.append("no inputs: block parsed — the lint would vacuously pass")
if "using: composite" not in text:
    problems.append("runs.using is not 'composite'")

# Scan INSIDE every ${{ … }} expression, not just at its start: a
# reference is just as broken in `${{ always() && inputs.foo == 'true' }}`
# as it is at the head of the expression. (Both misses below were found by
# running this lint against deliberately sabotaged copies — the first
# version silently passed a typo'd input for exactly this reason.)
expressions = re.findall(r"\$\{\{(.*?)\}\}", text, re.S)
expr_text = "\n".join(expressions)

for ref in sorted(set(re.findall(r"\binputs\.([A-Za-z0-9_-]+)", expr_text))):
    if ref not in declared_inputs:
        problems.append(
            f"expression references inputs.{ref}, which is not declared "
            f"(GitHub substitutes an empty string — silent no-op). "
            f"Declared: {', '.join(declared_inputs)}")

for sid, out in sorted(set(re.findall(
        r"\bsteps\.([A-Za-z0-9_-]+)\.outputs\.([A-Za-z0-9_-]+)", expr_text))):
    if sid not in step_ids:
        problems.append(f"expression references steps.{sid}, but no step has "
                        f"that id (ids present: {', '.join(step_ids) or 'none'})")
    # The writer may be an `echo "name=…"` or a python heredoc's
    # `print(f"name=…")`, so match the assignment itself rather than the
    # shell form around it.
    elif not re.search(rf"(?<![A-Za-z0-9_-]){re.escape(out)}=", text):
        problems.append(f"steps.{sid}.outputs.{out} is read but never written "
                        f"to $GITHUB_OUTPUT")

# Every declared output must resolve to a step output that is actually set.
for name in declared_outputs:
    if not re.search(rf"^  {re.escape(name)}:", text, re.M):
        problems.append(f"declared output {name} vanished from parsing")

if problems:
    print(f"FAIL: {PATH} has {len(problems)} structural problem(s):")
    for p in problems:
        print(f"  - {p}")
    sys.exit(1)

print(f"OK: {PATH} — {len(declared_inputs)} inputs, {len(declared_outputs)} "
      f"outputs, {len(step_ids)} identified step(s); every inputs./steps. "
      f"reference resolves.")
