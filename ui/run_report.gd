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
