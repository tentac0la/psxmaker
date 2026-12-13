@tool
extends StoryBase
## Story > Generator: pre-run settings for the procedural campaign generator (scripts/worldgen/campaign_gen.gd,
## docs/WORLDGEN_GUIDE.md). Preview (dry run: counts + map) writes nothing; Generate campaign (confirmed) writes
## data/campaigns/<id>/world.json and an adventures.json entry "gen_<id>". Regenerate with same seed re-runs the
## last settings. Everything written is ordinary data the owner edits afterwards.

var settings: Dictionary = {}
var _id_edit: LineEdit
var _out: Label
var _map: TextureRect
var _form: VBoxContainer
var _last: Dictionary = {}
var _seed_spin: SpinBox

const FIELDS := [
	["seed", "Seed", 0, 999999999],
	["regions", "Region count (0 = by map size)", 0, 25],
	["cultures", "Culture variety (distinct cultures)", 1, 8],
	["town_density", "Towns per region", 1, 5],
	["factions", "Faction count", 0, 12],
	["intrigue", "Intrigue level (0-3)", 0, 3],
	["plots", "Overarching plots", 0, 6],
	["quests_per_town", "Quests per town", 0, 6],
	["sidequest_density", "Sidequest density (0-3)", 0, 3],
	["economy_volatility", "Economy volatility (0-3)", 0, 3],
	["danger", "Monster / danger level (0-3)", 0, 3],
	["start_level", "Starting level", 1, 20],
]


func _ready() -> void:
	split_offset = 360
	settings = CampaignGen.default_settings()
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 340
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_form)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(right)
	_heading(_form, "Campaign generator")
	_hint(_form, "Runs once. Picks from data/worldgen tables with this seed (no AI, no invented prose); the result is normal data you edit in the other tabs.")
	_label(_form, "Campaign id")
	_id_edit = LineEdit.new()
	_id_edit.text = "my_campaign"
	_form.add_child(_id_edit)
	_label(_form, "Map size")
	_option(_form, ["small", "medium", "large"], str(settings.get("map_size", "medium")), func(v): settings["map_size"] = v)
	for f in FIELDS:
		_label(_form, f[1])
		var sp := _spin(_form, float(settings.get(f[0], f[2])), f[2], f[3], 1, func(v): settings[f[0]] = int(v))
		if f[0] == "seed":
			_seed_spin = sp
	var row := HBoxContainer.new()
	_form.add_child(row)
	_btn(row, "Random seed", func(): _seed_spin.value = randi() % 1000000; preview())
	_btn(row, "Preview (dry run)", preview)
	var row2 := HBoxContainer.new()
	_form.add_child(row2)
	_btn(row2, "Generate campaign…", _confirm_generate)
	_btn(row2, "Regenerate with same seed", func(): if not _last.is_empty(): settings = _last.duplicate(true); _confirm_generate())
	_heading(right, "Preview")
	_out = _hint(right, "Press Preview to see counts and a map before anything is written.")
	_map = TextureRect.new()
	_map.custom_minimum_size = Vector2(240, 240)
	_map.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	right.add_child(_map)
	_status = _hint(right, "")


func preview() -> Dictionary:
	var camp := CampaignGen.generate(settings)
	_out.text = CampaignGen.summary(camp)
	_map.texture = ImageTexture.create_from_image(CampaignGen.preview_image(camp))
	return camp


func _confirm_generate() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.dialog_text = "Write data/campaigns/%s/world.json and the adventure gen_%s? An existing campaign with this id is overwritten." % [_id_edit.text, _id_edit.text]
	dlg.confirmed.connect(func(): generate_now(); dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered()


func generate_now() -> Array:
	var camp := preview()
	var files := CampaignGen.write(camp, _id_edit.text)
	_last = settings.duplicate(true)
	var code := CampaignGen.run_room_builder(_id_edit.text)
	_status.text = "Wrote: %s. Rooms (world map + one per town): %s" % [", ".join(files), "built" if code == 0 else "builder failed (exit %d); run tools/build_campaign_rooms.tscn -- <id>" % code]
	EditorInterface.get_resource_filesystem().scan()
	return files


func refresh_files() -> void:
	pass
