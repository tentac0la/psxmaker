extends RuleModule
## The cellar one-shot's curse ("The Cellar", docs/CELLAR.md). Acts only while flag adventure_cellar is set.
## Every number lives in data/rules.json modules.cellar; the words live in data/cellar_rhyme.json.
##
## In dialogue (any line or choice):
##   "rhyme": "verse_2" | "verse_final" | "word" | "word_3" | "all"   spoken aloud: each trigger word in it raises
##       cellar_infection (and every living traveller's cellar_heard_<unit>), and mentor_infection when the sending
##       stone is in range. On a choice (Lu'un speaking) words she is immune to don't count.
##   "lang": "other"   said in another language: no infection at all.
##   "cellar": "satiate" | "slip" | "strain"   semantic satiation steps (see _op).
##   Text slots: {verse_1}..{verse_6}, {verse_final}, {rhyme_word}, {rhyme_word_N}, {meter}, {words_left}.
## Events: {"type": "cellar", "op": "reset", "loss": true, "peak": false} (the Mentor pulls the plug),
##   {"type": "cellar", "op": "doom"} (the Doomed Loop cutscene), {"type": "cellar", "op": "bad_end"}.
## After every conversation: the Mentor lost -> bad end; Lu'un past her edge -> reset; a traveller whose heard
## count reached their threshold succumbs (cellar_lost_<unit>, cellar_deaths + 1); all lost -> reset;
## otherwise Shemshime manifests (one variant per death, rooms/5e_cellar.tscn) and the fight starts.

var rhyme: Dictionary = {}
var _busy := false


func register() -> void:
	rhyme = GameState.load_json("res://data/cellar_rhyme.json")
	rules.hook("dialogue_line", _on_line)
	rules.hook("dialogue_choice", _on_choice)
	rules.hook("dialogue_text", _on_text)
	rules.hook("dialogue_event", _on_event)
	rules.hook("combat_end", _on_combat_end)
	if not Dialogue.finished.is_connected(_on_talk_done):
		Dialogue.finished.connect(_on_talk_done)


static func on() -> bool:
	return bool(GameState.get_flag("adventure_cellar", false))


# --- Words ------------------------------------------------------------------------------------

func words() -> Array:
	return (rhyme.get("trigger_words", []) as Array).map(func(w): return str(w).to_lower())


## How many words the satiation path walks through (one placeholder word while the list is empty).
func word_count() -> int:
	return maxi(1, words().size())


func word(i: int) -> String:
	var ws: Array = rhyme.get("trigger_words", [])
	return str(ws[i]) if i >= 0 and i < ws.size() else "[PLACEHOLDER word %d]" % (i + 1)


func verse(slot: String) -> String:
	return str(rhyme.get("verses", {}).get(slot, "[PLACEHOLDER %s]" % slot))


## Trigger words in a piece of text: [index, ...] (repeats count).
func words_in(text: String) -> Array:
	var ws := words()
	var out: Array = []
	var clean := RegEx.create_from_string("[^\\p{L}\\p{N}'\\s-]").sub(text.to_lower(), " ", true)
	for tok in clean.split(" ", false):
		var i := ws.find(tok)
		if i >= 0:
			out.append(i)
	return out


## What a "rhyme" tag says aloud, as word indices.
func spoken(tag: String) -> Array:
	var n := words().size()
	if tag == "all":
		return range(n)
	if tag == "word":
		var i := int(GameState.get_flag("cellar_word", 0))
		return [i] if i < n else []
	if tag.begins_with("word_"):
		var j := int(tag.substr(5)) - 1
		return [j] if j >= 0 and j < n else []
	return words_in(verse(tag))


func stone_near() -> bool:
	if GameState.get_flag("cellar_stone_wrapped", false):
		return false
	var main = _main()
	if main == null or main.room == null or main.leader() == null:
		return true   # no room to measure in (tests, cutscenes): assume the worst
	for it in main.room._interactables.get_children():
		if it is Interactable and str(it.uid).ends_with("_" + str(option("stone", "SendingStone"))):
			return main.leader().global_position.distance_to(it.global_position) <= float(option("stone_range", 4.0))
	return false


