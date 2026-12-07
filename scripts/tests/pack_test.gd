class_name PackTest
## godot --headless --path . --quit-after 400000 -- --pack-test
## Exports fu_classic and 24xx (+ its adventure), imports them into a temp area and under new ids
## (rename), checks files, prefixes and references, the full validator, and the rejections; then removes
## everything it wrote. Prints "[pack-test] PASS" or "[pack-test] FAIL: ...".

const TMP := "user://pack_test"
const ALL := {"adventures": true, "rooms": true, "dialogue": true, "story": true, "assets": true}


static func run() -> int:
	var fails: Array = []
	var undo: Array = []   # apply() results to roll back
	var expect := func(cond: bool, what: String):
		if not cond:
			fails.append(what)
		print("[pack-test] %s %s" % ["ok  " if cond else "FAIL", what])
	SystemPack.remove_tree(TMP)
	var out := TMP + "/out"
	# --- export
	var fu := SystemPack.export_pack("fu_classic", out, ALL)
	expect.call(fu["ok"], "export fu_classic")
	var x24 := SystemPack.export_pack("24xx", out, ALL)
	expect.call(x24["ok"], "export 24xx")
	if not fu["ok"] or not x24["ok"]:
		return _end(fails, undo)
	var fum: Dictionary = fu["manifest"]
	var paths: Array = fum["files"].map(func(f): return str(f["path"]))
	expect.call("data/systems/fu_classic/system.json" in paths and "data/systems/fu_classic/units.json" in paths, "fu pack lists its system files: %s" % str(paths))
	expect.call(str(fum["licence"]) == "CC BY 4.0" and str(fum["credit"]) != "" and int(fum["format_min"]) == 3, "fu manifest licence/credit/format")
	expect.call(FileAccess.file_exists(str(fu["zip"])) and FileAccess.file_exists(out + "/fu_classic/pack.json"), "fu folder and zip written")
	var xm: Dictionary = x24["manifest"]
	var xp: Array = xm["files"].map(func(f): return str(f["path"]))
	expect.call("data/adventures.json" in xp and xm["adventures"] == ["24xx_derelict"], "24xx pack carries its adventure")
	for r in ["dock", "hold", "engine", "bridge"]:
		expect.call(("rooms/24xx_derelict_%s.tscn" % r) in xp, "24xx pack has room " + r)
	expect.call(xp.any(func(p): return str(p).begins_with("data/dialogue/24xx_derelict_")), "24xx pack has dialogue")
	expect.call(xm["depends"].is_empty(), "24xx pack is self-contained now: %s" % str(xm["depends"]))
	for f in xm["files"]:   # hashes match the files on disk
		expect.call(SystemPack.sha256(FileAccess.get_file_as_bytes(out + "/24xx/" + str(f["path"]))) == str(f["sha256"]), "hash " + str(f["path"]))
	var bad := SystemPack.export_pack("fu_classic", TMP + "/nolic", ALL, {"licence": " "})
	expect.call(not bad["ok"] and str(bad["error"]).contains("licence"), "export refuses an empty licence")
	# --- import into a temp area: every file lands byte-equal
	var area := TMP + "/area/"
	var r1 := PackCli.import_path(str(fu["zip"]), "skip", "", area, true)
	expect.call(r1["ok"], "import fu zip into temp area: %s" % str(r1.get("errors", [])))
	for p in paths:
		if str(p) in SystemPack.MERGE_TABLES:   # merged tables hold only the pack's entries: each must equal the original
			var got := SystemPack.GameData_table_at(area, str(p))
			var orig := SystemPack.GameData_table_at("res://", str(p))
			expect.call(not got.is_empty() and got.keys().all(func(k): return orig.has(k) and JSON.stringify(orig[k]) == JSON.stringify(got[k])),
				"temp area entries of %s: %s" % [p, str(got.keys())])
			continue
		expect.call(FileAccess.get_file_as_bytes(area + str(p)) == FileAccess.get_file_as_bytes("res://" + str(p)), "temp area copy of " + str(p))
	# --- import fu under a new id (rename): prefixes and references rewritten, validator clean
	var r2 := PackCli.import_path(out + "/fu_classic", "rename", "pkfu", "res://", true)
	expect.call(r2["ok"], "import fu folder with rename: %s" % str(r2.get("errors", [])))
	if r2["ok"]:
		undo.append(r2["applied"])
		var sysj := GameData.table("systems/pkfu/system")
		var units := GameData.table("systems/pkfu/units")
		expect.call(units.has("pkfu_hero") and str(units["pkfu_hero"]["system"]) == "pkfu" and str(units["pkfu_hero"]["class"]) == "pkfu_hero", "pkfu units renamed")
		expect.call(sysj.get("classes", []).any(func(c): return str(c["id"]) == "pkfu_hero"), "pkfu class renamed")
		for p in SystemPack.walk("res://data/systems/pkfu"):
			expect.call(not SystemPack._has_token(FileAccess.get_file_as_string(p), "fu_classic") and not FileAccess.get_file_as_string(p).contains("fu_classic_"), "no fu_classic left in " + p)
		expect.call(r2["problems"].is_empty(), "validator after pkfu import: %s" % str(r2["problems"]))
	# --- 24xx + adventure under a new id: the adventure clashes and is renamed too
	var r3 := PackCli.import_path(str(x24["zip"]), "rename", "pk24", "res://", true)
	expect.call(r3["ok"], "import 24xx zip with rename: %s" % str(r3.get("errors", [])))
	if r3["ok"]:
		undo.append(r3["applied"])
		var advs := GameData.table("adventures")
		var na := "pk24_derelict"
		expect.call(advs.has(na) and str(advs[na]["system"]) == "pk24" and str(advs["24xx_derelict"]["system"]) == "24xx", "adventure copied as %s with system pk24" % na)
		expect.call(FileAccess.file_exists("res://data/systems/pk24/system.json"), "pk24 system written")
		var rooms_e: Array = r3["plan"]["entries"].filter(func(e): return str(e["path"]).begins_with("rooms/"))
		expect.call(not rooms_e.is_empty() and rooms_e.all(func(e): return str(e["path"]).begins_with("rooms/pk24_")),
			"rooms renamed with the system (24xx_ -> pk24_): %s" % str(rooms_e.map(func(e): return e["path"])))
		expect.call(r3["problems"].is_empty(), "validator after pk24 import: %s" % str(r3["problems"]))
	# --- skip policy: nothing conflicting is written
	var r4 := PackCli.import_path(out + "/fu_classic", "skip", "", "res://", true)
	expect.call(r4["ok"] and r4["applied"]["written"].is_empty(), "skip policy writes nothing over an existing system")
	# --- rejections
	var zp := ZIPPacker.new()
	zp.open(ProjectSettings.globalize_path(TMP + "/slip.zip"))
	for e in [["pack.json", FileAccess.get_file_as_bytes(out + "/fu_classic/pack.json")], ["../evil.json", "{}".to_utf8_buffer()]]:
		zp.start_file(str(e[0]))
		zp.write_file(e[1])
		zp.close_file()
	zp.close()
	var rs := PackCli.import_path(TMP + "/slip.zip", "skip", "", TMP + "/area2/", true)
	expect.call(not rs["ok"] and str(rs["errors"]).contains("zip-slip"), "zip with ../ rejected: %s" % str(rs.get("errors")))
	expect.call(not FileAccess.file_exists(TMP + "/evil.json"), "zip-slip file not written")
	expect.call(SystemPack.unsafe_path("/etc/passwd") != "" and SystemPack.unsafe_path("C:/x") != "", "absolute paths rejected")
	expect.call(SystemPack.disallowed("scripts/main.gd", "fu_classic") != "" and SystemPack.disallowed("data/systems/other/system.json", "fu_classic") != "", "paths outside the pack's folders rejected")
	for case in [["licence", "", "licence"], ["depends", [{"id": "no_such_system"}], "no_such_system"], ["format_min", 99, "format"],
			["engine_min", "99.0", "engine"], ["credit", "", "credit"]]:
		var pack := SystemPack.read_pack(out + "/fu_classic")
		pack["manifest"][case[0]] = case[1]
		var errs := SystemPack.check_pack(pack)
		expect.call(errs.any(func(m): return str(m).contains(str(case[2]))), "rejected: %s = %s (%s)" % [case[0], str(case[1]), str(errs)])
	var tamper := SystemPack.read_pack(out + "/fu_classic")
	tamper["files"]["data/systems/fu_classic/units.json"] = "{}".to_utf8_buffer()
	expect.call(SystemPack.check_pack(tamper).any(func(m): return str(m).contains("hash")), "tampered file rejected")
	return _end(fails, undo)


static func _end(fails: Array, undo: Array) -> int:
	undo.reverse()   # last import first: each undo restores the merge tables as they were before its own apply
	for a in undo:
		SystemPack.undo(a)
	SystemPack.remove_tree(TMP)
	GameState._ready()
	print("[pack-test] PASS" if fails.is_empty() else "[pack-test] FAIL: " + " | ".join(fails))
	return 0 if fails.is_empty() else 1
