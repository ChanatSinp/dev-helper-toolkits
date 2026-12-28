#!/usr/bin/env bash
# Asks before a cdk command that changes AWS; denies it to pipeline stages. A guardrail: see README "Hooks" for what it misses.
input=$(cat)
case "$input" in *cdk*) ;; *) exit 0 ;; esac
command -v python3 >/dev/null || exit 0
printf '%s' "$input" | python3 -c '
import json, re, sys

WRITES = {"deploy", "destroy", "bootstrap", "import", "watch", "migrate", "rollback", "gc"}
KEYWORDS = {"if", "then", "elif", "else", "while", "until", "do", "!", "{"}
RUNNERS = {"npx", "bunx", "npm", "pnpm", "yarn", "bun", "node", "sudo", "env", "time", "timeout", "nohup", "command", "exec"}
CDK = re.compile(r"(?:\S*/)?(?:aws-)?cdk(?:@\S+)?")
HEREDOC = re.compile(r"(?<!<)<<(?!<)-?[ \t]*([\x27\"]?)([A-Za-z_]\w*)\1")
QUOTED = re.compile(r"\\.|\x27[^\x27]*\x27|\"(?:\\.|[^\"\\])*\"|(?<!\S)#[^\n]*", re.S)

def drop_heredocs(cmd):
    kept, end = [], None
    for line in cmd.split("\n"):
        if end is None:
            kept.append(line)
            m = HEREDOC.search(line)
            end = m and m.group(2)
        elif line.strip() == end:
            end = None
    return cmd if end else "\n".join(kept)

def mask(m):
    s = m.group(0)
    if s[0] == "#": return ""
    if s[0] == "\\": return s[1]
    # A substitution inside double quotes still runs.
    if s[0] == "\"" and ("$(" in s or "`" in s): return s[1:-1]
    return re.sub(r"[\s;&|()`]", "_", s[1:-1])

def write_verb(words):
    after_option = False
    for w in words:
        if w in WRITES: return w
        if w.startswith("-"): after_option = "=" not in w
        elif after_option: after_option = False
        else: return None

def find(cmd):
    cmd = QUOTED.sub(mask, drop_heredocs(cmd.replace("\\\n", " ")))
    for segment in re.split(r"[;&|()`\n]", cmd):
        words = segment.split()
        while words and (words[0] in KEYWORDS or re.match(r"\w+=", words[0])): words.pop(0)
        if not words: continue
        last = len(words) if words[0] in RUNNERS else 1
        for i, w in enumerate(words[:last]):
            if CDK.fullmatch(w):
                verb = write_verb(words[i + 1:])
                if verb: return verb

d = json.load(sys.stdin)
verb = find((d.get("tool_input") or {}).get("command") or "")
if not verb: sys.exit(0)
stage = (d.get("agent_type") or "").startswith("development-pipeline:")
reason = ("Pipeline stages never run cdk %s. Put the exact command in your handback for the user." if stage
          else "cdk %s changes a live AWS account. Confirm to run it.") % verb
print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
  "permissionDecision": "deny" if stage else "ask", "permissionDecisionReason": reason}}))
'