## Words said aloud. by_lu_un: words she is immune to don't count.
func speak(tag: String, by_lu_un: bool, lang := "common") -> void:
	if lang != "common":
		return
	var idx := spoken(tag)
	if by_lu_un:
		idx = idx.filter(func(i): return not GameState.get_flag("immune_%d" % (i + 1), false))
	var n := idx.size()
	if n == 0:
		return
	GameState.add_flag("cellar_infection", n)
	for uid in option("travellers", {}):
		if not GameState.get_flag("cellar_lost_" + str(uid), false):
			GameState.add_flag("cellar_heard_" + str(uid), n)
	if stone_near():
		GameState.add_flag("mentor_infection", n)
		GameState.set_flag("cellar_stone_reacted", true)
	_post("The rhyme spreads: cellar %d, Mentor %d" % [int(GameState.get_flag("cellar_infection", 0)), int(GameState.get_flag("mentor_infection", 0))])


func _post(t: String) -> void:
	var main = _main()
	if main and "hud" in main and main.hud:
		main.hud.post(t)


func _main():
	var s = Engine.get_main_loop().current_scene if Engine.get_main_loop() is SceneTree else null
	return s if s and s.has_method("load_room") else null


# --- Dialogue hooks ---------------------------------------------------------------------------

func _on_line(ctx: Dictionary) -> void:
	if not on():
		return
	var n: Dictionary = ctx["node"]
	if n.has("rhyme"):
		speak(str(n["rhyme"]), false, str(n.get("lang", "common")))
	if n.has("cellar"):
		_op(str(n["cellar"]))


func _on_choice(ctx: Dictionary) -> void:
	if not on():
		return
	var c: Dictionary = ctx["choice"]
	if c.has("rhyme"):
		speak(str(c["rhyme"]), true, str(c.get("lang", "common")))
	if c.has("cellar"):
		_op(str(c["cellar"]))


## Semantic satiation: say the current word again (satiate), push through when it fails to slip (strain),
## or let it go (slip: immune to it, on to the next; all of them -> immune_all).
func _op(op: String) -> void:
	match op:
		"satiate":
			GameState.add_flag("lu_un_infection", 1)
			GameState.add_flag("cellar_satiation", 1)
			if stone_near():
				GameState.add_flag("mentor_infection", 1)
		"strain":
			GameState.add_flag("lu_un_infection", 2)
		"slip":
			var i := int(GameState.get_flag("cellar_word", 0))
			GameState.set_flag("immune_%d" % (i + 1), true)
			GameState.set_flag("cellar_word", i + 1)
			GameState.set_flag("cellar_satiation", 0)
			GameState.set_flag("lu_un_infection", maxi(0, int(GameState.get_flag("lu_un_infection", 0)) - 2))
			if i + 1 >= word_count():
				GameState.set_flag("immune_all", true)
	GameState.set_flag("cellar_over_edge", int(GameState.get_flag("lu_un_infection", 0)) >= int(option("lu_un_edge", 8)))
	GameState.set_flag("cellar_can_slip", int(GameState.get_flag("cellar_satiation", 0)) >= int(option("satiation_min", 3)))


func _on_text(ctx: Dictionary) -> void:
	var t := str(ctx["text"])
	for slot in rhyme.get("verses", {}):
		t = t.replace("{%s}" % slot, verse(str(slot)))
	var i := int(GameState.get_flag("cellar_word", 0))
	t = t.replace("{rhyme_word}", word(mini(i, word_count() - 1)))
	for j in range(maxi(word_count(), 9), 0, -1):
		t = t.replace("{rhyme_word_%d}" % j, word(j - 1))
	var edge := int(option("lu_un_edge", 8))
	var inf := mini(int(GameState.get_flag("lu_un_infection", 0)), edge)
	t = t.replace("{meter}", "[%s%s] %d/%d" % ["#".repeat(inf), "-".repeat(edge - inf), inf, edge])
	t = t.replace("{words_left}", str(maxi(0, word_count() - i)))
	ctx["text"] = t


func _on_event(ctx: Dictionary) -> void:
	var ev: Dictionary = ctx["event"]
	if str(ev.get("type", "")) != "cellar":
		return
	ctx["handled"] = true
	match str(ev.get("op", "")):
		"reset":
			await reset(bool(ev.get("loss", true)), bool(ev.get("peak", false)))
		"doom":
			await _cutscene(str(option("doomed", "cellar_doomed")))
		"bad_end":
			await _cutscene(str(option("bad_end", "cellar_mentor_lost")))


func _on_combat_end(ctx: Dictionary) -> void:
	if not on() or ctx["party_alive"]:
		return
	ctx["defeat_handled"] = true   # Lu'un falls: the Mentor pulls the plug instead of a game over
	call_deferred("_reset_after_defeat")


