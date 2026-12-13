class_name QuestBook
## Staged quests: data/quests/<id>.json (Story > Quests, "Staged" list). Format (format 1):
##   {"format": 1, "name": "...", "desc": "...",
##    "start_if": "<condition>",          # optional: starts by itself once this holds (else an event starts it)
##    "stages": [{"id": "find", "text": "journal line",
##                "objectives": [{"text": "...", "done_if": "<condition>"}],
##                "on_complete": {"set": {flag: value}, "give": {item: n}, "gold": 0, "xp": 0, "next_stage": "<id>"}}],
##    "fail_if": "<condition>",
##    "rewards": {"set": {...}, "give": {...}, "gold": 0, "xp": 0}}   # on completing the quest
## A stage completes when all its objectives are done (each objective ticks once its done_if holds and
## stays ticked). Then on_complete runs and the quest moves to next_stage, or completes if next_stage is "".
## A stage without objectives waits for an event command (quest_advance). Conditions are the usual
## language: flags, has_<item>, <room>_cleared, faction_<id> >= 10...
## The flag "quest_<id>" mirrors progress for conditions: 0 unknown, 1.. stage number (1 = first), 99 done, -1 failed.
## Runtime state: GameState.quest_log {id: {"stage": index, "objectives": [bool]}} (saved).

const DIR := "res://data/quests"
const FORMAT := 1
const DONE := 99
const FAILED := -1


static func load_all() -> Dictionary:
	var out := {}
	var da := DirAccess.open(DIR)
	if da == null:
		return out
	for f in da.get_files():
		if f.get_extension() != "json":
			continue
		var d = JSON.parse_string(FileAccess.get_file_as_string("%s/%s" % [DIR, f]))
		if d is Dictionary:
			out[f.get_basename()] = migrate(d)
	return out


## Upgrades an older quest file in memory (DataFormats calls the same step when saving files).
static func migrate(d: Dictionary) -> Dictionary:
	if not d.has("format"):
		d["format"] = FORMAT
	return d


static func flag(qid: String) -> String:
	return "quest_" + qid


static func status(gs, qid: String) -> int:
	return int(gs.flags.get(flag(qid), 0))


static func stage_index(q: Dictionary, sid: String) -> int:
	var st: Array = q.get("stages", [])
	for i in st.size():
		if str(st[i].get("id", "")) == sid:
			return i
	return -1


static func start(gs, qid: String) -> void:
	if not gs.quest_files.has(qid) or status(gs, qid) != 0:
		return
	_enter(gs, qid, 0, "New quest")


static func advance(gs, qid: String, to_stage := "") -> void:
	var q: Dictionary = gs.quest_files.get(qid, {})
	if q.is_empty():
		return
	if status(gs, qid) == 0:
		start(gs, qid)
	if status(gs, qid) == DONE or status(gs, qid) == FAILED:
		return
	if to_stage != "":
		var i := stage_index(q, to_stage)
		if i >= 0:
			_enter(gs, qid, i, "Quest updated")
		return
	_finish_stage(gs, qid)


static func complete(gs, qid: String) -> void:
	var q: Dictionary = gs.quest_files.get(qid, {})
	if q.is_empty() or status(gs, qid) == DONE or status(gs, qid) == FAILED:
		return
	_apply(gs, q.get("rewards", {}))
	gs.set_flag(flag(qid), DONE)
	gs.quest_announce.emit(qid, "Quest complete: " + str(q.get("name", qid)))


static func fail(gs, qid: String) -> void:
	var q: Dictionary = gs.quest_files.get(qid, {})
	if q.is_empty() or status(gs, qid) == DONE or status(gs, qid) == FAILED:
		return
	gs.set_flag(flag(qid), FAILED)
	gs.quest_announce.emit(qid, "Quest failed: " + str(q.get("name", qid)))


## Re-checks every staged quest (after each flag or inventory change). Loops so a stage whose
## objectives already hold completes at once.
static func update(gs) -> void:
	for _pass in 8:
		var changed := false
		for qid in gs.quest_files:
			var q: Dictionary = gs.quest_files[qid]
			var s := status(gs, qid)
			if s == 0:
				if str(q.get("start_if", "")) != "" and Rules.eval(str(q["start_if"])):
					start(gs, qid)
					changed = true
				continue
			if s == DONE or s == FAILED:
				continue
			if str(q.get("fail_if", "")) != "" and Rules.eval(str(q["fail_if"])):
				fail(gs, qid)
				changed = true
				continue
			var ql: Dictionary = gs.quest_log.get(qid, {})
			var i := int(ql.get("stage", 0))
			var stages: Array = q.get("stages", [])
			if i >= stages.size():
				continue
			var objs: Array = stages[i].get("objectives", [])
			if objs.is_empty():
				continue
			var ticks: Array = ql.get("objectives", [])
			ticks.resize(objs.size())
			var all := true
			for k in objs.size():
				if ticks[k] != true:
					var cond := str(objs[k].get("done_if", ""))
					ticks[k] = cond != "" and Rules.eval(cond)
				all = all and ticks[k] == true
			ql["objectives"] = ticks
			gs.quest_log[qid] = ql
			if all:
				_finish_stage(gs, qid)
				changed = true
		if not changed:
			return


