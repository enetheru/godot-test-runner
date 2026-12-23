@tool
class_name TR_Opts
extends Resource

##[codeblock lang=text]
##│ _____ ___    ___       _
##│|_   _| _ \  / _ \ _ __| |_ ___
##│  | | |   / | (_) | '_ \  _(_-<
##│  |_| |_|_\  \___/| .__/\__/__/
##╰──────────────────|_|────────────
##[/codeblock]Run flags for the TestRunner dock.
##
## [method shared] is [code]user://addons/test-runner/opts.tres[/code].
## The settings helper mirrors that resource with ProjectSettings.

const Self = preload("Opts.gd")

const Log = preload( "../scripts/logging.gd" )

const HookRequire = preload( "hook_require.gd" )

const PREFIX:String = "plugin/test_runner"

const DEFAULT_CASES_DIR:String = "res://tests"

## Run logs and the live log. An empty [member output] uses this.
const DEFAULT_OUTPUT_DIR:String = "user://test_runner_results"

## Relative path of one run under the output folder. An empty [member output_file_pattern] uses this.
const DEFAULT_RESULT_PATTERN:String = "{dir}/{name}/{runner}/{time}"

# Nested hook folders stop here. The same cap as the case walk.
const _MAX_HOOK_SCAN_DEPTH:int = 32

# Saved options live in user data, outside the addon tree.
const _OPTS_DIR:String = "user://addons/test-runner"

# File name under [_OPTS_DIR].
const _OPTS_PATH:String = "opts.tres"


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# Last loaded options resource.
static var _shared:Self

# Instance ids being written. Saving one file must not skip another.
static var _writing:Dictionary = {}

# Instance id → user:// file. Kept off the resource so the saved file does not carry it.
static var _files:Dictionary = {}

# False after [member hooks] changes, until [method scan_hooks] runs.
static var _hooks_ready:bool = false

# Path, resource path, and uid text → one scan row.
static var _hooks:Dictionary = {}

# Scanned hook paths, in folder order.
static var _hook_order:Array[String] = []


## Collapsed test-tree rows, as row paths. Stored, and kept out of the inspector.
@export_storage var tree_folded:PackedStringArray = PackedStringArray():
	set( value ):
		if tree_folded == value:
			return
		tree_folded = value
		emit_changed()


## Left edge of the result pane, in pixels. Negative keeps the scene's split.
@export_storage var split_offset:int = -1:
	set( value ):
		if split_offset == value:
			return
		split_offset = value
		emit_changed()


@export_category( "Editor Dock" )
## Follow the newest result card.
@export var autoscroll:bool = false:
	set( value ):
		if autoscroll == value:
			return
		autoscroll = value
		emit_changed()


## Open the run report in the Inspector when a run starts.
@export var inspector:bool = false:
	set( value ):
		if inspector == value:
			return
		inspector = value
		emit_changed()


@export_category( "Paths" )
@export_group( "Godot" )
## Binary that runs the reused play pack as template_debug. Empty refuses that menu item.
@export_global_file( "*.exe" ) var template_debug:String = "":
	set( value ):
		if template_debug == value:
			return
		template_debug = value
		emit_changed()


## Binary that runs the reused play pack as template_release. Empty refuses that menu item.
@export_global_file( "*.exe" ) var template_release:String = "":
	set( value ):
		if template_release == value:
			return
		template_release = value
		emit_changed()


@export_group( "" )
## Folders of TR_Case scripts. An empty list uses [constant DEFAULT_CASES_DIR].
@export_dir var test_cases:PackedStringArray = PackedStringArray( [ DEFAULT_CASES_DIR ] ):
	set( value ):
		if test_cases == value:
			return
		test_cases = value
		emit_changed()


## Folders searched for hook scripts. Each script that extends TR_Hook is
## cached with its options script and the shared options resource.
## [member CaseSession.hook_paths] adds a script for that run alone.
## Empty, or a path that is not [code]res://[/code], becomes the hooks folder
## beside this script. The export default cannot know that folder.
@export_dir var hooks:PackedStringArray = PackedStringArray():
	set( value ):
		if hooks == value:
			return
		hooks = value
		_hooks_ready = false
		emit_changed()


## Folder for run logs and the live log.
## A [code]user://[/code] path, a [code]res://[/code] path, or an absolute path.
## Empty uses [constant DEFAULT_OUTPUT_DIR].
@export_global_dir var output:String = DEFAULT_OUTPUT_DIR:
	set( value ):
		if output == value:
			return
		output = value
		emit_changed()


