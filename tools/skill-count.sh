#!/usr/bin/env bash
# usage: skill-count.sh <repo-dir>  -> prints how many skills the repo has
set -eo pipefail
dir=$1
if [ ! -d "$dir/skills" ]; then
  echo "no skills dir: $dir/skills" >&2
  exit 1
fi
count=$(ls -- "$dir/skills" | wc -l)
echo "skills: $count"
