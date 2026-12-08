# Changelog

This project follows [Semantic Versioning](https://semver.org/). No release has been tagged yet.

## Unreleased

### Added

- Composite action that runs tests, compares measurements with a baseline and fails on regressions.
- Sticky pull request comment and job summary.
- Optional baseline update pull request on the default branch.
- Local tests for the gate script.
- `end-to-end` CI job that runs the action with the real CLI on the example contract.
- `examples/fee-gate.yml` splits the pull request gate (read-only, no persisted credentials) from the
  baseline refresh job.
- `scripts/create-issues.sh` and `docs/wave-issues.md` for Stellar Wave issues.
