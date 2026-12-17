#!/usr/bin/env bash

# Prints staged paths inside any directory whose name contains `never-commit`
# (e.g. `.never-commit/`, `.claude/plans-never-commit/`), one per line.
# --no-renames lists both sides of a rename, so moving a file out of a
# never-commit folder is caught too.

set -euo pipefail

git --no-pager diff --staged --name-only --no-renames |
  grep -E '(^|/)[^/]*never-commit[^/]*/' || true
