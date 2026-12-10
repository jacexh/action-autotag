#!/bin/bash

# Exit script if command fails or uninitialized variables used
set -euo pipefail

# ==================================
# Source branch -> bump type
# ==================================
#
# The bump type is a property of the branch that was merged, so every trigger
# first finds that branch, then applies this one rule to it. A prefix only
# counts at the start of the branch name.

bump_for_branch() {
  local branch="$1"
  if [[ "$branch" =~ ^(breaking|major)[/-] ]]; then
    echo "major"
  elif [[ "$branch" =~ ^release[/-] ]]; then
    echo "minor"
  elif [[ "$branch" =~ ^(fix|hotfix|bugfix|feat|feature)[/-] ]]; then
    echo "patch"
  else
    echo "${INPUT_DEFAULT_BUMP:-patch}"
  fi
}

# The merged pull request whose result is commit $1, asked of the GitHub API.
# Works for merge, squash and rebase merges alike: in each case the pull
# request's merge_commit_sha is the commit that landed on the base branch.
branch_from_api() {
  local sha="$1"
  if [ -z "${INPUT_GITHUB_TOKEN-}" ] || [ -z "${GITHUB_REPOSITORY-}" ]; then
    return 0
  fi
  local body
  if ! body=$(curl -fsSL \
      -H "Authorization: Bearer $INPUT_GITHUB_TOKEN" \
      -H "Accept: application/vnd.github+json" \
      "${GITHUB_API_URL:-https://api.github.com}/repos/$GITHUB_REPOSITORY/commits/$sha/pulls"); then
    echo "Could not list pull requests for $sha; the token may lack 'pull-requests: read'." >&2
    return 0
  fi
  jq -r --arg sha "$sha" \
    '[.[] | select(.merged_at != null and .merge_commit_sha == $sha)][0].head.ref // empty' \
    <<<"$body" 2>/dev/null || true
}

# The source branch named by a merge commit subject that GitHub or git wrote.
# Used when no pull request produced the commit, e.g. a local merge pushed.
branch_from_subject() {
  local msg="$1"
  local re_pr='^Merge pull request #[0-9]+ from [^/]+/(.+)$'
  local re_remote="^Merge remote-tracking branch '[^/']+/([^']+)'"
  local re_branch="^Merge branch '([^']+)'"
  if [[ "$msg" =~ $re_pr ]] || [[ "$msg" =~ $re_remote ]] || [[ "$msg" =~ $re_branch ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  fi
}

# Prints the source branch of HEAD, or nothing when it cannot be found.
detect_source_branch() {
  local branch=""

  case "${GITHUB_EVENT_NAME-}" in
    pull_request|pull_request_target)
      if [ -f "${GITHUB_EVENT_PATH-}" ]; then
        branch=$(jq -r '.pull_request.head.ref // empty' "$GITHUB_EVENT_PATH")
        [ -n "$branch" ] && echo "Source branch from pull request event: $branch" >&2
      fi
      ;;
  esac

  if [ -z "$branch" ]; then
    local sha
    sha=$(git rev-parse HEAD)
    branch=$(branch_from_api "$sha")
    [ -n "$branch" ] && echo "Source branch from the pull request merged as $sha: $branch" >&2
  fi

  if [ -z "$branch" ]; then
    local subject
    subject=$(git log -1 --pretty=%s)
    echo "Last commit message: $subject" >&2
    branch=$(branch_from_subject "$subject")
    [ -n "$branch" ] && echo "Source branch from merge commit message: $branch" >&2
  fi

  printf '%s\n' "$branch"
}

main() {
  # ==================================
  # Git Configuration
  # ==================================

  git config --global --add safe.directory "${GITHUB_WORKSPACE:-$PWD}"

  if [ -z "$(git config user.name)" ]; then
    git config user.name "${GITHUB_ACTOR:-github-actions}"
    git config user.email "${GITHUB_ACTOR:-github-actions}@users.noreply.github.com"
  fi

  # ==================================
  # Get latest version from git tags
  # ==================================

  git fetch --tags --force || true
  local GIT_TAGS GIT_TAG_LATEST OLD_TAG_NAME
  GIT_TAGS=$(git tag --sort=version:refname)
  GIT_TAG_LATEST=$(echo "$GIT_TAGS" | tail -n 1)

  if [ -z "$GIT_TAG_LATEST" ]; then
    GIT_TAG_LATEST="v0.0.0"
  fi

  OLD_TAG_NAME="$GIT_TAG_LATEST"
  GIT_TAG_LATEST=$(echo "$GIT_TAG_LATEST" | sed 's/^v//')

  echo "Current version: v$GIT_TAG_LATEST"

  # ==================================
  # Determine Version Increment Type
  # ==================================

  local VERSION_TYPE="${1-}"

  if [ -z "$VERSION_TYPE" ]; then
    if [[ "${GITHUB_EVENT_NAME-}" == pull_request* ]] && [ -f "${GITHUB_EVENT_PATH-}" ] \
        && [ "$(jq -r '.pull_request.merged' "$GITHUB_EVENT_PATH")" != "true" ]; then
      echo "Pull request closed without merge. Skipping tag."
      exit 0
    fi

    local SOURCE_BRANCH
    SOURCE_BRANCH=$(detect_source_branch)
    if [ -z "$SOURCE_BRANCH" ]; then
      echo "Source branch not detected. Using default bump."
    fi
    VERSION_TYPE=$(bump_for_branch "$SOURCE_BRANCH")
  fi

  echo "Bump type: $VERSION_TYPE"

  # ==================================
  # Increment version number
  # ==================================

  local VERSION_NEXT=""

  if [ "$VERSION_TYPE" = "patch" ]; then
    VERSION_NEXT="$(echo "$GIT_TAG_LATEST" | awk -F. '{printf "%d.%d.%d", $1, $2, $3+1}')"
  elif [ "$VERSION_TYPE" = "minor" ]; then
    VERSION_NEXT="$(echo "$GIT_TAG_LATEST" | awk -F. '{printf "%d.%d.%d", $1, $2+1, 0}')"
  elif [ "$VERSION_TYPE" = "major" ]; then
    VERSION_NEXT="$(echo "$GIT_TAG_LATEST" | awk -F. '{printf "%d.%d.%d", $1+1, 0, 0}')"
  elif [ "$VERSION_TYPE" = "none" ]; then
    echo "Bump type is 'none'. Skipping tag creation."
    exit 0
  else
    printf "\nError: invalid VERSION_TYPE '%s'\n\n" "$VERSION_TYPE"
    exit 1
  fi

  # ==================================
  # Create and Push Git Tag
  # ==================================

  local TAG_NAME="v$VERSION_NEXT"
  echo "Next version: $TAG_NAME"

  # Output to GitHub Actions
  if [ -n "${GITHUB_OUTPUT-}" ]; then
    echo "old_tag=$OLD_TAG_NAME" >> "$GITHUB_OUTPUT"
    echo "new_tag=$TAG_NAME" >> "$GITHUB_OUTPUT"
  fi

  git tag -a "$TAG_NAME" -m "Release: $TAG_NAME"

  if [ -n "${INPUT_GITHUB_TOKEN-}" ]; then
      git remote set-url origin "https://x-access-token:${INPUT_GITHUB_TOKEN}@github.com/${GITHUB_REPOSITORY}.git"
      echo "Pushing tag $TAG_NAME to origin..."
      git push origin "$TAG_NAME"
  else
      echo "INPUT_GITHUB_TOKEN not set. Skipping push."
  fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
