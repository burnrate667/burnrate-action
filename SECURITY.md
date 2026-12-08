# Security policy

Report vulnerabilities privately through GitHub's "Report a vulnerability" button on this repository's
Security tab. Do not open a public issue.

## Scope notes

- The action runs `test-command` and your contract tests with the job's permissions. Grant only the
  permissions you need.
- `scripts/run.sh` removes `GH_TOKEN` and `GITHUB_TOKEN` from the environment of `test-command`, but
  `actions/checkout` stores the job token in `.git/config` unless `persist-credentials: false` is set,
  and your tests run code from the pull request. On pull request jobs use `persist-credentials: false`
  and `contents: read`; run `update-baseline` in a separate job on `push` (see
  `examples/fee-gate.yml`). Do not run untrusted code with a write token.
- Never use this action with `pull_request_target` on code from forks.
- No Stellar keys or network access are needed.

## Not audited

This action has not been audited. Its numbers come from the `soroban-sdk` test environment and are
estimates. A passing gate is neither a security review nor a fee guarantee.

## Supported versions

There is no release yet. Fixes land on `main`; pin a commit SHA and update it.
