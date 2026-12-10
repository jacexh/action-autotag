# Action AutoTag

A GitHub Action that automatically increments the version and tags the repository based on the source branch name of a merged pull request.

## How it works

When a pull request is merged into your default branch (e.g., `main` or `master`), this action finds the source branch of the merged commit, calculates the next semantic version number from its prefix, and pushes a new tag.

The source branch is taken from, in order:

1. the `pull_request` event payload, when triggered by a pull request;
2. the GitHub API: the pull request that was merged as the pushed commit. This works for merge commits, squash merges and rebase merges alike;
3. the merge commit message (`Merge pull request #N from owner/<branch>`, `Merge branch '<branch>'`), for merges made locally and pushed without a pull request.

### Branch Name Conventions

Supported separators: `/` or `-` (e.g., `release/v1` or `release-v1`).

- `fix`, `hotfix`, `bugfix`, `feat`, `feature`: Triggers a **patch** increment.
- `release`: Triggers a **minor** increment.
- `breaking`, `major`: Triggers a **major** increment.

The prefix must start the branch name: `fix/release-notes` is a patch, not a minor.
If the branch name does not match these prefixes, or no source branch is found, it defaults to `patch` (or the value of `default_bump`).

## Usage

Add this action to your workflow file (e.g., `.github/workflows/tag.yml`). It should run after the checkout step.

### Recommended: Trigger on Pull Request Merge

This is the most reliable way to detect the source branch.

```yaml
on:
  pull_request:
    branches:
      - main
      - master
    types: [closed]

jobs:
  tag:
    runs-on: ubuntu-latest
    if: github.event.pull_request.merged == true
    steps:
      - name: Checkout
        uses: actions/checkout@v6
        with:
          fetch-depth: 0

      - name: Auto Tag
        id: autotag
        uses: jacexh/action-autotag@v1
        with:
          github_token: ${{ secrets.GITHUB_TOKEN }}
```

### Alternative: Trigger on Push

This works with every merge method, including squash merges. The token needs `pull-requests: read` to look up the merged pull request; without it, only merge commit messages are recognized.

```yaml
on:
  push:
    branches:
      - main
      - master

permissions:
  contents: write
  pull-requests: read
```

## Inputs

| Input | Description | Required | Default |
| --- | --- | --- | --- |
| `github_token` | The GitHub token used to push the new tag. Use `${{ secrets.GITHUB_TOKEN }}`. | **Yes** | N/A |
| `default_bump` | The default increment type if the branch name format is not recognized. Options: `patch`, `minor`, `major`, `none`. | No | `patch` |

## Outputs

| Output | Description |
| --- | --- |
| `new_tag` | The newly created tag (e.g., `v1.0.1`). |
| `old_tag` | The previous tag before incrementing (e.g., `v1.0.0`). |

### Using Outputs

You can use the outputs in subsequent steps by referencing the `id` of the Auto Tag step:

```yaml
    steps:
      - name: Auto Tag
        id: autotag
        uses: jacexh/action-autotag@v1
        with:
          github_token: ${{ secrets.GITHUB_TOKEN }}

      - name: Create Release
        uses: softprops/action-gh-release@v1
        with:
          tag_name: ${{ steps.autotag.outputs.new_tag }}
          body: |
            Release ${{ steps.autotag.outputs.new_tag }}
            Previous version: ${{ steps.autotag.outputs.old_tag }}
```

## Local Development

You can run the script locally if you have git configured.

```bash
./autotag.sh [patch|minor|major]
```

If no argument is provided, it attempts to detect the source branch from the last commit message.

Run the tests with:

```bash
bash tests/autotag_test.sh
```
