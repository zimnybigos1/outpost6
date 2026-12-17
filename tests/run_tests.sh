#!/usr/bin/env bash
# Runs the tests headless and prints one line per test, then a summary.
#
#   tests/run_tests.sh                  the core suite: every *_test.gd in tests/, on Outpost 6's own
#                                       content only (as if Cataclysm weren't imported)
#   tests/run_tests.sh --cbn            the CBN suite, on Cataclysm: Bright Nights' imported content (it must
#                                       be imported: see tests/README.md): every test in tests/cbn/, and the
#                                       core tests marked "## suites: core cbn" (their checks on Cataclysm's
#                                       own things run only then)
#   tests/run_tests.sh --all            both
#   tests/run_tests.sh fire_test cbn/big_maps_test   (named tests: those in cbn/ get Cataclysm's content,
#                                       the rest Outpost 6's own)
#   tests/run_tests.sh --cbn horde_test (named tests, all on Cataclysm's content)
#   tests/run_tests.sh display/panel_drag_test   (needs a display: uses xvfb-run if there is one)
#
# Godot comes from $GODOT (default: "godot" on the PATH). $TEST_ARGS are added to
# every test's arguments. Each test's full output goes to tests/logs/<name>.log.
# Exit code: 0 if everything passed.
set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
TIMEOUT="${TEST_TIMEOUT:-900}"
mkdir -p tests/logs && touch tests/logs/.gdignore

# a list of "name content" lines: content is core (Outpost 6's own only) or cbn (with Cataclysm's)
core_tests() { for f in tests/*_test.gd; do n="${f#tests/}"; echo "${n%.gd} core"; done; }
cbn_tests() {
	for f in tests/*_test.gd; do
		grep -q '^## suites:.*cbn' "$f" && { n="${f#tests/}"; echo "${n%.gd} cbn"; }
	done
	for f in tests/cbn/*_test.gd; do n="${f#tests/}"; echo "${n%.gd} cbn"; done
}

runs=()
case "${1:-}" in
	"") mapfile -t runs < <(core_tests) ;;
	--all) mapfile -t runs < <(core_tests; cbn_tests) ;;
	--cbn)
		shift
		if [ $# -eq 0 ]; then mapfile -t runs < <(cbn_tests)
		else for t in "$@"; do runs+=("${t%.gd} cbn"); done; fi ;;
	*) for t in "$@"; do t="${t%.gd}"; [[ "$t" == cbn/* ]] && runs+=("$t cbn") || runs+=("$t core"); done ;;
esac

# the CBN suite needs Cataclysm's content imported in the game's user folder
needs_cbn=0
for r in "${runs[@]}"; do [[ "$r" == *" cbn" ]] && needs_cbn=1; done
if [ $needs_cbn = 1 ]; then
	udir="${XDG_DATA_HOME:-$HOME/.local/share}/godot/app_userdata/Outpost 6"
	if [ ! -f "$udir/mods/bn/modinfo.json" ]; then
		echo "The CBN suite needs Cataclysm: Bright Nights imported into $udir/mods/bn (see tests/README.md)."
		exit 2
	fi
fi

total_pass=0; total_fail=0; broken=(); start=$SECONDS
for r in "${runs[@]}"; do
	t="${r% *}"; content="${r##* }"
	file="tests/$t.gd"
	name="$t"; log="tests/logs/${t//\//_}.log"
	if [ "$content" = cbn ] && [[ "$t" != cbn/* ]]; then name="$t+cbn"; log="tests/logs/${t}+cbn.log"; fi
	if [ ! -f "$file" ]; then
		echo "$name: no such test"; broken+=("$name"); continue
	fi
	# extra arguments from the test's "## args:" header line (default seed 7)
	extra=$(grep -m1 '^## args:' "$file" | sed 's/^## args://')
	# the core suite runs on Outpost 6's own content; the CBN suite on Cataclysm's
	if [ "$content" = core ]; then extra="$extra --no-cbn"; else extra="${extra//--no-cbn/}"; fi
	extra="$extra ${TEST_ARGS:-}"
	seed="--seed=7"
	case "$extra" in *--seed=*) seed="" ;; esac
	cmd=("$GODOT" --headless --path . --fixed-fps 60 -- --autostart $seed $extra --test="$t")
	if [[ "$t" == display/* ]]; then
		cmd=("$GODOT" --path . --fixed-fps 60 -- --autostart $seed $extra --test="$t")
		if command -v xvfb-run > /dev/null; then cmd=(xvfb-run -a "${cmd[@]}"); fi
	fi
	t0=$SECONDS
	timeout "$TIMEOUT" "${cmd[@]}" > "$log" 2>&1
	secs=$((SECONDS - t0))
	result=$(grep -m1 '^RESULT ' "$log")
	errors=$(grep -c 'SCRIPT ERROR' "$log")
	if [ -z "$result" ]; then
		echo "$name: no result (crashed or timed out, see $log)"; broken+=("$name"); continue
	fi
	p=$(sed -n 's/.*passed=\([0-9]*\).*/\1/p' <<< "$result")
	f=$(sed -n 's/.*failed=\([0-9]*\).*/\1/p' <<< "$result")
	total_pass=$((total_pass + p)); total_fail=$((total_fail + f))
	line="$name: $p passed, $f failed ($secs s)"
	[ "$errors" -gt 0 ] && line="$line, $errors script errors"
	echo "$line"
	if [ "$f" -gt 0 ] || [ "$errors" -gt 0 ]; then
		broken+=("$name")
		grep '^FAIL ' "$log" | sed 's/^/    /'
	fi
done

echo
echo "$total_pass checks passed, $total_fail failed, in ${#runs[@]} tests ($(( (SECONDS - start) / 60 )) min)."
if [ ${#broken[@]} -gt 0 ]; then
	echo "Needs a look: ${broken[*]}"
	exit 1
fi
