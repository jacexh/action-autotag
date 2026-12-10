# Action AutoTag

Tag every merge into your default branch with the next semantic version, chosen by the name of the branch that was merged.

| Merged branch | Bump | Example |
| --- | --- | --- |
| `breaking/…`, `major/…` | major | `v1.4.2` → `v2.0.0` |
| `release/…` | minor | `v1.4.2` → `v1.5.0` |
| `fix/…`, `hotfix/…`, `bugfix/…`, `feat/…`, `feature/…` | patch | `v1.4.2` → `v1.4.3` |
| anything else | `default_bump` (patch by default) | |

The prefix must start the branch name and be followed by `/` or `-`: `release-2.0` is a minor bump, `fix/release-notes` is a patch.

## Quick start

```yaml
# .github/workflows/tag.yml
name: Tag

on:
  push:
    branches: [main]

permissions:
  contents: write       # push the tag
  pull-requests: read   # find the pull request behind a squash or rebase merge

jobs:
  tag:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
        with:
          fetch-depth: 0

      - name: Auto Tag
        id: autotag
        uses: jacexh/action-autotag@v1
        with:
          github_token: ${{ secrets.GITHUB_TOKEN }}
```

That's all. Merge, squash and rebase merges are all supported.

## How the merged branch is found

The action looks at the commit it runs on (`HEAD`) and takes the source branch from the first of these that knows it:

1. **The `pull_request` event**, when the workflow is triggered by a merged pull request.
2. **The GitHub API**: the pull request that was merged as `HEAD`. This needs `pull-requests: read`; without it the action logs a hint and goes on.
3. **The merge commit message**, for merges made locally and pushed: `Merge pull request #N from owner/<branch>`, `Merge branch '<branch>'` or `Merge remote-tracking branch 'origin/<branch>'`.

If none finds a branch, the bump is `default_bump`.

The next version is the highest existing tag in version order (tags are expected to look like `v1.2.3`; with none, `v0.0.0`) bumped as above. The new tag is an annotated tag on `HEAD`.

## Choosing a trigger

**`push` (recommended).** Runs on the commit that actually landed, for every merge method, and its token can push tags even when the pull request came from a fork.

**`pull_request` closed.** Also works, but a pull request from a fork gets a read-only token and cannot push the tag:

```yaml
on:
  pull_request:
    branches: [main]
    types: [closed]

permissions:
  contents: write

jobs:
  tag:
    if: github.event.pull_request.merged == true
    # ... same steps as above
```

## Inputs

| Input | Description | Required | Default |
| --- | --- | --- | --- |
| `github_token` | Token used to push the tag and to look up the merged pull request. Use `${{ secrets.GITHUB_TOKEN }}`. | **Yes** | |
| `default_bump` | Bump when the branch has no known prefix or cannot be found: `patch`, `minor`, `major`, or `none` to skip tagging. | No | `patch` |

## Outputs

| Output | Description |
| --- | --- |
| `new_tag` | The tag just created, e.g. `v1.0.1`. Empty when nothing was tagged. |
| `old_tag` | The latest tag before it, e.g. `v1.0.0`. |

For example, publish a GitHub release for each new tag:

```yaml
      - name: Create Release
        if: steps.autotag.outputs.new_tag != ''
        uses: softprops/action-gh-release@v2
        with:
          tag_name: ${{ steps.autotag.outputs.new_tag }}
          generate_release_notes: true
```

## Versions

`jacexh/action-autotag@v1` always points to the latest `v1.x.y` release. Pin a full version such as `@v1.0.2`, or a commit SHA, to stay on one release.

## Local development

```bash
./autotag.sh [patch|minor|major]   # creates the tag locally; pushes only when INPUT_GITHUB_TOKEN is set
bash tests/autotag_test.sh         # run the tests
```

Without an argument the script detects the bump from the last commit message.