## Relative path of a run's json and log. Slashes are folders.
## Empty uses [constant DEFAULT_RESULT_PATTERN].
## Tags are [code]{dir}[/code], [code]{name}[/code], [code]{flat}[/code],
## [code]{runner}[/code], [code]{date}[/code], [code]{clock}[/code],
## [code]{time}[/code], and [code]{seq}[/code].
@export var output_file_pattern:String = DEFAULT_RESULT_PATTERN:
	set( value ):
		if output_file_pattern == value:
			return
		output_file_pattern = value
		emit_changed()


@export_category( "Run" )
## Inclusive [constant Log.Level]. Notice is quiet. The numbers are that enum.
@export_enum( "Notice:15", "Info:31", "Debug:63", "Trace:127" ) var logging_level:int = Log.Level.NOTICE:
	set( value ):
		if logging_level == value:
			return
		logging_level = value
		emit_changed()


## Checked launch rows. Bit 0 is [enum CaseSession.Launch].EDITORSCRIPT.
@export_flags(
	"EditorScript",
	"Play Editor",
	"Play template_debug",
	"Play template_release",
	"Headless -s",
) var enabled_run_kinds:int = 1:
	set( value ):
		if enabled_run_kinds == value:
			return
		enabled_run_kinds = value
		emit_changed()


## One bool per detected hook script. A missing path stays on.
## A hook with its own enabled flag is not gated by this dictionary.
var _hook_flags:Dictionary[String, bool] = {}
@export var enabled_hooks:Dictionary[String, bool]:
	get:
		return _hook_flag_map( _hook_flags )
	set( value ):
		var merged:Dictionary[String, bool] = _hook_flag_map( value )
		if _hook_flags == merged:
			return
		_hook_flags = merged
		emit_changed()


@export_category( "Hook Opts" )
## Scanned hook resources. The options file does not store them.
## Project Settings lists the saved resources by their file path.
@export var hook_opts:Array[TR_HookOpts]:
	get:
		var found:Array[TR_HookOpts] = []
		for path:String in hook_paths():
			var cfg:TR_HookOpts = configuration_for( path )
			if cfg != null:
				found.append( cfg )
		return found
	set( _value ):
		pass


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass


# The export default is a constant. This script's path exists once the resource does.
func _init() -> void:
	_pin_hooks_dir()


## The hooks folder next to the addon root that contains this script.
func _addon_hooks_dir() -> String:
	var scr:Script = get_script()
	if scr == null:
		return ""

	var here:String = scr.resource_path
	if here.is_empty():
		return ""

	return here.get_base_dir().get_base_dir().path_join( "hooks" )


## Keep a saved res:// list. Anything else uses the folder beside this script.
func _pin_hooks_dir() -> void:
	for entry:String in hooks:
		if entry.begins_with( "res://" ):
			return

	var folder:String = _addon_hooks_dir()
	if folder.is_empty():
		return

	hooks = PackedStringArray( [ folder ] )


# Every detected hook script is a key. A stored bool wins. The rest stay on.
func _hook_flag_map( stored:Dictionary[String, bool] ) -> Dictionary[String, bool]:
	var shown:Dictionary[String, bool] = {}
	for path:String in hook_paths():
		var on:bool = true
		if stored.has( path ):
			on = stored[ path ]
		shown[ path ] = on
	return shown


## The inspector shows these rows while Advanced is off.
func _validate_property( property:Dictionary ) -> void:
	var prop_name:String = property.name
	match prop_name:
		"autoscroll", "inspector", "enabled_run_kinds", "logging_level", "output", "output_file_pattern":
			var usage:int = property.usage
			property.usage = usage | PROPERTY_USAGE_EDITOR_BASIC_SETTING
		"hook_opts":
			var shown:int = property.usage
			property.usage = shown & ~PROPERTY_USAGE_STORAGE


## True when [param id] is a checked launch row.
func has_run_kind( id:int ) -> bool:
	return ( enabled_run_kinds & ( 1 << id ) ) != 0


