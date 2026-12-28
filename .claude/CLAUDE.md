# dev-helper-toolkits

Multi-harness plugin marketplace (Claude Code, Cursor, Codex CLI, Antigravity; Gemini CLI by manual copy). No build or lint — content is Markdown and JSON. `scripts/check-dev-pipeline.sh` runs development-pipeline's mechanical checks (manifest versions, hook cases, description limit, synced sentences, reference links, the planner's slice extraction); run it after any edit to that plugin.

## Layout
- `plugins/<name>/` — one self-contained plugin: `skills/` (shared by all harnesses), optional `agents/` and `hooks/`, `README.md`, and per-harness manifests `.claude-plugin/`, `.codex-plugin/`, `.cursor-plugin/`, `.antigravity-plugin/`, `.kiro-plugin/` (each `plugin.json`).
- Root `.claude-plugin/`, `.codex-plugin/`, `.cursor-plugin/` — marketplace manifests (no version field).
- `docs/` — `adding-a-plugin.md`, `harnesses/`.

## Plugins
- `development-pipeline` — staged delivery pipeline: orchestrator skill plus eight sub-agents (`agents/`); behaviour is described in `plugins/development-pipeline/README.md`, and the files themselves are the rules.
  - `skills/development-pipeline/SKILL.md` holds the always-needed rules, including the one model-per-dispatch table and the definition of sensitive areas; `references/` holds the conditional ones (`fan-out.md`, `fix-rounds.md`, `code-review.md`, `api-contracts.md`, `cdk.md` — AWS CDK work, `unit-tests.md` — unit tests written in the implementation pass; both executed by plan-driven-implementer), each read on a trigger line, plus `code-conventions/` and on-request `design-patterns/`.
  - `hooks/` (Claude Code only): pipeline reminder, progress-note reload, and CDK guard. Keep in sync: the verb list in `guard-cdk.sh` with `references/cdk.md`, the reminder text with the README rule, and the opening of the SKILL.md description with `.kiro/steering/development-pipeline.md`.
  - `agents/` are dispatched on Claude Code and read as inline stage definitions (`../../agents/<stage>.md` from the skill dir) elsewhere, so manual installs copy `agents/` too.
  - Keep in sync: the plain-wording sentence at the end of every agent's handback instruction (mirrors SKILL.md "Write for the reader"), and the comment-style line in the implementer, planner and reviewer agents and each `code-conventions/` file (C# also requires XML docs on every method; `cocos-creator.md` pairs with `javascript-typescript.md`).
  - A version bump touches all five `plugin.json` manifests.
