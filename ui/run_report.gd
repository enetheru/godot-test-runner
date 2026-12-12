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
# [code]time[/code] is seconds from [member _origin_msec].
var entries:Array = []

# Earliest recorded millisecond. Negative until the first stamp.
var _origin_msec:int = -1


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

## Build the timeline from one stored run. Lines, phases, and hook blocks keep the time they were recorded.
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
	var log_lines:Array = []
	var stored_lines:Variant = run.get( &"lines" )
	if stored_lines is Array:
		log_lines = stored_lines
	var fallback:String = ""
	if log_lines.is_empty():
		var stored_text:Variant = run.get( &"output_text" )
		if stored_text is String:
			fallback = stored_text
	report.fill( str( run.get( &"status" ) ), log_lines, phase_rows, blocks, used, fallback )
	return report


## A run that has just started. The inspector can show this object immediately.
func begin( path:String, launch_name:String ) -> void:
	case_path = path
	launch = launch_name
	fill( "Running", [], [], [], PackedStringArray() )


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


## Phases, log lines, and hook blocks. Each one keeps the time it was recorded.
## [param fallback] is the live log when [param log_lines] is still empty.
func fill( status_word:String, log_lines:Array, phase_rows:Array, blocks:Array, used:PackedStringArray, fallback:String = "" ) -> void:
	status = status_word
	_name_for( status_word )
	hooks = used
	entries.clear()

	# Earliest millisecond among the phases, the lines, and the hook blocks.
	var origin:int = -1
	var stamped:Array = [ log_lines, phase_rows, blocks ]
	for batch:Variant in stamped:
		if not batch is Array:
			continue
		var listed:Array = batch
		for stamp:Variant in listed:
			if not stamp is Dictionary:
				continue
			var row:Dictionary = stamp
			if not row.has( &"msec" ):
				continue
			var stamp_msec:int = _whole( row[ &"msec" ] )
			if origin < 0 or stamp_msec < origin:
				origin = stamp_msec
	if origin < 0:
		origin = 0
	_origin_msec = origin
	var total:float = 0.0
	for item:Variant in phase_rows:
		if not item is Dictionary:
			continue
		var phase:Dictionary = item
		var span:float = _number( phase.get( &"duration", 0.0 ) )
		var msec:int = origin
		if phase.has( &"msec" ):
			msec = _whole( phase[ &"msec" ] )
		_add( &"phase", _seconds( msec, origin ), span, {
			&"name": str( phase.get( &"name", "" ) ),
			&"code": _whole( phase.get( &"code", OK ) ),
		} )
		total += span
	duration = total

	if log_lines.is_empty():
		if fallback != "":
			_add( &"log", 0.0, 0.0, { &"text": fallback } )
	else:
		for item:Variant in log_lines:
			var text:String = TR_Result.line_text( item )
			var msec:int = origin
			if item is Dictionary:
				var row:Dictionary = item
				if row.has( &"msec" ):
					msec = _whole( row[ &"msec" ] )
			_add( &"line", _seconds( msec, origin ), 0.0, { &"text": text }, TR_Result.line_n( item ), true )

	for item:Variant in blocks:
		if not item is Dictionary:
			continue
		var block:Dictionary = item
		var info:Dictionary = _section_info( block )
		var msec:int = origin
		if block.has( &"msec" ):
			msec = _whole( block[ &"msec" ] )
		_add( StringName( str( block.get( &"name", "hook" ) ) ), _seconds( msec, origin ), 0.0, info, TR_Result.line_n( block ), true )

	notify_property_list_changed()


## One record that arrived while the run was open. [method touch] refreshes the inspector.
func add_piece( piece:Dictionary ) -> void:
	var msec:int = TR_Result.line_msec( piece )
	# A stamp earlier than the current origin moves that origin and the blocks already stored.
	if _origin_msec < 0:
		_origin_msec = msec
	elif msec < _origin_msec:
		var shift:float = float( _origin_msec - msec ) / 1000.0
		_origin_msec = msec
		for stored:Variant in entries:
			if not stored is Dictionary:
				continue
			var entry:Dictionary = stored
			entry[ &"time" ] = _number( entry.get( &"time", 0.0 ) ) + shift
	var time_s:float = _seconds( msec, _origin_msec )
	var kind:String = str( piece.get( &"kind", "" ) )
	if kind == "section":
		_add( StringName( str( piece.get( &"name", "hook" ) ) ), time_s, 0.0, _section_info( piece ), TR_Result.line_n( piece ), true )
		return

	_add( &"line", time_s, 0.0, { &"text": TR_Result.line_text( piece ) }, TR_Result.line_n( piece ), true )


## The inspector rebuilds when this report is the edited object.
func touch() -> void:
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

static func _section_info( block:Dictionary ) -> Dictionary:
	var info:Dictionary = {
		&"text": str( block.get( &"text", "" ) ),
		&"name": str( block.get( &"name", "" ) ),
		&"builder": str( block.get( &"builder", "" ) ),
	}
	var trace:String = str( block.get( &"trace", "" ) ).strip_edges()
	if trace != "":
		info[ &"trace" ] = trace
	return info


static func _seconds( msec:int, origin:int ) -> float:
	return float( msec - origin ) / 1000.0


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
		var left_kind:int = _whole( left.get( &"kind", 1 ) )
		var right_kind:int = _whole( right.get( &"kind", 1 ) )
		if left_kind == right_kind:
			return _whole( left.get( &"n", 0 ) ) < _whole( right.get( &"n", 0 ) )
		return left_kind < right_kind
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


func _add( id:StringName, time_s:float, duration_s:float, info:Dictionary, order:int = 0, ranked:bool = false ) -> void:
	var tie:int = entries.size()
	if ranked:
		tie = order
	var kind:int = 2
	if id == &"phase":
		kind = 0
	elif id == &"line" or id == &"log":
		kind = 1
	entries.append( {
		&"id": id,
		&"time": time_s,
		&"duration": duration_s,
		&"info": info,
		&"n": tie,
		&"kind": kind,
	} )