## Absolute folder for run logs and the live log.
static func output_folder() -> String:
	var path:String = DEFAULT_OUTPUT_DIR
	var opts:Self = shared()
	if opts != null:
		var chosen:String = opts.output.strip_edges()
		if not chosen.is_empty():
			path = chosen

	# user:// and res:// contain ":/", so is_absolute_path() is true for them.
	# An external program cannot open that string. Globalize first.
	if path.begins_with( "user://" ) or path.begins_with( "res://" ):
		path = ProjectSettings.globalize_path( path )
	elif not path.is_absolute_path():
		path = ProjectSettings.globalize_path( "res://" ).path_join( path )

	var drive:bool = path.ends_with( ":/" ) or path.ends_with( ":\\" )
	if not drive and ( path.ends_with( "/" ) or path.ends_with( "\\" ) ):
		path = path.trim_suffix( "/" ).trim_suffix( "\\" )
	return path

#region Saved - The cached options file.
#MARK: Saved
func                        __Saved__________________              ()->void:pass
# │ ___                  _
# │/ __| __ ___ _____ __| |
# │\__ \/ _` \ V / -_) _` |
# │|___/\__,_|\_/\___\__,_|
# ╰─────────────────────────

static func shared() -> Self:
	if is_instance_valid( _shared ):
		return _shared
	_shared = load_saved( null, _OPTS_PATH, Self )
	return _shared


## Load [param file_name] from [code]user://addons/test-runner[/code].
## [param owner] is the script the file must use.
## [param current] is the cached resource. A missing file becomes [method GDScript.new]
## and the editor writes it, so play and headless load the same values.
## A file that loads with the wrong script stays on disk.
static func load_saved( current:Resource, file_name:String, owner:GDScript ) -> Resource:
	if current != null \
	and is_instance_valid( current ):
		return current

	var path:String = _OPTS_DIR.path_join( file_name )
	if not FileAccess.file_exists( path ):
		var made:Resource = owner.new()
		if made is Self:
			var created:Self = made
			created._pin_hooks_dir()
		_remember( made, path )
		return made

	var loaded:Resource = load( path )
	if loaded != null \
	and loaded.get_script() == owner:
		if loaded is Self:
			var opts:Self = loaded
			opts._pin_hooks_dir()
		_remember( loaded, path )
		return loaded

	push_error( "opts unusable %s" % path )
	var fresh:Resource = owner.new()
	_name_hook_slot( fresh, path )
	return fresh


# The collapsed array slot prints resource_name. An empty name shows "Resource".
static func _name_hook_slot( res:Resource, path:String ) -> void:
	if not res is TR_HookOpts:
		return
	if not res.resource_name.is_empty():
		return

	res.resource_name = path.get_file().get_basename()


# Play and headless are other processes. They read the file this process edits.
static func _remember( res:Resource, path:String ) -> void:
	var id:int = res.get_instance_id()
	if _files.has( id ):
		return

	_name_hook_slot( res, path )
	var err:Error = res.changed.connect( _store.bind( res ) ) as Error
	if err != OK:
		push_error( "TR_Opts._remember: connect failed (%s)" % error_string( err ) )
		return

	_files[ id ] = path
	# The loaded object may already hold the editor values. Publish them now.
	if Engine.is_editor_hint():
		_store( res )


# The file is the copy the next process loads.
static func _store( res:Resource ) -> void:
	var id:int = res.get_instance_id()
	assert( _files.has( id ) )
	if _writing.has( id ):
		return

	var path:String = str( _files[ id ] )
	_writing[ id ] = true
	var err:Error = _write_opts( res, path )
	_writing.erase( id )
	if err != OK:
		push_warning( "TR_Opts._store: save failed %s (%s)" % [ path, error_string( err ) ] )


# ResourceSaver does not create the user directory.
static func _write_opts( res:Resource, path:String ) -> Error:
	var folder:String = ProjectSettings.globalize_path( _OPTS_DIR )
	var made:Error = DirAccess.make_dir_recursive_absolute( folder )
	if made != OK \
	and not DirAccess.dir_exists_absolute( folder ):
		return made

	return ResourceSaver.save( res, path, ResourceSaver.FLAG_CHANGE_PATH )

#endregion Saved

#region Hooks - Hook scripts and their options resources.
#MARK: Hooks
func                        __Hooks__________________              ()->void:pass
# │ _  _          _
# │| || |___  ___| |__ ___
# │| __ / _ \/ _ \ / /(_-<
# │|_||_\___/\___/_\_\/__/
# ╰────────────────────────

