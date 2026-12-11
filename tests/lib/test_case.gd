## Base for the tests. A test is a Node with run(main), started by
## `--test=<path>` (main.gd) once a new game is up: `main.world` is the base.
## check() prints a PASS or FAIL line for each expectation; finish() prints
## the RESULT line tests/run_tests.sh reads, and quits (exit code 1 if
## anything failed).
extends Node

var passed := 0
var failed := 0


func check(name: String, ok: bool, info = "") -> void:
	if ok:
		passed += 1
		print("PASS ", name)
	else:
		failed += 1
		print("FAIL ", name, "  ", str(info))


func finish() -> void:
	var name: String = str(get_script().resource_path).get_file().get_basename()
	print("RESULT %s passed=%d failed=%d" % [name, passed, failed])
	get_tree().quit(1 if failed > 0 else 0)


## Whether Cataclysm: Bright Nights' content is loaded (the CBN suite), not
## only Outpost 6's own (the core suite). Checks on Cataclysm's own items and
## places go under `if cbn():` in a core test.
func cbn() -> bool:
	return Content.load_order().any(func(m): return str(m.id) == "bn")
