@tool
class_name RunReport
extends Resource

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


func _hide_script_from_inspector() -> bool:
	return true


func _hide_metadata_from_inspector() -> bool:
	return true


## Build the timeline from one stored run. Phases come first. Hook blocks follow, in the order they were recorded.
static func from_run( script_path:String, launch_name:String, run:Object ) -> RunReport:
	var report:RunReport = RunReport.new()
	report.case_path = script_path
	report.launch = launch_name
	report.status = str( run.get( &"status" ) )
	report.resource_name = launch_name
	if report.status != "":
		report.resource_name = "%s %s" % [ launch_name, report.status ]

	var used:Variant = run.get( &"hook_scripts" )
	if used is PackedStringArray:
		report.hooks = used

	var clock:float = 0.0
	var phase_rows:Variant = run.get( &"phases" )
	if phase_rows is Array:
		for item:Variant in phase_rows:
			if not item is Dictionary:
				continue
			var phase:Dictionary = item
			var duration:float = _number( phase.get( &"duration", 0.0 ) )
			report._add( &"phase", clock, duration, {
				&"name": str( phase.get( &"name", "" ) ),
				&"code": _whole( phase.get( &"code", OK ) ),
			} )
			clock += duration
	report.duration = clock

	var log_text:String = str( run.get( &"output_text" ) )
	if log_text != "":
		report._add( &"log", clock, 0.0, { &"text": log_text } )

	var blocks:Variant = run.get( &"sections" )
	if blocks is Array:
		for item:Variant in blocks:
			if not item is Dictionary:
				continue
			var block:Dictionary = item
			var info:Dictionary = { &"text": str( block.get( &"text", "" ) ) }
			var trace:String = str( block.get( &"trace", "" ) )
			if trace != "":
				info[ &"trace" ] = trace
			report._add( StringName( str( block.get( &"name", "hook" ) ) ), clock, 0.0, info )

	return report


## Entries sorted by [code]time[/code]. Equal times keep the order they were added.
func time_order() -> Array:
	var rows:Array = entries.duplicate()
	rows.sort_custom( _earlier )
	return rows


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
