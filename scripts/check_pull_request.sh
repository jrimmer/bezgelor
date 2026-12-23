#!/usr/bin/env bash
# Starts the checks on GitHub for pull requests that have no run of their own (nothing was pushed since the
# checks were added). Each is tested merged into today's main. Nothing is written to the pull request or its branch.
#
#   scripts/check_pull_request.sh NUMBER...
#
# It sets our branch checks/outside to an empty commit on top of main and starts the runs there, never on main (the
# reason is in .github/workflows/checks.yml). GitHub files a run's results under the commit it was started on: with
# a commit of its own, outside code can't put a green or red mark on main's. The results are on the repository's
# Actions page, as "Pull request NUMBER on main".
# Needs `gh`, signed in with write access.
set -euo pipefail

repo=${CHECKS_REPO:-jrimmer/bezgelor}
[ $# -gt 0 ] || { sed -n '2,13s/^# \{0,1\}//p' "$0" >&2; exit 2; }

main=$(gh api "repos/$repo/commits/main" --jq .sha)
tree=$(gh api "repos/$repo/git/commits/$main" --jq .tree.sha)
start=$(gh api -X POST "repos/$repo/git/commits" -f message="Start of checks for pull requests, on main $main" \
  -f tree="$tree" -f "parents[]=$main" --jq .sha)
if gh api "repos/$repo/git/ref/heads/checks/outside" >/dev/null 2>&1; then
  gh api -X PATCH "repos/$repo/git/refs/heads/checks/outside" -f sha="$start" -F force=true >/dev/null
else
  gh api -X POST "repos/$repo/git/refs" -f ref=refs/heads/checks/outside -f sha="$start" >/dev/null
fi

for number in "$@"; do
  read -r state base mergeable commit < <(
    gh api "repos/$repo/pulls/$number" --jq '"\(.state) \(.base.ref) \(.mergeable) \(.head.sha)"')
  if [ "$state" != open ] || [ "$base" != main ]; then
    echo "$number: skipped ($state, into $base)"
  elif [ "$mergeable" = false ]; then
    echo "$number: skipped (conflict with main)"
  else
    gh workflow run checks.yml -R "$repo" --ref checks/outside -f pull_request="$number" -f commit="$commit"
    echo "$number: started for $commit on main $main"
  fi
done
