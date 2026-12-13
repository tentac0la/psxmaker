class_name ShopMenu
extends CanvasLayer
## Buy/sell screen. Opened by the dialogue event {"type": "open_shop", "shop": "<id in shops.json>"}.
## Prices: the shop's "prices" entry or items.json "price"; the merchant pays price * sell_ratio. Both are
## adjusted by Factions.price (buyer's bargaining stat, the shop's "faction" standing); hover an item for the breakdown.

signal closed

var main
var shop_id := ""
var _title: Label
var _stock_list: ItemList
var _bag_list: ItemList
var _info: RichTextLabel
var _note: Label
var _buy_btn: Button
var _sell_btn: Button


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()


func open(id: String) -> void:
	if not GameState.shops_db.has(id):
		push_error("Unknown shop: " + id)
		return
	shop_id = id
	visible = true
	get_tree().paused = true
	_note.text = ""
	refresh()


func close() -> void:
	visible = false
	get_tree().paused = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("menu") or event.is_action_pressed("cancel")):
		close()
		get_viewport().set_input_as_handled()


func shop() -> Dictionary:
	return GameState.shops_db.get(shop_id, {})


## Shop base price: the shop's "prices" {item: price} entry, else the item's price.
func base_price(id: String) -> int:
	return int(shop().get("prices", {}).get(id, GameState.item(id).get("price", 0)))


func _buyer():
	return main.leader() if main and main.has_method("leader") else null


## Final prices go through Factions.price (buyer's bargaining stat + shopkeeper faction, capped).
func buy_quote(id: String) -> Dictionary:
	return Factions.price(base_price(id), _buyer(), str(shop().get("faction", "")))


func sell_quote(id: String) -> Dictionary:
	return Factions.price(int(floor(int(GameState.item(id).get("price", 0)) * float(shop().get("sell_ratio", 0.5)))), _buyer(), str(shop().get("faction", "")), true)


func buy_price(id: String) -> int:
	return int(buy_quote(id)["price"])


func sell_price(id: String) -> int:
	return int(sell_quote(id)["price"])


static func _tip(base: int, q: Dictionary) -> String:
	var parts: Array = q.get("parts", [])
	return "Base %dg%s -> %dg" % [base, ("\n" + "\n".join(parts)) if not parts.is_empty() else " (no modifiers)", int(q["price"])]


## Returns "" on success or a reason.
func buy(id: String) -> String:
	var stock := GameState.shop_stock_for(shop_id)
	var qty := int(stock.get(id, 0))
	if qty == 0:
		return "Sold out."
	if GameState.gold < buy_price(id):
		return "Not enough gold."
	GameState.remove_item("gold", buy_price(id))
	GameState.add_item(id)
	if qty > 0:
		stock[id] = qty - 1
	main.hud.post("Bought %s for %d gold." % [GameState.item_name(id), buy_price(id)])
	return ""


func sell(id: String) -> String:
	if not GameState.item(id).has("price"):
		return "The merchant won't take that."
	if not GameState.remove_item(id):
		return "You don't have that."
	GameState.add_item("gold", sell_price(id))
	var stock := GameState.shop_stock_for(shop_id)
	if int(stock.get(id, 0)) >= 0:
		stock[id] = int(stock.get(id, 0)) + 1
	main.hud.post("Sold %s for %d gold." % [GameState.item_name(id), sell_price(id)])
	return ""


func refresh() -> void:
	_title.text = "%s        Gold: %d" % [shop().get("name", shop_id), GameState.gold]
	_stock_list.clear()
	var stock := GameState.shop_stock_for(shop_id)
	for id in stock:
		var q := int(stock[id])
		if q == 0:
			continue
		_stock_list.add_item("%s  %dg  %s" % [GameState.item_name(id), buy_price(id), "" if q < 0 else "(x%d)" % q], GameState.item_icon(id))
		_stock_list.set_item_metadata(_stock_list.item_count - 1, id)
		_stock_list.set_item_tooltip(_stock_list.item_count - 1, _tip(base_price(id), buy_quote(id)))
	_bag_list.clear()
	for id in GameState.inventory:
		var sellable := GameState.item(id).has("price")
		_bag_list.add_item("%s x%d  %s" % [GameState.item_name(id), GameState.count(id), "%dg" % sell_price(id) if sellable else "-"], GameState.item_icon(id))
		_bag_list.set_item_metadata(_bag_list.item_count - 1, id)
		if sellable:
			_bag_list.set_item_tooltip(_bag_list.item_count - 1, _tip(int(floor(int(GameState.item(id).get("price", 0)) * float(shop().get("sell_ratio", 0.5)))), sell_quote(id)))
	_buy_btn.disabled = _stock_list.get_selected_items().is_empty()
	_sell_btn.disabled = _bag_list.get_selected_items().is_empty()
	_info.text = ""


func _selected(list: ItemList) -> String:
	var sel := list.get_selected_items()
	return "" if sel.is_empty() else str(list.get_item_metadata(sel[0]))


func _on_buy() -> void:
	var id := _selected(_stock_list)
	if id != "":
		_note.text = buy(id)
		refresh()


func _on_sell() -> void:
	var id := _selected(_bag_list)
	if id != "":
		_note.text = sell(id)
		refresh()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 24
	panel.offset_top = 20
	panel.offset_right = -24
	panel.offset_bottom = -20
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#14141c")
	style.border_color = Color("#3a9a8a")
	style.set_border_width_all(2)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)

	var col := VBoxContainer.new()
	panel.add_child(col)
	_title = Label.new()
	_title.add_theme_color_override("font_color", Color("#e8d27a"))
	col.add_child(_title)

	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)
	col.add_child(row)
	_stock_list = _list(row, "For sale")
	_bag_list = _list(row, "Your bag")
	_stock_list.item_selected.connect(func(i):
		_bag_list.deselect_all()
		_info.text = ItemRules.describe_item(str(_stock_list.get_item_metadata(i)))
		_buy_btn.disabled = false
		_sell_btn.disabled = true)
	_bag_list.item_selected.connect(func(i):
		_stock_list.deselect_all()
		_info.text = ItemRules.describe_item(str(_bag_list.get_item_metadata(i)))
		_sell_btn.disabled = false
		_buy_btn.disabled = true)

	_info = RichTextLabel.new()
	_info.bbcode_enabled = true
	_info.custom_minimum_size.y = 70
	_info.add_theme_font_size_override("normal_font_size", 12)
	_info.add_theme_font_size_override("bold_font_size", 13)
	col.add_child(_info)

	var buttons := HBoxContainer.new()
	col.add_child(buttons)
	_buy_btn = _button(buttons, "Buy", _on_buy)
	_sell_btn = _button(buttons, "Sell", _on_sell)
	_button(buttons, "Leave (Esc)", close)
	_note = Label.new()
	_note.modulate = Color(1, 0.8, 0.6)
	buttons.add_child(_note)


func _list(parent: Control, heading: String) -> ItemList:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(v)
	var l := Label.new()
	l.text = heading
	v.add_child(l)
	var list := ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_font_size_override("font_size", 12)
	v.add_child(list)
	return list


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.x = 90
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
