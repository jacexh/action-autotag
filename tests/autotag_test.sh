#!/bin/bash
# Run: bash tests/autotag_test.sh
set -uo pipefail
source "$(dirname "$0")/../autotag.sh"

fail=0
check() { # description expected actual
  if [ "$2" != "$3" ]; then echo "FAIL: $1: expected '$2', got '$3'"; fail=1; fi
}

# One rule, anchored at the start of the branch name.
INPUT_DEFAULT_BUMP=none
for case in \
  "release/1.2:minor" "release-1.2:minor" \
  "breaking/api:major" "major-rewrite:major" \
  "fix/x:patch" "hotfix-x:patch" "bugfix/x:patch" "feat/x:patch" "feature-x:patch" \
  "fix/release-notes:patch" "feat/major-cleanup:patch" "docs/breaking-change-guide:none" \
  "releases/x:none" "chore/x:none" ":none"; do
  check "bump for '${case%%:*}'" "${case##*:}" "$(bump_for_branch "${case%%:*}")"
done
unset INPUT_DEFAULT_BUMP
check "default_bump unset" "patch" "$(bump_for_branch "docs/x")"

# Branch named by a merge commit subject.
for case in \
  "Merge pull request #1 from owner/fix/release-notes|fix/release-notes" \
  "Merge pull request #2 from some-fork/release/1.2|release/1.2" \
  "Merge branch 'release/1.2'|release/1.2" \
  "Merge branch 'breaking/api' into master|breaking/api" \
  "Merge branch 'feat/x' of github.com:owner/repo|feat/x" \
  "Merge remote-tracking branch 'origin/release/1.2'|release/1.2" \
  "Add release flow (#4)|" \
  "fix: Merge pull request #1 from owner/release/x|"; do
  check "subject '${case%%|*}'" "${case##*|}" "$(branch_from_subject "${case%%|*}")"
done

# Pull request found through the API: only the one merged as this commit counts.
INPUT_GITHUB_TOKEN=t GITHUB_REPOSITORY=o/r
curl() {
  cat <<'JSON'
[{"merged_at":null,"merge_commit_sha":"abc","head":{"ref":"release/open"}},
 {"merged_at":"2026-01-01T00:00:00Z","merge_commit_sha":"other","head":{"ref":"breaking/elsewhere"}},
 {"merged_at":"2026-01-01T00:00:00Z","merge_commit_sha":"abc","head":{"ref":"release/1.2"}}]
JSON
}
check "api picks the PR merged as the commit" "release/1.2" "$(branch_from_api abc)"
check "api with no matching PR" "" "$(branch_from_api zzz)"
curl() { return 22; }
check "api failure" "" "$(branch_from_api abc 2>/dev/null)"
unset INPUT_GITHUB_TOKEN
check "api without token" "" "$(branch_from_api abc)"

[ "$fail" = 0 ] && echo "All tests passed."
exit "$fail"
