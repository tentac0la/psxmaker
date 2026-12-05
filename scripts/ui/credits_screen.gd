class_name CreditsScreen
extends CanvasLayer
## Credits + required license notices. Edit CREDITS_HEAD for your own team; the rest
## (sprite authors, engine license, SRD notice) is pulled in so it never goes stale.

signal closed

const CREDITS_HEAD := "[b]PSX TACTICS[/b] (working title)\n\n[PLACEHOLDER] Design, writing, code: you.\n\n"
const SRD_NOTE := "[b]Rules[/b]\nIncludes material from the System Reference Document (SRD), licensed under Creative Commons Attribution 4.0. [PLACEHOLDER] Paste the SRD's exact attribution statement here before release.\n\n"

const BRP_NOTE := "[b]Basic Roleplaying[/b]\nThis product is licensed under the ORC License held in the Library of Congress at TX 9-307-067 and available online at various locations including www.chaosium.com/orclicense, www.azoralaw.com/orclicense, www.gencon.com/orclicense and others. All warranties are disclaimed as set forth therein. Based on \"Basic Roleplaying: Universal Game Engine,\" copyright (c) 2024 Chaosium Inc., by Jason Durall and Steve Perrin. Full notice: docs/licenses_brp.md.\n\n"

const FITD_NOTE := "[b]Forged in the Dark[/b]\nThis work is based on Blades in the Dark (found at http://www.bladesinthedark.com/), product of One Seven Design, developed and authored by John Harper, and licensed for our use under the Creative Commons Attribution 3.0 Unported license (http://creativecommons.org/licenses/by/3.0/). Full notice: data/rulesets/fitd/LICENSE.md.\n\n"


func _ready() -> void:
	layer = 27
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var col := UIKit.panel(self, Vector2(580, 420))
	UIKit.title(col, "Credits")
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.custom_minimum_size.y = 330
	r.add_theme_font_size_override("normal_font_size", 11)
	r.add_theme_font_size_override("bold_font_size", 12)
	var sprites := FileAccess.get_file_as_string("res://art/sprites/CREDITS.md") if FileAccess.file_exists("res://art/sprites/CREDITS.md") else ""
	if FileAccess.file_exists("res://art/sprites/CREDITS_creatures.md"):
		sprites += "\n" + FileAccess.get_file_as_string("res://art/sprites/CREDITS_creatures.md")
	var advs := ""
	var ad: Dictionary = GameState.load_json("res://data/adventures.json")
	for k in ad:
		if not str(k).begins_with("_") and ad[k] is Dictionary and ad[k].has("credit"):
			advs += "%s: %s\n" % [ad[k].get("name", k), ad[k]["credit"]]
	if advs != "":
		advs = "[b]Adventures[/b]\n" + advs + "\n"
	if GameState.credits_campaign != "":   # a campaign just ended: its chapters' credits first
		advs = "[b]Campaign[/b]\n" + Campaign.credits_text(Campaign.get_campaign(GameState.credits_campaign), ad) + "\n" + advs
		GameState.credits_campaign = ""
	r.text = CREDITS_HEAD + SRD_NOTE + BRP_NOTE + FITD_NOTE + advs + "[b]Character art[/b]\n" + sprites.replace("# ", "").replace("`", "") + _packs() \
		+ "\n\n[b]Engine[/b]\nMade with Godot Engine.\n" + Engine.get_license_text()
	col.add_child(r)
	UIKit.button(col, "Back", func(): visible = false; closed.emit())


## One entry per imported pack (data/assets.json, written by the importer (PSX Room panel → Import)).
static func _packs() -> String:
	var packs: Dictionary = GameState.assets_db.get("packs", {})
	if packs.is_empty():
		return ""
	var t := "\n\n[b]Imported assets[/b]\n"
	var names: Array = packs.keys()
	names.sort()
	for n in names:
		var p: Dictionary = packs[n]
		t += "%s: by %s. License: %s. %s\n" % [n, ", ".join(p.get("authors", [])), p.get("license", ""), p.get("source", "")]
	return t


func open() -> void:
	visible = true
