# Security policy

Report vulnerabilities privately through GitHub's "Report a vulnerability" button on this repository's
Security tab. Do not open a public issue.

## Scope notes

- The action runs `test-command` and your contract tests with the job's permissions. Grant only the
  permissions you need.
- `github-token` is present in the environment of the whole script step, including your tests. Use
  `contents: read` unless `update-baseline` is enabled, and do not run untrusted code with a write token.
- Never use this action with `pull_request_target` on code from forks.
- No Stellar keys or network access are needed.
