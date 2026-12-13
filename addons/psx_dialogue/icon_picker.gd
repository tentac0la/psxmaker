@tool
class_name IconPicker
extends AcceptDialog
## Searchable grid over an icon sheet in data/icons.json (default "gi": the game-icons.net set).
## picked(ref) gives "<sheet>:<name>", e.g. "gi:lorc/fire-ray".

signal picked(ref: String)

const MAX_SHOWN := 400

var sheet := "gi"
var _search: LineEdit
var _list: ItemList
var _names: Array = []
var _atlas: Texture2D
var _sh: Dictionary


func _init() -> void:
	title = "Icon library"
	ok_button_text = "Use"
	min_size = Vector2i(720, 520)
	var v := VBoxContainer.new()
	add_child(v)
	_search = LineEdit.new()
	_search.placeholder_text = "Search icons (sword, fire, skull...)"
	_search.text_changed.connect(func(_t): _fill())
	v.add_child(_search)
	_list = ItemList.new()
	_list.icon_mode = ItemList.ICON_MODE_TOP
	_list.max_columns = 0
	_list.fixed_icon_size = Vector2i(48, 48)
	_list.fixed_column_width = 96
	_list.max_text_lines = 2
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_activated.connect(func(i): _use(i))
	v.add_child(_list)
	var note := Label.new()
	note.text = "game-icons.net, CC BY 3.0 (credited in data/assets.json). Shows the first %d matches." % MAX_SHOWN
	note.add_theme_font_size_override("font_size", 10)
	v.add_child(note)
	confirmed.connect(func():
		var sel := _list.get_selected_items()
		if not sel.is_empty():
			_use(sel[0]))


func open() -> void:
	_sh = GameData.table("icons").get(sheet, {})
	_names = _sh.get("names", {}).keys()
	_names.sort()
	var path := str(_sh.get("texture", ""))
	_atlas = load(path) if ResourceLoader.exists(path) else null
	_fill()
	popup_centered()
	_search.grab_focus()


func _fill() -> void:
	_list.clear()
	if _atlas == null:
		return
	var q := _search.text.strip_edges().to_lower().replace(" ", "-")
	var sz: int = int(_sh["size"][0])
	var cols: int = int(_sh.get("columns", 1))
	var shown := 0
	for n in _names:
		if q != "" and not str(n).contains(q):
			continue
		var idx: int = int(_sh["names"][n])
		var t := AtlasTexture.new()
		t.atlas = _atlas
		t.region = Rect2((idx % cols) * sz, (idx / cols) * sz, sz, sz)
		var i := _list.add_item(str(n).get_file().replace("-", " "), t)
		_list.set_item_metadata(i, "%s:%s" % [sheet, n])
		_list.set_item_tooltip(i, str(n))
		shown += 1
		if shown >= MAX_SHOWN:
			break


func _use(i: int) -> void:
	picked.emit(str(_list.get_item_metadata(i)))
	hide()