## Walk [member hooks]. Keep each script that extends TR_Hook, and cache
## its options script and shared resource. [constant HookRequire] leaves a
## folder unloaded when its engine class is missing.
static func scan_hooks() -> void:
	_hooks.clear()
	_hook_order = []
	HookRequire.clear()

	var visited:Dictionary = {}
	for root:String in _hook_roots():
		_scan_hook_dir( root, 0, visited )

	_hooks_ready = true


## Hook script paths from the last scan, in folder order.
static func hook_paths() -> PackedStringArray:
	if not _hooks_ready:
		scan_hooks()
	return PackedStringArray( _hook_order )


## Cached row for [param script_path]. Empty when the scan did not keep that path.
## [code]script[/code] is the hook [GDScript]. [code]opts_script[/code] is the
## options [GDScript], or null. [code]shared[/code] is the shared [TR_HookOpts], or null.
static func hook_row( script_path:String ) -> Dictionary:
	if not _hooks_ready:
		scan_hooks()

	var key:String = script_path.strip_edges()
	if key.is_empty() or not _hooks.has( key ):
		return {}

	var found:Variant = _hooks[ key ]
	if found is Dictionary:
		return found
	return {}


## Cached hook script for [param script_path]. Null when the scan did not keep it.
static func script_for( script_path:String ) -> GDScript:
	var row:Dictionary = hook_row( script_path )
	var scr:Variant = row.get( &"script", null )
	if scr is GDScript:
		return scr
	return null


## Shared options resource for the hook script at [param script_path].
static func configuration_for( script_path:String ) -> TR_HookOpts:
	var row:Dictionary = hook_row( script_path )
	var shared_v:Variant = row.get( &"shared", null )
	if shared_v is TR_HookOpts:
		return shared_v
	return null

#endregion Hooks

#region Cases - Case folders from the options list.
#MARK: Cases
func                        __Cases__________________              ()->void:pass
# │  ___
# │ / __|__ _ ___ ___ ___
# │| (__/ _` (_-</ -_|_-<
# │ \___\__,_/__/\___/__/
# ╰───────────────────────

static func cases_roots() -> PackedStringArray:
	var opts:Self = shared()
	var found:PackedStringArray = PackedStringArray()
	if opts != null:
		found = opts.test_cases

	var out:Array[String] = []
	for entry:String in found:
		var cleaned:String = _clean_dir( entry, "" )
		if cleaned.is_empty() or out.has( cleaned ):
			continue
		out.append( cleaned )

	if out.is_empty():
		out.append( DEFAULT_CASES_DIR )
	return PackedStringArray( out )

#endregion Cases

#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

#region Scripts - Load a script and test its base.
#MARK: Scripts
func                        __Scripts________________              ()->void:pass
# │ ___         _      _
# │/ __| __ _ _(_)_ __| |_ ___
# │\__ \/ _| '_| | '_ \  _(_-<
# │|___/\__|_| |_| .__/\__/__/
# ╰──────────────|_|───────────

static func _extends_script( scr:Script, base:Script ) -> bool:
	var current:Script = scr
	while current != null:
		if current == base:
			return true

		current = current.get_base_script()
	return false


static func _hook_roots() -> PackedStringArray:
	var out:Array[String] = []
	var opts:Self = shared()
	if opts == null:
		return PackedStringArray()

	for entry:String in opts.hooks:
		var cleaned:String = _clean_dir( entry, "" )
		if cleaned.is_empty() or out.has( cleaned ):
			continue
		out.append( cleaned )
	return PackedStringArray( out )


static func _scan_hook_dir( folder_path:String, depth:int, visited:Dictionary ) -> void:
	if depth > _MAX_HOOK_SCAN_DEPTH:
		return

	var key:String = _visit_key( folder_path )
	if key.is_empty() or visited.has( key ):
		return
	visited[ key ] = true

	var opened:DirAccess = DirAccess.open( folder_path )
	if opened == null:
		# A missing folder is not a case failure. The card stays the case result.
		push_warning( "TR_Opts.scan_hooks: missing %s" % folder_path )
		return

	if HookRequire.decline( folder_path ):
		return

	var file_names:PackedStringArray = DirAccess.get_files_at( folder_path )
	file_names.sort()
	for file_name:String in file_names:
		var script_name:String = _hook_script_name( file_name )
		if script_name.is_empty():
			continue
		_consider_hook( folder_path.path_join( script_name ) )

	if depth == _MAX_HOOK_SCAN_DEPTH:
		return

	var folder_names:PackedStringArray = DirAccess.get_directories_at( folder_path )
	folder_names.sort()
	for folder_name:String in folder_names:
		if folder_name.is_empty() or folder_name.begins_with( "." ):
			continue
		_scan_hook_dir( folder_path.path_join( folder_name ), depth + 1, visited )


