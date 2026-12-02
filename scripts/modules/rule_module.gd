class_name RuleModule
extends Node
## Base for optional rule modules (scripts/modules/<id>/module.gd).
## Override register() and call rules.hook("event", handler) for what you need.
## Read your settings with option("key", default); they live in data/rules.json.

var id := ""
var rules


func register() -> void:
	pass


func option(key: String, default_value = null):
	return rules.module_option(id, key, default_value)
