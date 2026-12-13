@tool
extends EditorInspectorPlugin

##[codeblock lang=text]
##│  ___                ___                      _
##│ / __|__ _ ___ ___  |_ _|_ _  ____ __  ___ __| |_ ___ _ _
##│| (__/ _` (_-</ -_)  | || ' \(_-< '_ \/ -_) _|  _/ _ \ '_|
##│ \___\__,_/__/\___| |___|_||_/__/ .__/\___\__|\__\___/_|
##╰────────────────────────────────|_|─────────────────────────
##[/codeblock]Title and description for a case or strategy script.
##
## Shown when that script is the inspected object. The strings come from one instance, before a session exists.

# Global class name of a case script.
const _CASE_NAME:StringName = &"TR_Case"

# Global class name of a strategy script.
const _STRATEGY_NAME:StringName = &"TR_Strategy"

##[codeblock lang=text]
##│ ___             _          _
##│| _ \___ __ _ __| |___ _  _| |_
##│|   / -_) _` / _` / _ \ || |  _|
##│|_|_\___\__,_\__,_\___/\_,_|\__|
##╰──────────────────────────────────
##[/codeblock]Caption and the text under it.
class Readout extends VBoxContainer:
	func _init( caption:String, value:String ) -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

		if not caption.is_empty():
			var name_label := Label.new()
			name_label.text = caption
			name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child( name_label )

		var body := RichTextLabel.new()
		body.text = value
		body.bbcode_enabled = true
		body.fit_content = true
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child( body )


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _can_handle( object:Object ) -> bool:
	return can_show( object )


func _parse_begin( object:Object ) -> void:
	assert( object is GDScript )
	var scr:GDScript = object
	var made:Variant = scr.new()
	assert( made is TR_Case or made is TR_Strategy )

	var title:String = ""
	var description:String = ""
	if made is TR_Case:
		var body:TR_Case = made
		title = body._title().strip_edges()
		description = body._description().strip_edges()
	else:
		var plan:TR_Strategy = made
		title = plan._title().strip_edges()
		description = plan._description().strip_edges()

	add_custom_control( Readout.new( title, description ) )


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## True when [param object] is a case or strategy script.
func can_show( object:Object ) -> bool:
	if not object is GDScript:
		return false

	var scr:GDScript = object
	if not scr.is_tool() or not scr.can_instantiate():
		return false

	return _is_body( scr )


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

# True when this script or one of its bases is a case or a strategy.
func _is_body( scr:GDScript ) -> bool:
	var base:Script = scr
	while base != null:
		if base is GDScript:
			var gd:GDScript = base
			var global_name:StringName = gd.get_global_name()
			if global_name == _CASE_NAME or global_name == _STRATEGY_NAME:
				return true

		base = base.get_base_script()

	return false
