#!/usr/bin/env bash
# Mechanical consistency checks for plugins/development-pipeline. Exits non-zero on any failure.
set -u
cd "$(dirname "$0")/../plugins/development-pipeline" || exit 1
fail=0
bad() { echo "FAIL: $*"; fail=1; }

versions=$(grep -h '"version"' .claude-plugin/plugin.json .codex-plugin/plugin.json .cursor-plugin/plugin.json .antigravity-plugin/plugin.json .kiro-plugin/plugin.json | sort -u | wc -l)
[ "$versions" -eq 1 ] || bad "plugin.json versions differ across the five manifests"

# Kiro: one custom sub-agent JSON per agents/*.md, each pointing at an existing prompt body.
for a in agents/*.md; do
  name=$(basename "$a" .md)
  j="../../.kiro/agents/$name.json"
  [ -f "$j" ] || bad "missing Kiro agent for $name ($j)"
done
for j in ../../.kiro/agents/*.json; do
  python3 - "$j" <<'PY' || bad "Kiro agent $j has invalid JSON or a missing prompt body"
import json, os, sys
j = sys.argv[1]
d = json.load(open(j))
p = d["prompt"]
assert p.startswith("file://"), "prompt is not a file:// URI"
rel = p[len("file://"):]
target = os.path.normpath(os.path.join(os.path.dirname(j), rel))
assert os.path.isfile(target), f"missing prompt body: {target}"
PY
done

plain='Write it in plain words for someone who did not follow the run: result first, short sentences, everyday terms. Name a thing by what it is; use an ID (`CR-2`, `WP1`, `AC-10`) only when the reader needs it to find or route the item, and say what it means next to it.'
for f in agents/*.md; do
  grep -qF "$plain" "$f" || bad "$f lacks the shared plain-wording sentence"
done

comment='One short line written the way a teammate would say it'
for f in agents/plan-driven-implementer.md skills/development-pipeline/references/code-conventions/go.md skills/development-pipeline/references/code-conventions/csharp.md skills/development-pipeline/references/code-conventions/javascript-typescript.md skills/development-pipeline/references/code-conventions/cocos-creator.md; do
  grep -qF "$comment" "$f" || bad "$f lacks the shared comment-style line"
done

abs_write='- **Write by absolute path** from the brief'\''s project root; never chain a write after an unchecked `cd <root> &&`; if the root cannot be entered, stop and report.'
for f in agents/*.md; do
  grep -qF -- "$abs_write" "$f" || bad "$f lacks the shared absolute-path write rule"
done

skill=skills/development-pipeline
for r in $(grep -o 'references/[a-z-]*\.md' "$skill/SKILL.md" | sort -u); do
  [ -f "$skill/$r" ] || bad "SKILL.md points at missing $r"
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/.claude/temp"
cat > "$tmp/.claude/temp/plan.md" <<'PLAN'
# Implementation Plan: sample

## Summary
Sample.

## Context Pack
- [shared] Commands: go test ./...
- [WP1] File map: `a.go`
- [WP2] File map: `b.go`

## Work Packages
| Package | Phases | Owned Files (exclusive) | Depends On | Tier | Owner |
|---------|--------|-------------------------|------------|------|-------|
| WP1 | Phase 1, Phase 3 | `a.go` | — | routine | app |
| WP2 | Phase 2 | `b.go` | WP1 | routine | app |

## Implementation Phases

### Phase 1: One — WP1
- [ ] Step 1
### Phase 2: Two — WP2
- [ ] Step 1
### Phase 3: Fix (fix round 1) — WP1
- [ ] Step 1

## Edge Case Coverage
| Package | Scenario | Expected Behavior (source) | Handling Step | How Verified |
|---------|----------|----------------------------|---------------|--------------|
| WP1 | empty | error | Phase 1 | unit |
| WP1 | nil (fix round 1) | error | Phase 3 | unit |

## Verification Targets
- [WP1] Phase 1 — empty input rejected — unit
- [WP2] Phase 2 — two works — unit
- [WP1] Phase 3 (fix round 1) — nil rejected — unit
PLAN
awk -v r=0 '/^  mkdir -p \.claude\/temp\/wp; w=WP1; r=;/{r=1; next} r && /^  \x27 \.claude\/temp\/plan\.md/{exit} r{sub(/^  /,""); print}' agents/implementation-planner.md > "$tmp/slice.awk"
[ -s "$tmp/slice.awk" ] || bad "slice-extraction awk not found in implementation-planner.md"
slice() { (cd "$tmp" && awk -v w="$1" -v r="$2" -f slice.awk .claude/temp/plan.md); }
out=$(slice WP1 "")
echo "$out" | grep -q 'Phase 1: One' || bad "WP1 slice lacks Phase 1"
echo "$out" | grep -q 'Phase 2' && bad "WP1 slice leaks WP2's phase"
echo "$out" | grep -q '\[WP2\]' && bad "WP1 slice leaks WP2's Context Pack or Verification Target entry"
echo "$out" | grep -q '\[shared\]' || bad "WP1 slice lacks [shared] entries"
echo "$out" | grep -q 'empty input rejected' || bad "WP1 slice lacks WP1 Verification Target"
out=$(slice WP1 1)
echo "$out" | grep -q 'Phase 1: One' && bad "fix-round slice keeps earlier phases"
echo "$out" | grep -q 'Phase 3' || bad "fix-round slice lacks the round's phase"
echo "$out" | grep -q '| empty |' && bad "fix-round slice keeps earlier Edge Case rows"
echo "$out" | grep -q 'empty input rejected' && bad "fix-round slice keeps earlier Verification Targets"
echo "$out" | grep -q 'nil rejected' || bad "fix-round slice lacks the round's Verification Target"

# Hooks: hooks.json parses and names existing scripts, the CDK guard decides correctly, the progress note prints only when present, the pipeline reminder matches the README rule.
python3 - <<'PY' || bad "hooks/hooks.json is invalid or names a missing script"
import json, os, re
hooks = json.load(open("hooks/hooks.json"))["hooks"]
for event, matchers in (("SessionStart", ["startup|resume|clear|compact|fork", "resume|compact"]), ("PreToolUse", ["Bash"])):
    assert [e["matcher"] for e in hooks[event]] == matchers, f"unexpected {event} matchers"
    for entry in hooks[event]:
        for h in entry["hooks"]:
            scripts = re.findall(r"\$\{CLAUDE_PLUGIN_ROOT\}/([^\"]+)", h["command"])
            assert scripts, f"no plugin script in: {h['command']}"
            for s in scripts:
                assert os.path.isfile(s), f"missing script: {s}"
PY
guard() {
  python3 -c 'import json, sys; print(json.dumps({"tool_input": {"command": sys.argv[1]}, "agent_type": sys.argv[2]}))' "$1" "$2" \
    | bash hooks/guard-cdk.sh | python3 -c 'import json, sys; s = sys.stdin.read(); print(json.loads(s)["hookSpecificOutput"]["permissionDecision"] if s else "pass")'
}
expect() {
  local got; got=$(guard "$2" "${3:-}")
  [ "$got" = "$1" ] || bad "guard-cdk.sh: want $1, got $got for: $2"
}
for c in 'cdk deploy' 'cdk destroy' 'cdk bootstrap' 'cdk import' 'cdk watch' 'cdk migrate --stack-name x' 'cdk rollback Api' 'npx cdk gc --unstable=gc' \
  'npx cdk deploy Api --context s=dev' '(cd infra && AWS_PROFILE=x cdk deploy)' 'cdk --profile prod deploy' \
  'cdk -c "a=b c" deploy' 'npx -y aws-cdk@2 deploy' 'npx -p aws-cdk cdk deploy' 'npm exec -- cdk deploy' \
  'npm run cdk -- deploy' 'yarn cdk deploy' 'pnpm --filter infra cdk deploy' './node_modules/.bin/cdk deploy' \
  'sudo cdk deploy' 'timeout 600 cdk deploy' 'if cdk deploy; then ls; fi' 'out="$(npx cdk deploy 2>&1)"' \
  $'cdk synth\ncdk deploy' $'cdk \\\n  deploy' $'cat <<EOF\nhi\nEOF\ncdk deploy' $'echo $((1<<2))\ncdk deploy'; do
  expect ask "$c"
  expect deny "$c" development-pipeline:plan-driven-implementer
done
expect ask 'cdk deploy' Explore
for c in ls 'npx cdk synth -o /r/.claude/temp/cdk.out' 'cdk diff --context stage=dev' 'cdk synth deploy-stack' \
  'cdk synth rollback' 'cdk diff gc' 'git gc && cdk synth' 'cdk --no-rollback synth' \
  'npm install -g aws-cdk' "grep -rn 'cdk deploy' ." "echo 'first; cdk deploy'" 'cdk synth # then cdk deploy' \
  $'git commit -m \'notes\n\ncdk deploy is manual\'' $'cat > R.md <<\'EOF\'\ncdk deploy\nEOF'; do
  expect pass "$c"
  expect pass "$c" development-pipeline:plan-driven-implementer
done
note() { CLAUDE_PROJECT_DIR="$tmp" bash hooks/load-progress.sh; }
rm -f "$tmp/.claude/temp/progress.md"
[ -z "$(note)" ] || bad "load-progress.sh prints without a note"
echo 'stage: implementation' > "$tmp/.claude/temp/progress.md"
note | grep -q 'stage: implementation' || bad "load-progress.sh does not print the note"
head -c 9000 /dev/zero | tr '\0' x > "$tmp/.claude/temp/progress.md"
[ "$(note | tail -n 1 | wc -c)" -eq 6000 ] || bad "load-progress.sh does not cap the note at 6000 bytes"
reminder=$(bash hooks/remind-pipeline.sh)
[[ "$reminder" == *development-pipeline:development-pipeline* && ${#reminder} -le 600 ]] || bad "remind-pipeline.sh does not name the skill in at most 600 characters"
grep -qF -- "$reminder" README.md || bad "README.md's copy-paste rule differs from remind-pipeline.sh"

python3 - "$skill/SKILL.md" <<'PY' || bad "SKILL.md frontmatter description is missing, not valid YAML, or over 1024 characters"
import json, sys
front = open(sys.argv[1], encoding="utf-8").read().split("---\n")[1]
value = next(l for l in front.splitlines() if l.startswith("description:"))[len("description:"):].strip()
if value.startswith('"'):
    value = json.loads(value)
else:
    assert ": " not in value and " #" not in value, "quote the description"
assert 0 < len(value) <= 1024, len(value)
PY

[ "$fail" -eq 0 ] && echo "OK"
exit "$fail"
