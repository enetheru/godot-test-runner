@tool
extends Resource

## Case script these runs belong to.
@export var case_path:String = ""

## Launch type, such as EditorScript or Play Editor.
@export var launch:String = ""

## How many runs this type has.
@export var runs:int = 0

## Runs whose status word is OK.
@export var passed:int = 0

## Runs whose status word is FAILED.
@export var failed:int = 0

## Runs that are still going, or have another status word.
@export var other:int = 0
