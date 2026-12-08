# Wave issue backlog

Planned issues for Stellar Wave contributors. `scripts/create-issues.sh` turns every `## ` section
below into one GitHub issue (title = heading, body = section text, labels = the `Labels:` line).

Unless an issue says otherwise, the checks are:

```sh
bash test/run.test.sh
shellcheck scripts/run.sh test/run.test.sh
```

and the `end-to-end` job in `.github/workflows/ci.yml` must stay green.

## test(comment): cover and harden the sticky pull request comment

Labels: Stellar Wave, complexity: medium, type: test

### Summary

Section 4 of `scripts/run.sh` creates or updates one comment marked `<!-- burnrate-report -->`. It is not
tested, ignores API errors on lookup, matches comments by any author, and a large report can exceed
GitHub's 65,536-character comment limit.

### Acceptance Criteria

- [ ] `test/run.test.sh` covers the create and update paths with a stub `gh` on `PATH`.
- [ ] Only comments written by the token's own user are updated.
- [ ] Reports over the limit are truncated with a note pointing to the job summary.
- [ ] README "Behaviour" section updated.

### Tech Stack

Bash, `gh api`, `scripts/run.sh`, `test/run.test.sh`.

## test(baseline): verify the baseline update pull request

Labels: Stellar Wave, complexity: medium, type: test

### Summary

`update-baseline: true` refreshes the baseline on pushes to the default branch and opens a pull request
from `burnrate/update-baseline`. The path is untested and leaves the checkout on another branch.

### Acceptance Criteria

- [ ] Tests use a local bare repository as `origin` and a stub `gh`.
- [ ] Cases: baseline changed (branch pushed, PR requested), unchanged (nothing pushed), existing PR.
- [ ] The original ref is checked out again afterwards.
- [ ] README documents the behaviour when the push itself contains a regression.

### Tech Stack

Bash, git, `scripts/run.sh` section 5.

## feat(install): download release binaries instead of compiling

Labels: Stellar Wave, complexity: medium, type: feature

### Summary

`cargo install` compiles the CLI on every run, which takes minutes. Depends on the `burnrate-cli`
issue "ci: release binaries with checksums".

### Acceptance Criteria

- [ ] New `burnrate-install: release` downloads the binary for the runner OS and verifies its SHA-256
      against the release's `SHA256SUMS`.
- [ ] A checksum mismatch fails the job with a clear message.
- [ ] `cargo` stays available as a fallback; README updated.

### Tech Stack

Bash, `curl`, `sha256sum`, GitHub release assets.

## ci: run the script tests on Windows and macOS runners

Labels: Stellar Wave, complexity: trivial, type: ci

### Summary

Only `ubuntu-latest` is tested. `scripts/run.sh` already accepts `C:`-style paths but this is not
checked on a real Windows runner.

### Acceptance Criteria

- [ ] `bash test/run.test.sh` runs on `ubuntu-latest`, `macos-latest` and `windows-latest`.
- [ ] Any path problem found is fixed; README lists the supported runners.

### Tech Stack

GitHub Actions matrix, Bash.

## docs: rename references after the repository becomes burnrate-action

Labels: Stellar Wave, complexity: trivial, type: docs

### Summary

The repository is named `ballast-action`, a name that belongs to another project. After a maintainer
renames it to `burnrate-action` on GitHub, every reference must follow.

### Acceptance Criteria

- [ ] No `ballast-action` reference remains in this repository or in `burnrate-cli` (README, docs,
      examples, `action.yml`).
- [ ] Examples use `burnrate667/burnrate-action`.

### Tech Stack

Markdown, YAML.
