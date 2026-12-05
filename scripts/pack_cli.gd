class_name PackCli
## Headless pack commands (the title screen runs them and quits):
##   -- --pack-export <system_id> <out_dir> [--pack-no-adventures]
##   -- --pack-import <folder|zip> [--pack-on-conflict skip|overwrite|rename] [--pack-new-id <id>]
##   -- --pack-test   (scripts/tests/pack_test.gd)


static func wants(args: PackedStringArray) -> bool:
	return "--pack-export" in args or "--pack-import" in args or "--pack-test" in args


static func _arg(args: PackedStringArray, flag: String, dflt := "") -> String:
	var at := args.find(flag)
	return args[at + 1] if at >= 0 and at + 1 < args.size() else dflt


static func run(args: PackedStringArray) -> int:
	if "--pack-test" in args:
		return PackTest.run()
	if "--pack-export" in args:
		var at := args.find("--pack-export")
		if at + 2 >= args.size():
			print("[pack] usage: --pack-export <system_id> <out_dir>")
			return 1
		var all := not "--pack-no-adventures" in args
		var r := SystemPack.export_pack(args[at + 1], args[at + 2], {"adventures": all, "rooms": all, "dialogue": all, "story": all, "assets": all})
		if not r["ok"]:
			print("[pack] EXPORT FAILED: ", r["error"])
			return 1
		for w in r["warnings"]:
			print("[pack] warning: ", w)
		print("[pack] exported %d file(s) to %s and %s" % [r["manifest"]["files"].size(), r["folder"], r["zip"]])
		return 0
	var path := _arg(args, "--pack-import")
	var res := import_path(path, _arg(args, "--pack-on-conflict", "skip"), _arg(args, "--pack-new-id"))
	return 0 if res["ok"] else 1


## Read, check, plan, write, re-validate. Returns {ok, errors, plan, applied, problems}.
static func import_path(path: String, policy: String, new_id := "", dest_root := "res://", quiet := false) -> Dictionary:
	if not policy in SystemPack.POLICIES:
		return _fail(["--pack-on-conflict must be skip, overwrite or rename"], quiet)
	var pack := SystemPack.read_pack(path)
	if not pack["ok"]:
		return _fail(pack["errors"], quiet)
	var errs := SystemPack.check_pack(pack, dest_root)
	if not errs.is_empty():
		return _fail(errs, quiet)
	var pl := SystemPack.plan(pack, policy, new_id, dest_root)
	if not pl["ok"]:
		return _fail(pl["errors"], quiet)
	if not quiet:
		for line in SystemPack.describe(pl):
			print("[pack] ", line)
	var applied := SystemPack.apply(pl, dest_root)
	var problems: Array = []
	if dest_root == "res://":
		GameState._ready()   # reload the tables with the new content, then the full validator
		problems = DataValidator.validate()
	if not quiet:
		for p in problems:
			print("[pack] problem: ", p)
		print("[pack] imported %s: %d file(s) written, %d conflict(s), %d problem(s)" % [pl["id"], applied["written"].size(), pl["conflicts"], problems.size()])
	return {"ok": true, "errors": [], "plan": pl, "applied": applied, "problems": problems}


static func _fail(errs: Array, quiet: bool) -> Dictionary:
	if not quiet:
		for e in errs:
			print("[pack] IMPORT REJECTED: ", e)
	return {"ok": false, "errors": errs}
