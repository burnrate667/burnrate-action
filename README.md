# Burnrate Action

Fail a pull request when a Soroban contract change makes calls more expensive.

> The repository is currently named `ballast-action`; it is the Burnrate action and is due to be
> renamed `burnrate-action`. Examples below use the current name.

## Why it matters for Stellar

Every Soroban call pays for CPU instructions, ledger reads and writes, bytes, events and rent. A small
code change can raise those costs without any test failing. This action runs your tests, compares the
recorded resource usage with a committed baseline and blocks the merge when a limit is exceeded.

It wraps the [`burnrate` CLI](https://github.com/burnrate667/burnrate-cli).

## Quick start

1. In your contract crate, add the `burnrate` dev-dependency and call `burnrate::record` after the
   invocations you care about (see the CLI README).
2. Create and commit a baseline:

   ```sh
   cargo test
   burnrate baseline
   git add .burnrate/baseline.json
   ```

3. Add the workflow ([`examples/fee-gate.yml`](examples/fee-gate.yml)):

   ```yaml
   permissions:
     contents: read
     pull-requests: write

   steps:
     - uses: actions/checkout@v4
     - uses: burnrate667/ballast-action@main
       with:
         test-command: cargo test
         thresholds: "cpu:+5%,fee:+10%,write_bytes:+0"
   ```

The job needs a Rust toolchain; GitHub-hosted runners include `rustup`. No release tag exists yet, so
pin a commit SHA rather than `@main` for reproducible builds.

## Inputs

| Input | Default | Description |
|---|---|---|
| `test-command` | `cargo test` | Command that records measurements. Runs in `bash`. |
| `working-directory` | `.` | Directory for all commands. |
| `baseline` | `.burnrate/baseline.json` | Committed baseline file. |
| `measurements` | `target/burnrate` | Where tests write measurements. Passed to tests as `BURNRATE_DIR`. |
| `thresholds` | `cpu:+5%,fee:+10%` | Allowed growth per metric. |
| `fail-on-missing` | `false` | Fail when a baseline scenario was not measured. |
| `comment` | `true` | Create or update one pull request comment. |
| `update-baseline` | `false` | On pushes to the default branch, open a pull request with a new baseline. |
| `burnrate-install` | `cargo` | `cargo` builds the CLI from source, `path` uses a `burnrate` already on `PATH`. |
| `burnrate-source` | CLI repository URL | Git URL for `cargo install --git`. |
| `burnrate-ref` | `main` | Branch, tag or commit to install. |
| `github-token` | `github.token` | Token for comments and baseline pull requests. |

Metrics: `cpu`, `mem`, `read_entries`, `write_entries`, `read_bytes`, `write_bytes`,
`events_bytes`, `tx_size`, `fee`, `rent`, and `*` as the default for the rest.

## Outputs

| Output | Description |
|---|---|
| `regressed` | `true` when a threshold was exceeded. |
| `report-path` | Path of the Markdown report. |

The report is also written to the job summary.

## Behaviour

- A missing baseline does not fail the job; it only logs how to create one.
- Stale `*.json` files in the measurements directory are deleted before the tests run.
- `update-baseline` needs `contents: write`, `pull-requests: write` and the repository setting that
  lets Actions create pull requests. It force-pushes the branch `burnrate/update-baseline`.

## Compatibility

Works with whatever the installed `burnrate` version supports (currently `soroban-sdk` 30.x).
Written for `ubuntu-latest`.

## Current limitations

- CI runs the composite action with a stub CLI and verifies its report and status output. CLI
  installation, pull request comments, and baseline refresh require the permissions described above.
- The CLI is compiled on every run unless you cache `~/.cargo` or use `burnrate-install: path`.
- Pull requests from forks get a read-only token, so the comment is skipped with a warning.

## Security

`test-command` is executed as shell code: set it only from your own workflow file, never from pull
request titles, branch names or other untrusted text. Do not use `pull_request_target` to run untrusted
contract code. See [SECURITY.md](SECURITY.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and the issue backlog in [docs/ISSUES.md](docs/ISSUES.md).

## License

Apache-2.0, see [LICENSE](LICENSE).
