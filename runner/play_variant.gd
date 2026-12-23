@tool
extends Resource

## One run row. [member Resource.resource_name] is the [code]{runner}[/code] name.
## [member launch_id] is assigned. [member read_only] keeps the row in the list.
## [member host] is how the row starts. [member build] is editor, debug, or release.

## How this row starts. The same binary can be any of the three.
enum HostMode {
	EDITOR,
	PLAY,
	SCRIPT,
}

## Which binary this row runs. An editor binary is editor, even when it also has debug.
enum Build {
	EDITOR,
	DEBUG,
	RELEASE,
}

## Menu and column label.
@export var label:String = "":
	set( value ):
		if label == value:
			return
		label = value
		emit_changed()

## Binary that runs this row. Empty uses the editor executable for an editor build.
@export_global_file( "*.exe" ) var exe:String = "":
	set( value ):
		if exe == value:
			return
		exe = value
		emit_changed()

## How the row starts. A new row plays.
@export var host:HostMode = HostMode.PLAY:
	set( value ):
		if host == value:
			return
		host = value
		emit_changed()

## The executable's build. A new row is debug until a probe or a person chooses.
@export var build:Build = Build.DEBUG:
	set( value ):
		if build == value:
			return
		build = value
		emit_changed()

## Launch id. Assigned when the row is stored.
@export var launch_id:int = -1

## The options list keeps this row. The inspector can show it and cannot edit it.
@export_storage var read_only:bool = false

## True after an executable probe has been attempted.
@export_storage var features_read:bool = false

const _PROBE := "res://addons/enetheru.test-runner/runner/feature_probe.gd"
const _MARKER := "TR_VARIANT_FEATURES"


func _validate_property( property:Dictionary ) -> void:
	if property.name == "launch_id" or property.name == "read_only" or property.name == "features_read":
		property.usage = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_SCRIPT_VARIABLE
		return

	# EditorScript, Play Editor, and Headless have no binary of their own.
	if read_only and property.name == "exe":
		property.usage = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_SCRIPT_VARIABLE


# The nested options inspector asks this. A locked row stays visible and cannot be edited.
func _is_read_only() -> bool:
	return read_only


# Set [member build] from [member exe]. Editor wins, then release, then debug.
# A failed probe leaves the build as it was.
func read_executable() -> void:
	if read_only or exe == "":
		return

	features_read = true
	var found:Dictionary = _probe( exe )
	if found.is_empty():
		return

	var editor_flag:Variant = found.get( &"editor", false )
	var release_flag:Variant = found.get( &"release", false )
	if editor_flag is bool and editor_flag:
		build = Build.EDITOR
	elif release_flag is bool and release_flag:
		build = Build.RELEASE
	else:
		build = Build.DEBUG


static func _probe( binary:String ) -> Dictionary:
	if not FileAccess.file_exists( binary ):
		return {}

	var script_path:String = ProjectSettings.globalize_path( _PROBE )
	var output:Array = []
	var code:int = OS.execute( binary, PackedStringArray( [
		"--headless",
		"-s",
		script_path,
		"--quit",
	] ), output, true )
	if code != 0:
		return {}

	for item:Variant in output:
		var line:String = str( item ).strip_edges()
		if not line.begins_with( _MARKER ):
			continue
		var tags:PackedStringArray = line.trim_prefix( _MARKER ).strip_edges().split( ",", false )
		return {
			&"editor": tags.has( "editor" ),
			&"debug": tags.has( "debug" ),
			&"release": tags.has( "release" ),
		}

	return {}