static func _enter(gs, qid: String, i: int, tag: String) -> void:
	var q: Dictionary = gs.quest_files[qid]
	var stages: Array = q.get("stages", [])
	if stages.is_empty():
		gs.set_flag(flag(qid), 1)
		return
	i = clampi(i, 0, stages.size() - 1)
	gs.quest_log[qid] = {"stage": i, "objectives": []}
	gs.set_flag(flag(qid), i + 1)
	gs.quest_announce.emit(qid, "%s: %s" % [tag, q.get("name", qid)])


static func _finish_stage(gs, qid: String) -> void:
	var q: Dictionary = gs.quest_files[qid]
	var stages: Array = q.get("stages", [])
	var i := int(gs.quest_log.get(qid, {}).get("stage", 0))
	if i >= stages.size():
		complete(gs, qid)
		return
	var oc: Dictionary = stages[i].get("on_complete", {})
	_apply(gs, oc)
	var nxt := str(oc.get("next_stage", ""))
	var ni := stage_index(q, nxt) if nxt != "" else -1
	if ni >= 0:
		_enter(gs, qid, ni, "Quest updated")
	else:
		complete(gs, qid)


static func _apply(gs, r: Dictionary) -> void:
	var setf: Dictionary = r.get("set", {})
	for f in setf:
		gs.set_flag(str(f), setf[f])
	var give: Dictionary = r.get("give", {})
	for it in give:
		gs.add_item(str(it), int(give[it]))
	if int(r.get("gold", 0)) != 0:
		gs.add_item("gold", int(r["gold"]))
	if int(r.get("xp", 0)) > 0:
		gs.add_xp(int(r["xp"]))


## Journal lines (BBCode) for started quests: [active_lines, finished_lines].
static func journal(gs) -> Array:
	var active: Array = []
	var done: Array = []
	for qid in gs.quest_files:
		var q: Dictionary = gs.quest_files[qid]
		var s := status(gs, qid)
		if s == 0:
			continue
		if s == DONE or s == FAILED:
			done.append("[b]%s[/b]  %s" % [q.get("name", qid), "[color=#7aff8a](done)[/color]" if s == DONE else "[color=#ff7a7a](failed)[/color]"])
			continue
		var ql: Dictionary = gs.quest_log.get(qid, {})
		var stages: Array = q.get("stages", [])
		var i := int(ql.get("stage", 0))
		var line := "[b]%s[/b]" % q.get("name", qid)
		if i < stages.size():
			line += "\n  " + str(stages[i].get("text", ""))
			var objs: Array = stages[i].get("objectives", [])
			var ticks: Array = ql.get("objectives", [])
			for k in objs.size():
				var ok: bool = k < ticks.size() and ticks[k] == true
				line += "\n   %s %s" % ["[x]" if ok else "[ ]", str(objs[k].get("text", ""))]
		active.append(line)
	return [active, done]


## Reference problems in one quest (Story > Quests and the data validator).
static func problems(id: String, q: Dictionary, items: Dictionary) -> Array:
	var msgs: Array = []
	var ids := {}
	var stages: Array = q.get("stages", [])
	if stages.is_empty():
		msgs.append("%s: no stages." % id)
	for st in stages:
		var sid := str(st.get("id", ""))
		if sid == "" or ids.has(sid):
			msgs.append("%s: stage id '%s' is empty or repeated." % [id, sid])
		ids[sid] = true
	for st in stages:
		var nx := str(st.get("on_complete", {}).get("next_stage", ""))
		if nx != "" and not ids.has(nx):
			msgs.append("%s: stage %s goes to unknown stage '%s'." % [id, st.get("id", ""), nx])
		for it in st.get("on_complete", {}).get("give", {}):
			if not items.has(it) and it != "gold":
				msgs.append("%s: stage %s gives unknown item '%s'." % [id, st.get("id", ""), it])
	for it in q.get("rewards", {}).get("give", {}):
		if not items.has(it) and it != "gold":
			msgs.append("%s: rewards give unknown item '%s'." % [id, it])
	return msgs
