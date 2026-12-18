#!/usr/bin/env bash
# usage: skill-count.sh <repo-dir>  -> prints how many skills the repo has
set -euo pipefail
dir="${1:?usage: skill-count.sh <repo-dir>}"
if [ ! -d "$dir/skills" ]; then
  echo "no skills dir: $dir/skills" >&2
  exit 1
fi
# Fail on an unreadable directory rather than reporting an empty glob as zero.
ls -- "$dir/skills" >/dev/null
count=0
for file in "$dir"/skills/*/SKILL.md; do
  if [ -f "$file" ]; then
    count=$((count + 1))
  fi
done
echo "skills: $count"