## Editor folders list [code].gd[/code]. An exported pack lists [code].gdc[/code] and [code].gd.remap[/code].
static func _hook_script_name( file_name:String ) -> String:
	var script_name:String = ""
	if file_name.ends_with( ".gd.remap" ):
		script_name = file_name.trim_suffix( ".remap" )
	elif file_name.ends_with( ".gdc" ):
		script_name = file_name.trim_suffix( "c" )
	elif file_name.ends_with( ".gd" ):
		script_name = file_name

	# Editor companions are not hooks. A player has no EditorProperty, so loading one fails the parse.
	if script_name.ends_with( "_inspector.gd" ):
		return ""
	return script_name


static func _consider_hook( script_path:String ) -> void:
	if script_path.is_empty() \
	or not ResourceLoader.exists( script_path ):
		return

	var gd:GDScript = load( script_path )
	if gd == null:
		push_error( "TR_Opts.scan_hooks: not a script %s" % script_path )
		return

	if not _extends_script( gd, TR_Hook ):
		return

	if not gd.can_instantiate():
		push_error( "TR_Opts.scan_hooks: cannot instantiate %s" % script_path )
		return

	var opts_gd:GDScript = null
	var shared_opts:TR_HookOpts = null
	# The loaded script is a [TR_Hook]. The analyzer only sees [GDScript].
	@warning_ignore( "unsafe_method_access" )
	var named:Variant = gd._hook_opts()
	if named != null and not named is GDScript:
		push_error( "TR_Opts.scan_hooks: options script is not a script %s" % script_path )
	elif named is GDScript:
		var named_gd:GDScript = named
		if not _extends_script( named_gd, TR_HookOpts ):
			push_error( "TR_Opts.scan_hooks: options script does not extend TR_HookOpts %s" % script_path )
		else:
			opts_gd = named_gd
			@warning_ignore( "unsafe_method_access" )
			var shared_v:Variant = opts_gd.shared()
			if shared_v is TR_HookOpts:
				shared_opts = shared_v
			elif shared_v != null:
				push_error( "TR_Opts.scan_hooks: shared options are not TR_HookOpts %s" % script_path )

	var row:Dictionary = {
		&"script": gd,
		&"opts_script": opts_gd,
		&"shared": shared_opts,
	}
	_remember_hook( script_path, gd, row )


static func _remember_hook( script_path:String, gd:GDScript, row:Dictionary ) -> void:
	var res_path:String = gd.resource_path
	if _hooks.has( script_path ) \
	or ( not res_path.is_empty() and _hooks.has( res_path ) ):
		return

	_hook_order.append( script_path )
	_hooks[ script_path ] = row
	if not res_path.is_empty() and res_path != script_path:
		_hooks[ res_path ] = row

	var uid:int = ResourceLoader.get_resource_uid( script_path )
	if uid == -1 and not res_path.is_empty():
		uid = ResourceLoader.get_resource_uid( res_path )
	if uid == -1:
		return

	var uid_text:String = ResourceUID.id_to_text( uid )
	if uid_text.is_empty() or uid_text == script_path:
		return
	_hooks[ uid_text ] = row

#endregion Scripts

#region Paths - Clean a path list.
#MARK: Paths
func                        __Paths__________________              ()->void:pass
# │ ___      _   _
# │| _ \__ _| |_| |_  ___
# │|  _/ _` |  _| ' \(_-<
# │|_| \__,_|\__|_||_/__/
# ╰───────────────────────

static func _clean_dir( raw:String, fallback:String ) -> String:
	var text:String = raw.strip_edges()
	if text.is_empty():
		return fallback

	while text.ends_with( "/" ) and text != "res://":
		text = text.trim_suffix( "/" )
	return text


static func _visit_key( folder_path:String ) -> String:
	var abs_path:String = ProjectSettings.globalize_path( folder_path )
	return abs_path.simplify_path().replace( "\\", "/" ).to_lower()

#endregion Paths
