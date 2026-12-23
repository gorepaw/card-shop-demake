@tool
extends EditorPlugin
## Registers the export plugin that bundles committed packs into exports.

var _export: EditorExportPlugin


func _enter_tree() -> void:
	_export = preload("res://addons/pack_bundler/bundler.gd").new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null
