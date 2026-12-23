#!/usr/bin/env bash
# Merges commit COMMIT of pull request NUMBER into the commit that is checked out. For the checks on GitHub
# (.github/workflows/checks.yml), in a throwaway checkout: it leaves a merge commit behind.
#
#   scripts/merge_pull_request.sh NUMBER COMMIT
set -euo pipefail

number=${1:-} commit=${2:-}
[[ $number =~ ^[0-9]+$ ]] || { echo "not a pull request number: '$number'" >&2; exit 2; }
[[ $commit =~ ^[0-9a-f]{40}$ ]] || { echo "not a full commit id: '$commit'" >&2; exit 2; }

# The runner's checkout belongs to another user than the container's.
git config --global --add safe.directory "$PWD"
git fetch --quiet origin "refs/pull/$number/head"
newest=$(git rev-parse FETCH_HEAD)
[ "$newest" = "$commit" ] || { echo "pull request $number has moved on to $newest: start the check again" >&2; exit 1; }

echo "Merging $commit (pull request $number) into $(git rev-parse HEAD)"
git -c user.name=checks -c user.email=checks@localhost merge --no-edit --no-ff "$commit" ||
  { echo "pull request $number has a conflict with main" >&2; exit 1; }
