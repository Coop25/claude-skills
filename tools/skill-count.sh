#!/usr/bin/env bash
# usage: skill-count.sh <repo-dir>  -> prints how many skills the repo has
dir=$1
count=$(ls -- "$dir/skills" | wc -l)
echo "skills: $count"
