@tool
extends EditorInspectorPlugin

const RunReport = preload( "res://addons/enetheru.test-runner/ui/run_report.gd" )
const CopyText = preload( "copy_text.gd" )


##[codeblock lang=text]
##│ ___ _                 ___
##│| _ \ |_  __ _ ___ ___| _ \_____ __ __
##│|  _/ ' \/ _` (_-</ -_)   / _ \ V  V /
##│|_| |_||_\__,_/__/\___|_|_\___/\_/\_/
##╰────────────────────────────────────────
##[/codeblock]One row of the timeline. The name stays left. The duration stays right.
##
## A phase name uses the disabled font. The total uses the normal font.
class PhaseRow extends HBoxContainer:
	func _init( phase_name:String, duration:float, dim:bool = true ) -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var name_label:Label = Label.new()
		name_label.text = phase_name
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if dim:
			var editor_theme:Theme = EditorInterface.get_editor_theme()
			name_label.add_theme_color_override( &"font_color", editor_theme.get_color( &"font_disabled_color", &"Editor" ) )
		add_child( name_label )
		var time_label:Label = Label.new()
		time_label.text = "%.3f s" % duration
		time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		add_child( time_label )


##[codeblock lang=text]
##│ ___ _         _
##│| _ ) |___  __| |__
##│| _ \ / _ \/ _| / /
##│|___/_\___/\__|_\_\
##╰─────────────────────
##[/codeblock]Wrapped text under a short caption.
class Block extends VBoxContainer:
	func _init( caption:String, value:String ) -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if caption != "":
			var theme:Theme = EditorInterface.get_editor_theme()
			var name_label:Label = Label.new()
			name_label.text = caption
			name_label.add_theme_color_override( &"font_color", theme.get_color( &"font_disabled_color", &"Editor" ) )
			add_child( name_label )
		add_child( CopyText.make( value ) )


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _can_handle( object:Object ) -> bool:
	return object != null and object.get_script() == RunReport


func _parse_begin( object:Object ) -> void:
	var report:RunReport = object as RunReport
	if report == null:
		return

	if report.case_path != "":
		add_custom_control( Block.new( "Case", report.case_path ) )
	if not report.hooks.is_empty():
		var names:PackedStringArray = PackedStringArray()
		for path:String in report.hooks:
			names.append( path.get_file() )
		add_custom_control( Block.new( "Hooks", ", ".join( names ) ) )

	# Lines that share a stretch stay in one block. The total follows the last phase.
	var ordered:Array = report.time_order()
	var phase_end:float = -1.0
	for item:Variant in ordered:
		if not item is Dictionary:
			continue
		var entry:Dictionary = item
		if str( entry.get( &"id", "" ) ) != "phase":
			continue
		var start:float = RunReport._number( entry.get( &"time", 0.0 ) )
		var span:float = RunReport._number( entry.get( &"duration", 0.0 ) )
		var end:float = start + span
		if end > phase_end:
			phase_end = end

	var shown_total:bool = phase_end < 0.0
	var pending:PackedStringArray = PackedStringArray()
	for item:Variant in ordered:
		if not item is Dictionary:
			continue
		var entry:Dictionary = item
		var id:String = str( entry.get( &"id", "" ) )
		var time:float = RunReport._number( entry.get( &"time", 0.0 ) )
		if id == "line" or id == "log":
			if not shown_total and time >= phase_end:
				_flush_lines( pending )
				pending = PackedStringArray()
				_show_total( report )
				shown_total = true
			var info:Dictionary = {}
			var stored:Variant = entry.get( &"info", {} )
			if stored is Dictionary:
				info = stored
			var text:String = str( info.get( &"text", "" ) )
			if text != "":
				var _added:bool = pending.append( text )
			continue

		if not shown_total and time >= phase_end and id != "phase":
			_flush_lines( pending )
			pending = PackedStringArray()
			_show_total( report )
			shown_total = true
		_flush_lines( pending )
		pending = PackedStringArray()
		_show( entry )

	_flush_lines( pending )
	if not shown_total:
		_show_total( report )


func _parse_property( _object:Object, _type:Variant.Type, _name:String, _hint_type:PropertyHint, _hint_string:String, _usage_flags:int, _wide:bool ) -> bool:
	return true


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

# Consecutive log lines are one block. A phase or a hook block splits them.
func _flush_lines( lines:PackedStringArray ) -> void:
	if lines.is_empty():
		return

	add_custom_control( Block.new( "", "\n".join( lines ) ) )


# The sum sits under the phase rows, in the same columns as each phase.
func _show_total( report:RunReport ) -> void:
	add_custom_control( PhaseRow.new( "Total", report.duration, false ) )


func _show( entry:Dictionary ) -> void:
	var id:String = str( entry.get( &"id", "" ) )
	var info:Dictionary = {}
	var stored:Variant = entry.get( &"info", {} )
	if stored is Dictionary:
		info = stored
	var duration:float = RunReport._number( entry.get( &"duration", 0.0 ) )

	if id == "phase":
		add_custom_control( PhaseRow.new( str( info.get( &"name", "phase" ) ), duration ) )
		return

	if id == "line" or id == "log":
		add_custom_control( Block.new( "", str( info.get( &"text", "" ) ) ) )
		return

	# The record names the script that builds this block.
	var builder:String = str( info.get( &"builder", "" ) ).strip_edges()
	if builder != "" and ResourceLoader.exists( builder ):
		var loaded:Resource = load( builder )
		if loaded is GDScript:
			var scr:GDScript = loaded
			var made:Variant = Callable( scr, &"_inspect" ).call( info )
			if made is Control:
				add_custom_control( made )
				return

	var text:String = str( info.get( &"text", "" ) )
	if text == "":
		text = str( info )
	add_custom_control( Block.new( id, text ) )
