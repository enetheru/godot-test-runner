@tool
extends Resource

## Case script this run belongs to.
@export var case_path:String = ""

## Launch type, such as EditorScript or Play Editor.
@export var launch:String = ""

## Status word from the run.
@export var status:String = ""

## Log text kept for this run.
@export_multiline var log:String = ""

## Trace file written for this run. Empty when Tracy was not used.
@export var trace_path:String = ""

## tracy-capture text for this run. Empty when Tracy was not used.
@export_multiline var capture:String = ""


func _validate_property( property:Dictionary ) -> void:
	var key:String = str( property.get( &"name", "" ) )
	if key == "trace_path" and trace_path == "":
		property[ &"usage" ] = PROPERTY_USAGE_NONE
	elif key == "capture" and capture == "":
		property[ &"usage" ] = PROPERTY_USAGE_NONE
