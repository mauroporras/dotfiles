#!/usr/bin/env bash

# Fails with the offending paths when anything staged sits inside a
# never-commit folder. Lazygit's commit commands run it first, so they refuse
# before any other check or a `claude -p` call spends time on the commit.

set -euo pipefail

script_dir=$(dirname "${BASH_SOURCE[0]}")
blocked_paths=$(bash "$script_dir/never-commit-paths.sh")
has_blocked_paths=$([[ -n "$blocked_paths" ]] && echo true || echo false)

if [[ "$has_blocked_paths" == true ]]; then
  {
    echo "Refusing to commit: staged changes in never-commit folders:"
    echo "$blocked_paths"
    echo "Unstage them with: git restore --staged <path>"
  } >&2
  exit 1
fi
