#!/usr/bin/env bash
note="${CLAUDE_PROJECT_DIR:-.}/.claude/temp/progress.md"
[ -s "$note" ] || exit 0
echo "A development-pipeline delivery was in progress. If this conversation is that delivery, re-read the development-pipeline SKILL.md and check this note against the files in .claude/temp/ before continuing. Otherwise ignore it."
head -c 6000 "$note"