func _reset_after_defeat() -> void:
	await get_tree().create_timer(1.0).timeout
	await reset(true, false)


# --- After each conversation ------------------------------------------------------------------

func _on_talk_done() -> void:
	if not on() or _busy:
		return
	call_deferred("_after_talk")


func _after_talk() -> void:
	if _busy or Dialogue.active:
		return
	var main = _main()
	if main == null:
		return
	if int(GameState.get_flag("mentor_infection", 0)) >= int(option("mentor_limit", 5)):
		await _cutscene(str(option("bad_end", "cellar_mentor_lost")))
		return
	if GameState.get_flag("cellar_over_edge", false):
		await reset(true, false)
		return
	var fallen: Array = []
	for uid in option("travellers", {}):
		var need := int(option("travellers", {})[uid])
		if not GameState.get_flag("cellar_lost_" + str(uid), false) and int(GameState.get_flag("cellar_heard_" + str(uid), 0)) >= need:
			fallen.append(str(uid))
			break   # one person at a time
	if fallen.is_empty():
		return
	_busy = true
	for uid in fallen:
		GameState.set_flag("cellar_lost_" + uid, true)
		GameState.add_flag("cellar_deaths", 1)
		for u in main.room.get_units():
			if u.unit_id == uid:
				GameState.mark_dead(main.room.room_id, u.uid)
		_post("%s goes quiet." % str(GameState.units_db.get(uid, {}).get("name", uid)))
	var all_lost: bool = (option("travellers", {}) as Dictionary).keys().all(func(k): return GameState.get_flag("cellar_lost_" + str(k), false))
	if all_lost:   # the cellar falls
		_busy = false
		await reset(true, false)
		return
	await main.load_room(str(option("room", "5e_cellar")), "start")   # Shemshime stands where they fell
	await get_tree().process_frame
	_busy = false
	main.mode = main.Mode.DIALOGUE
	Dialogue.context = {"room": main.room.room_id}
	Dialogue.start("cellar_shemshime")   # its last line starts the fight


# --- Resets and endings -----------------------------------------------------------------------

## The Mentor pulls the plug. loss: Stress + 1; peak: Stress jumps to stress_peak (a failed last shot).
## Keeps loop, Stress, notes and the Mentor's infection; clears the per-loop flags and the room.
func reset(loss: bool, peak: bool) -> void:
	var main = _main()
	if main == null:
		return
	_busy = true
	if int(GameState.get_flag("mentor_infection", 0)) >= int(option("mentor_limit", 5)):
		_busy = false
		await _cutscene(str(option("bad_end", "cellar_mentor_lost")))
		return
	var loop := int(GameState.get_flag("loop", 1))
	if loss:
		GameState.add_flag("Stress", 1)
	if peak:
		GameState.set_flag("Stress", maxi(int(GameState.get_flag("Stress", 0)), int(option("stress_peak", 5))))
	GameState.set_flag("note_loop_%d" % loop, true)   # Lu'un's notes from this loop
	if GameState.get_flag("heard_millstone", false):
		GameState.set_flag("note_millstone", true)
	if int(GameState.get_flag("cellar_deaths", 0)) > 0:
		GameState.set_flag("note_spread", true)
	if GameState.get_flag("cellar_stone_reacted", false):
		GameState.set_flag("note_stone", true)
	GameState.set_flag("loop", mini(loop + 1, int(option("max_loop", 4))))
	var prefixes: Array = option("per_loop", ["cellar_"])
	for k in GameState.flags.keys():
		for p in prefixes:
			if str(k).begins_with(str(p)):
				GameState.flags.erase(k)
				break
	GameState.room_state.erase(str(option("room", "5e_cellar")))
	for u in main.party:
		if not u.alive:
			u.revive(1)
		u.heal(u.max_hp)
	main.mode = main.Mode.DIALOGUE
	Dialogue.context = {}
	Dialogue.start(str(option("reset_dialogue", "cellar_mentor_reset")))
	await Dialogue.finished
	await main.load_room(str(option("room", "5e_cellar")), "start")
	_busy = false
	print("[cellar] reset -> loop %d, Stress %d, Mentor %d" % [int(GameState.get_flag("loop", 1)), int(GameState.get_flag("Stress", 0)), int(GameState.get_flag("mentor_infection", 0))])


func _cutscene(id: String) -> void:
	var main = _main()
	if main == null:
		return
	_busy = true
	GameState.set_flag("cellar_ending", id)
	await main.cutscenes.play(id)
