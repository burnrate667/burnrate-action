# Starter Wave backlog

Each item can be opened as a GitHub issue. Test command for all of them:
`bash test/run.test.sh`.

## 1. End-to-end workflow against a sample contract (Medium, 150)

- **Context:** the gate script is only tested with a stub CLI; the action has never run on GitHub.
- **Scope:** a CI job that uses `./` on a checkout of the CLI repository's `examples/token-contract`,
  once passing and once failing (`--features regression`).
- **Hints:** `.github/workflows/ci.yml`; use `continue-on-error` and assert `outputs.regressed`.
- **Done:** both cases run on pull requests and the README limitation is removed.

## 2. Harden the sticky comment (Medium, 150)

- **Context:** the comment step is untested, ignores API errors on lookup, and large reports can exceed
  GitHub's comment size limit.
- **Scope:** test create and update paths with a stub `gh`; truncate oversized reports with a link to
  the job summary; match only comments written by the token's own user.
- **Hints:** section 4 of `scripts/run.sh`; the table is already collapsed by the CLI.
- **Done:** stub tests cover create, update and truncation.

## 3. Test and improve the baseline update pull request (Medium, 150)

- **Context:** `update-baseline` exists but is unverified, and it leaves the checkout on another branch.
- **Scope:** test with a local bare repository and a stub `gh`; skip when a regression is present unless
  a new input allows it; restore the original ref.
- **Hints:** section 5 of `scripts/run.sh`.
- **Done:** tests cover changed, unchanged and regressed baselines.

## 4. Install released binaries instead of compiling (Medium, 150)

- **Context:** `cargo install` compiles the CLI on every run.
- **Scope:** download a release binary and verify its SHA-256; keep `cargo` as a fallback.
- **Hints:** needs a release workflow in `burnrate-cli` first.
- **Done:** install takes seconds on Linux and the checksum mismatch path fails the job.

## 5. Windows and macOS runner support (Trivial, 100)

- **Context:** only `ubuntu-latest` is targeted.
- **Scope:** run the script tests on an OS matrix and fix path issues.
- **Hints:** `RUNNER_TEMP` on Windows contains backslashes.
- **Done:** the matrix is green and the README lists the supported runners.

## 6. Rename the repository to `burnrate-action` (Trivial, 100, maintainer)

- **Context:** `ballast-action` is another project's name.
- **Scope:** rename on GitHub (needs a maintainer), then update README, examples and the CLI README.
- **Hints:** search for `ballast-action`.
- **Done:** no reference to the old name remains.
