@tool
class_name RunReport
extends Resource


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

## Case script this run belongs to.
@export var case_path:String = ""

## Launch type, such as EditorScript or Play Editor.
@export var launch:String = ""

## Status word from the run.
@export var status:String = ""

## Sum of the phase durations, in seconds.
@export var duration:float = 0.0

## Hook scripts that ran, in install order. Empty when no hook ran.
@export var hooks:PackedStringArray = PackedStringArray()

# Time-ordered blocks. Each entry has [code]id[/code], [code]time[/code], [code]duration[/code], and [code]info[/code].
var entries:Array = []


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _hide_script_from_inspector() -> bool:
	return true


func _hide_metadata_from_inspector() -> bool:
	return true


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## Build the timeline from one stored run. Phases come first. Hook blocks follow, in the order they were recorded.
static func from_run( script_path:String, launch_name:String, run:Object ) -> RunReport:
	var report:RunReport = RunReport.new()
	report.case_path = script_path
	report.launch = launch_name
	var used:PackedStringArray = PackedStringArray()
	var stored_hooks:Variant = run.get( &"hook_scripts" )
	if stored_hooks is PackedStringArray:
		used = stored_hooks
	var phase_rows:Array = []
	var stored_phases:Variant = run.get( &"phases" )
	if stored_phases is Array:
		phase_rows = stored_phases
	var blocks:Array = []
	var stored_blocks:Variant = run.get( &"sections" )
	if stored_blocks is Array:
		blocks = stored_blocks
	report.fill( str( run.get( &"status" ) ), str( run.get( &"output_text" ) ), phase_rows, blocks, used )
	return report


## A run that has just started. The inspector can show this object immediately.
func begin( path:String, launch_name:String ) -> void:
	case_path = path
	launch = launch_name
	fill( "Running", "", [], [], PackedStringArray() )


## The status word, without touching the log already stored.
func set_word( word:String ) -> void:
	status = word
	_name_for( word )
	notify_property_list_changed()


## Replace the log block. The inspector rebuilds when this report is the edited object.
func set_log( text:String ) -> void:
	for index:int in entries.size():
		var item:Variant = entries[ index ]
		if not item is Dictionary:
			continue
		var entry:Dictionary = item
		if str( entry.get( &"id", "" ) ) != "log":
			continue
		var info:Dictionary = {}
		var stored:Variant = entry.get( &"info", {} )
		if stored is Dictionary:
			info = stored
		info[ &"text" ] = text
		entry[ &"info" ] = info
		entries[ index ] = entry
		notify_property_list_changed()
		return

	if text == "":
		return

	_add( &"log", duration, 0.0, { &"text": text } )
	notify_property_list_changed()


## Phases, the log, and hook blocks. The same object stays in the inspector.
func fill( status_word:String, log_text:String, phase_rows:Array, blocks:Array, used:PackedStringArray ) -> void:
	status = status_word
	_name_for( status_word )
	hooks = used
	entries.clear()

	var clock:float = 0.0
	for item:Variant in phase_rows:
		if not item is Dictionary:
			continue
		var phase:Dictionary = item
		var span:float = _number( phase.get( &"duration", 0.0 ) )
		_add( &"phase", clock, span, {
			&"name": str( phase.get( &"name", "" ) ),
			&"code": _whole( phase.get( &"code", OK ) ),
		} )
		clock += span
	duration = clock

	if log_text != "":
		_add( &"log", clock, 0.0, { &"text": log_text } )

	for item:Variant in blocks:
		if not item is Dictionary:
			continue
		var block:Dictionary = item
		var info:Dictionary = { &"text": str( block.get( &"text", "" ) ) }
		var trace:String = str( block.get( &"trace", "" ) )
		if trace != "":
			info[ &"trace" ] = trace
		_add( StringName( str( block.get( &"name", "hook" ) ) ), clock, 0.0, info )

	notify_property_list_changed()


## Entries sorted by [code]time[/code]. Equal times keep the order they were added.
func time_order() -> Array:
	var rows:Array = entries.duplicate()
	rows.sort_custom( _earlier )
	return rows


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _name_for( word:String ) -> void:
	resource_name = launch
	if word != "":
		resource_name = "%s %s" % [ launch, word ]


static func _earlier( a:Variant, b:Variant ) -> bool:
	if not a is Dictionary or not b is Dictionary:
		return false
	var left:Dictionary = a
	var right:Dictionary = b
	var left_time:float = _number( left.get( &"time", 0.0 ) )
	var right_time:float = _number( right.get( &"time", 0.0 ) )
	if left_time == right_time:
		return _whole( left.get( &"n", 0 ) ) < _whole( right.get( &"n", 0 ) )
	return left_time < right_time


static func _number( value:Variant ) -> float:
	if value is float:
		return value
	if value is int:
		var whole:int = value
		return float( whole )
	return 0.0


static func _whole( value:Variant ) -> int:
	if value is int:
		return value
	if value is float:
		var number:float = value
		return int( number )
	return 0


func _add( id:StringName, time_s:float, duration_s:float, info:Dictionary ) -> void:
	entries.append( {
		&"id": id,
		&"time": time_s,
		&"duration": duration_s,
		&"info": info,
		&"n": entries.size(),
	} )
