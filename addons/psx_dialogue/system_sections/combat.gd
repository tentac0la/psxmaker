@tool
extends RefCounted
## Systems editor: the combat section.
## Split out of addons/psx_dialogue/system_editor.gd: static functions taking the PsxSystemEditor as `ed`;
## %s keeps a forward with the same signature for each.

static func _combat_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Combat")
	var c := ed._sub(ed.data, "combat")
	var checks: Array = [""] + ed.check_ids()
	var r := ed._row(ed._form, "turn order")
	ed._enum(r, c, "turn_order", ["party_first", "roll"], "party_first")
	ed._label(r, "CLASS damage = class field")
	ed._text(r, c, "class_damage_field", "e.g. damage")
	ed._label(r, "initiative check")
	ed._enum(r, c, "initiative_skill", checks)
	r = ed._row(ed._form, "party attack")
	ed._enum(r, c, "party_attack", ["roll", "auto"], "roll")
	ed._label(r, "default skill")
	ed._enum(r, c, "default_skill", checks)
	r = ed._row(ed._form, "enemy attack")
	ed._enum(r, c, "enemy_attack", ["target_defends", "roll", "auto"], "target_defends")
	ed._label(r, "defend skill")
	ed._enum(r, c, "defend_skill", checks)
	r = ed._row(ed._form, "damage")
	ed._enum(r, c, "damage", ["weapon", "by_band"], "weapon", true)
	ed._label(r, "critical")
	ed._enum(r, c, "critical_damage", ["none", "double", "max"], "none")
	if str(c.get("damage", "weapon")) == "by_band":
		var bb := ed._sub(c, "damage_by_band")
		r = ed._row(ed._form, "damage by band")
		for k in ["partial", "success", "critical"]:
			ed._label(r, k)
			ed._int(r, bb, k, 1, 0, 99)
	var op := ed._sub(c, "on_partial_attack")
	r = ed._row(ed._form, "on partial attack")
	ed._enum(r, op, "status", [""] + ed._content_ids("statuses"))
	ed._label(r, "rounds")
	ed._int(r, op, "rounds", 1, 0, 99)
	r = ed._row(ed._form, "defend partial harm x")
	ed._float(r, c, "defend_partial_damage", 0.5)
	ed._label(r, "rounding")
	ed._enum(r, c, "partial_damage_rounding", ["up", "down"])
	ed._check(ed._row(ed._form, "help action"), c, "help_action", "an action in a fight gets a downed ally up (BG3 Help)", false)
