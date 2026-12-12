#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export TMPDIR="$work/" PATH="$work:$PATH"

cat > "$work/swiftc" <<'COMPILER'
#!/bin/bash
output=${!#}
cat > "$output" <<'HARNESS'
#!/bin/bash
echo "fixture output"
kill -TERM "$$"
HARNESS
chmod +x "$output"
COMPILER
printf '#!/bin/bash\nexit 1\n' > "$work/node"
chmod +x "$work/swiftc" "$work/node"

status=0
./Scripts/run-tests.sh calc-test > "$work/report" 2>&1 || status=$?
[[ $status == 1 ]]
grep -q '1 of 1 harness(es) failed' "$work/report"
grep -q 'crashed (signal 15)' "$work/report"
grep -q 'fixture output' "$work/tinycast-harness/calc-test.log"
[[ $(grep -c '^\[' "$work/report") == 1 ]]

status=0
./Scripts/run-tests.sh opencode-catalog-test > "$work/preflight" 2>&1 || status=$?
[[ $status == 2 ]]
grep -q 'Node.js could not start' "$work/preflight"
echo 'PASS  A signalled test counts once and Node failures are caught before dispatch.'
