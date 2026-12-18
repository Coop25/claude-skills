#!/usr/bin/env bash
# usage: skill-count.sh <repo-dir>  -> prints how many skills the repo has
set -o pipefail
dir=${1:?usage: skill-count.sh <repo-dir>}
[ -d "$dir/skills" ] || { echo "error: no skills directory in $dir" >&2; exit 1; }
count=$(ls -- "$dir/skills" | wc -l) || exit 1
echo "skills: $count"
