class_name LancerLevelUp
extends CanvasLayer
## Lancer level-up: a new license level raises one HASE value (hull, agility, systems, engineering) by 1.
## Opened from the Party tab (Ruleset.ui_path("level_up")); applies Unit.level_up with the matching 5e-slot stat.

signal done

var unit: Unit
var _title: Label
var _box: VBoxContainer


func _ready() -> void:
	layer = 25
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.8)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	_box = VBoxContainer.new()
	_box.position = Vector2(120, 60)
	_box.size = Vector2(400, 300)
	add_child(_box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 15)
	_box.add_child(_title)


func open(u: Unit) -> void:
	unit = u
	while _box.get_child_count() > 1:
		var c := _box.get_child(1)
		_box.remove_child(c)
		c.queue_free()
	_title.text = "%s: license level %d -> %d. Raise one mech skill by 1." % [u.display_name, u.level, u.level + 1]
	var rs := Rules.ruleset as RulesetLancer
	for k in RulesetLancer.HASE:
		var cur := rs.hase_value(u, k)
		var b := Button.new()
		b.text = "%s  %d -> %d" % [k.capitalize(), cur, cur + 1]
		b.disabled = cur >= int(rs.lrules().get("hase_cap", 6))
		b.pressed.connect(_pick.bind(str(RulesetLancer.HASE_STAT[k])))
		_box.add_child(b)
	visible = true


func _pick(stat: String) -> void:
	unit.level_up("", stat)
	Audio.sfx("level_up")
	visible = false
	done.emit()
