@tool
extends RefCounted

##[codeblock lang=text]
##│ ___ _           ___         _
##│| _ \ |__ _ _  _| _ \__ _ __| |__
##│|  _/ / _` | || |  _/ _` / _| / /
##│|_| |_\__,_|\_, |_| \__,_\__|_\_\
##╰────────────|__/───────────────────
##[/codeblock]One pack for the play host, built from this project.
##
## The pack's main scene is the player scene. A file under [code]res://[/code]
## that is newer than the pack builds it again. The template binary stays
## outside the pack and is chosen when the pack is launched.


const _MAIN := "application/run/main_scene"
const _DIR := "user://case_play"


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## Global path of the debug or release pack. Empty when the export fails.
static func ensure( debug: bool, main_scene: String ) -> String:
	var pack:String = _pack_path( debug )
	var global:String = ProjectSettings.globalize_path( pack )
	var exists:bool = FileAccess.file_exists( pack )
	var stamp:int = FileAccess.get_modified_time( pack ) if exists else 0
	var dirty:PackedStringArray = _dirty_files( stamp ) if exists else PackedStringArray()
	if exists and dirty.is_empty():
		return global

	if not exists:
		print( "play pack missing: %s" % global )
	else:
		print( "play pack dirty: %s" % global )
		var shown:int = 0
		for path: String in dirty:
			if shown >= 40:
				print( "  and %d more" % ( dirty.size() - shown ) )
				break
			print( "  %s" % path )
			shown += 1

	var made := DirAccess.make_dir_recursive_absolute( ProjectSettings.globalize_path( _DIR ) )
	if made != OK and made != ERR_ALREADY_EXISTS:
		push_error( "play_pack.ensure: directory failed (%s)" % error_string( made ) )
		return ""

	if not _export( debug, global, main_scene ):
		return ""
	return global


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

static func _pack_path( debug: bool ) -> String:
	var leaf := "debug.pck" if debug else "release.pck"
	return _DIR.path_join( leaf )


static func _export( debug: bool, global: String, main_scene: String ) -> bool:
	if not ClassDB.class_exists( &"EditorExportPlatformWindows" ):
		push_error( "play_pack._export: Windows export platform is missing" )
		return false

	var platform := EditorExportPlatformWindows.new()
	var preset: EditorExportPreset = platform.create_preset()
	var previous: Variant = ProjectSettings.get_setting( _MAIN )
	ProjectSettings.set_setting( _MAIN, main_scene )
	var err := platform.export_pack( preset, debug, global )
	ProjectSettings.set_setting( _MAIN, previous )
	if err != OK:
		push_error( "play_pack._export: export failed (%s)" % error_string( err ) )
		return false
	return true


# Files newer than the pack. The runner's own writes are not a rebuild:
# project.godot, because the export restores the main scene, and a .tracy
# capture written beside a case.
static func _dirty_files( pack_time:int ) -> PackedStringArray:
	var found: Array[String] = []
	_collect_dirty( "res://", "", pack_time, found )
	return PackedStringArray( found )


static func _collect_dirty(
		root:String,
		relative:String,
		pack_time:int,
		found:Array[String]
) -> void:
	var dir:DirAccess = DirAccess.open( root )
	if dir == null:
		return

	for folder:String in dir.get_directories():
		if folder.begins_with( "." ):
			continue

		var below:String = folder if relative.is_empty() else relative.path_join( folder )
		_collect_dirty( root.path_join( folder ), below, pack_time, found )

	for file_name:String in dir.get_files():
		if _runner_write( file_name ):
			continue

		if FileAccess.get_modified_time( root.path_join( file_name ) ) <= pack_time:
			continue

		var below:String = file_name if relative.is_empty() else relative.path_join( file_name )
		found.append( "res://".path_join( below ) )


static func _runner_write( file_name:String ) -> bool:
	return file_name == "project.godot" or file_name.ends_with( ".tracy" )
