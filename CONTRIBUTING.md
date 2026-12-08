# Contributing

1. Pick an issue (see [docs/wave-issues.md](docs/wave-issues.md)) and say you are working on it.
2. Keep logic in `scripts/run.sh`, configured through environment variables, so it can be tested
   without GitHub. `action.yml` only maps inputs to those variables.
3. Pass inputs through `env:`; never interpolate `${{ inputs.* }}` into a `run:` script.
4. Test with `bash test/run.test.sh` and, if installed, `shellcheck scripts/run.sh test/run.test.sh`.
5. Use [Conventional Commits](https://www.conventionalcommits.org/), update `CHANGELOG.md`, and write
   `Closes #<issue>` in the pull request.
