@tool
extends EditorInspectorPlugin

const RunReport = preload( "res://addons/enetheru.test-runner/ui/run_report.gd" )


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
		var theme:Theme = EditorInterface.get_editor_theme()
		var name_label:Label = Label.new()
		name_label.text = caption
		name_label.add_theme_color_override( &"font_color", theme.get_color( &"font_disabled_color", &"Editor" ) )
		add_child( name_label )
		var body:Label = Label.new()
		body.text = value
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child( body )


##[codeblock lang=text]
##│  ___               _____
##│ / _ \ _ __  ___ _ |_   _| _ __ _ __ ___
##│| (_) | '_ \/ -_) ' \| || '_/ _` / _/ -_)
##│ \___/| .__/\___|_||_|_||_| \__,_\__\___|
##╰──────|_|──────────────────────────────────
##[/codeblock]Opens the trace named by a tracy-capture entry.
class OpenTrace extends Button:
	# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
	# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
	# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
	# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
	# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
	func                        ________PROPERTIES_______              ()->void:pass

	var _path:String = ""

	#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
	#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
	#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
	#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
	#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
	func                        ________OVERRIDES________              ()->void:pass

	func _init( path:String ) -> void:
		_path = path
		text = "Open trace"
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var err:int = pressed.connect( _open )
		if err != OK:
			push_error( "run_inspector: Open trace connect failed (%s)" % error_string( err ) )

	#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
	#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
	#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
	#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
	#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
	func                        ________INTERNAL_________              ()->void:pass

	func _open() -> void:
		var path:String = _path.replace( "/", "\\" ) if OS.get_name() == "Windows" else _path
		var opened:Error = OS.shell_open( path )
		if opened != OK:
			push_error( "run_inspector: could not open the trace (%s)" % error_string( opened ) )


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

	# The total follows the last phase. Logs and hook blocks come after that.
	var after_phases:bool = false
	for item:Variant in report.time_order():
		if item is Dictionary:
			var entry:Dictionary = item
			var id:String = str( entry.get( &"id", "" ) )
			if id != "phase" and after_phases:
				_show_total( report )
				after_phases = false
			if id == "phase":
				after_phases = true
			_show( entry )
	if after_phases:
		_show_total( report )


func _parse_property( _object:Object, _type:Variant.Type, _name:String, _hint_type:PropertyHint, _hint_string:String, _usage_flags:int, _wide:bool ) -> bool:
	return true


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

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

	match id:
		"phase":
			add_custom_control( PhaseRow.new( str( info.get( &"name", "phase" ) ), duration ) )
		"log":
			add_custom_control( Block.new( "Log", str( info.get( &"text", "" ) ) ) )
		"tracy-capture":
			var text:String = str( info.get( &"text", "" ) )
			if text != "":
				add_custom_control( Block.new( "tracy-capture", text ) )
			var trace:String = str( info.get( &"trace", "" ) )
			if trace == "":
				return
			if FileAccess.file_exists( trace ):
				add_custom_control( OpenTrace.new( trace ) )
				return
			add_custom_control( Block.new( "Trace", "Trace missing" ) )
		_:
			var text:String = str( info.get( &"text", "" ) )
			if text == "":
				text = str( info )
			add_custom_control( Block.new( id, text ) )
