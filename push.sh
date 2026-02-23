#!/bin/bash
# Quick commit & push to current branch
# Usage:
#   ./push.sh              → auto-generates commit message from changed files
#   ./push.sh "my message" → uses your message

cd "$(dirname "$0")"

if [ -z "$(git status --porcelain)" ]; then
  echo "Nothing to commit."
  exit 0
fi

git add -A

if [ -n "$1" ]; then
  MSG="$1"
else
  # Auto-generate message from changed files
  CHANGED=$(git diff --cached --name-only | head -5 | xargs -I{} basename {} | paste -sd ", " -)
  COUNT=$(git diff --cached --name-only | wc -l | tr -d ' ')
  if [ "$COUNT" -gt 5 ]; then
    CHANGED="$CHANGED (+$((COUNT - 5)) more)"
  fi
  MSG="update: $CHANGED"
fi

git commit -m "$MSG"
git push
