#!/usr/bin/env bash
# Tests scripts/run.sh against a fake `burnrate` binary. No network needed.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   - $1"; else echo "FAIL - $1 (expected '$3', got '$2')"; fail=1; fi; }

mkdir -p "$tmp/bin" "$tmp/work"
cat > "$tmp/bin/burnrate" <<'FAKE'
#!/usr/bin/env bash
# Fake CLI: `compare` exits with $FAKE_STATUS and prints a markdown line.
case "$1" in
  compare) echo "fake compare report"; exit "${FAKE_STATUS:-0}" ;;
  report) echo "fake report"; exit 0 ;;
  baseline) exit 0 ;;
esac
FAKE
chmod +x "$tmp/bin/burnrate"

run() {
  ( cd "$tmp/work" && PATH="$tmp/bin:$PATH" \
    BURNRATE_INSTALL=path BURNRATE_TEST_COMMAND="${TEST_CMD:-true}" \
    BURNRATE_BASELINE=baseline.json BURNRATE_MEASUREMENTS=m \
    BURNRATE_THRESHOLDS="cpu:+5%" BURNRATE_COMMENT=false \
    BURNRATE_REPORT_PATH="$tmp/report.md" GITHUB_OUTPUT="$tmp/out" \
    bash "$here/scripts/run.sh" >/dev/null 2>&1 )
  echo $?
}

: > "$tmp/out"
check "no baseline passes" "$(run)" 0
echo '{}' > "$tmp/work/baseline.json"
FAKE_STATUS=0 check "clean compare passes" "$(FAKE_STATUS=0 run)" 0
check "regression fails" "$(FAKE_STATUS=1 run)" 1
grep -q "regressed=true" "$tmp/out"; check "regressed output set" "$?" 0
check "cli error propagates" "$(FAKE_STATUS=2 run)" 2
check "failing tests fail the job" "$(TEST_CMD=false run)" 1

mkdir -p "$tmp/work/m"
echo stale > "$tmp/work/m/old.json"
echo keep > "$tmp/work/m/notes.txt"
run >/dev/null
check "stale measurements removed" "$(if [ -e "$tmp/work/m/old.json" ]; then echo present; fi)" ""
check "other files kept" "$(if [ -e "$tmp/work/m/notes.txt" ]; then echo present; fi)" present
# The test command must see the same absolute directory the script reads.
check "tests receive an absolute BURNRATE_DIR" \
  "$(TEST_CMD="[ \"\$BURNRATE_DIR\" = \"\$(pwd)/m\" ]" run)" 0
check "test commands do not inherit publishing credentials" \
  "$(GH_TOKEN=fixture GITHUB_TOKEN=fixture TEST_CMD="[ -z \"\${GH_TOKEN:-}\${GITHUB_TOKEN:-}\" ]" run)" 0

# --- Release binary installation & SHA-256 verification tests ---
mkdir -p "$tmp/release_srv" "$tmp/fake_curl_bin" "$tmp/pkg"
cp "$tmp/bin/burnrate" "$tmp/pkg/burnrate"
tar -czf "$tmp/release_srv/burnrate-x86_64-unknown-linux-gnu.tar.gz" -C "$tmp/pkg" burnrate
valid_sha="$(sha256sum "$tmp/release_srv/burnrate-x86_64-unknown-linux-gnu.tar.gz" | awk '{print $1}')"
printf '%s  burnrate-x86_64-unknown-linux-gnu.tar.gz\n' "$valid_sha" > "$tmp/release_srv/SHA256SUMS"

cat > "$tmp/fake_curl_bin/curl" <<'FAKECURL'
#!/usr/bin/env bash
out=""
url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
file="${url##*/}"
src="${FAKE_RELEASE_DIR}/${file}"
[ -f "$src" ] || exit 22
cp "$src" "$out"
FAKECURL
chmod +x "$tmp/fake_curl_bin/curl"

run_release() {
  ( cd "$tmp/work" && PATH="$tmp/fake_curl_bin:/usr/bin:/bin" \
    FAKE_RELEASE_DIR="$tmp/release_srv" \
    BURNRATE_INSTALL=release BURNRATE_TARGET="x86_64-unknown-linux-gnu" \
    BURNRATE_RELEASE_BASE_URL="https://example.test/releases/v0.1.0" \
    BURNRATE_TEST_COMMAND="true" BURNRATE_BASELINE=baseline.json \
    BURNRATE_MEASUREMENTS=m BURNRATE_THRESHOLDS="cpu:+5%" BURNRATE_COMMENT=false \
    BURNRATE_REPORT_PATH="$tmp/report.md" GITHUB_OUTPUT="$tmp/out" \
    RUNNER_TEMP="$tmp/runner_tmp" \
    bash "$here/scripts/run.sh" >"$tmp/rel.log" 2>&1 )
  echo $?
}

check "release install succeeds with valid SHA256SUMS" "$(run_release)" 0

printf '0000000000000000000000000000000000000000000000000000000000000000  burnrate-x86_64-unknown-linux-gnu.tar.gz\n' > "$tmp/release_srv/SHA256SUMS"
check "release install fails on SHA256 checksum mismatch" "$(run_release)" 2
grep -qi "checksum mismatch" "$tmp/rel.log"; check "checksum mismatch logs clear message" "$?" 0

printf '%s  burnrate-other-target.tar.gz\n' "$valid_sha" > "$tmp/release_srv/SHA256SUMS"
check "release install fails when asset missing from SHA256SUMS" "$(run_release)" 2

check "unsupported burnrate-install mode fails cleanly" "$(
  ( cd "$tmp/work" && BURNRATE_INSTALL=invalid BURNRATE_TEST_COMMAND=true \
    BURNRATE_BASELINE=baseline.json BURNRATE_MEASUREMENTS=m BURNRATE_THRESHOLDS="cpu:+5%" \
    BURNRATE_COMMENT=false bash "$here/scripts/run.sh" >/dev/null 2>&1 ); echo $?
)" 2
exit $fail
