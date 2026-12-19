#!/usr/bin/env bash
# Usage: tools/agent.sh <task_name> [model]   — runs one opencode agent on docs/tasks/<task_name>.md
TASK="$1"; MODEL="${2:-opencode-go/deepseek-v4.1-flash}"; FALLBACK="${3:-opencode/big-pickle}"
OC="$LOCALAPPDATA/Programs/ai.opencode.desktop/resources/opencode-cli.exe"
cd "$(dirname "$0")/.."
PROMPT="You are a game programmer on the HEMOWORKS Godot 4.7 project (current directory). First read AGENTS.md completely, then read docs/tasks/$TASK.md and do that task fully and carefully. A previous attempt by another agent may have been interrupted: if your files already contain work, review it, keep what is good, fix what is broken, and complete the task. Respect the file-ownership rules strictly: edit only the files your task lists. Run the smoke test from AGENTS.md and fix every SCRIPT ERROR / Parse Error in your files before finishing. Finish with a short report: what you built, files changed, known issues, and CORE REQUESTS (if any)."
# hang guard: a primary model that never answers (e.g. silent rate-limit retries) is cut after 90 min
timeout 90m "$OC" run --standalone --model "$MODEL" --auto --title "PW: $TASK" "$PROMPT" > "logs/$TASK.log" 2>&1
CODE=$?
echo "EXIT $CODE $TASK" >> "logs/$TASK.log"
if [ $CODE -eq 124 ]; then echo "usage limit reached (timeout)" >> "logs/$TASK.log"; fi
# usage limit hit, silent hang, or a stub-sized empty log -> continue on the fallback model
if { grep -q "usage limit reached" "logs/$TASK.log" || [ $(wc -c < "logs/$TASK.log") -lt 300 ]; } && [ "$MODEL" != "$FALLBACK" ]; then
  mv "logs/$TASK.log" "logs/$TASK.limit.log"
  "$OC" run --standalone --model "$FALLBACK" --auto --title "PW: $TASK (fallback)" "$PROMPT" > "logs/$TASK.log" 2>&1
  echo "EXIT $? $TASK fallback=$FALLBACK" >> "logs/$TASK.log"
fi
tail -40 "logs/$TASK.log"
