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

const PlayVariant = preload("play_variant.gd")

const HookCatalog = preload( "hook_catalog.gd" )

const PREFIX:String = "plugin/test_runner"

const DEFAULT_CASES_DIR:String = "res://tests"

## Run logs and the live log. An empty [member output] uses this.
const DEFAULT_OUTPUT_DIR:String = "user://test_runner_results"

## Relative path of one run under the output folder. An empty [member output_file_pattern] uses this.
const DEFAULT_RESULT_PATTERN:String = "{dir}/{name}/{runner}/{time}"

# True while [method ensure_play_variants] is writing the rows.
var _assigning_variants:bool = false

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


## Collapsed test-tree rows, as row paths. Stored, and kept out of the inspector.
@export_storage
var tree_folded:PackedStringArray = PackedStringArray():
	set( value ):
		if tree_folded == value:
			return
		tree_folded = value
		emit_changed()


## Left edge of the result pane, in pixels. Negative keeps the scene's split.
@export_storage
var split_offset:int = -1:
	set( value ):
		if split_offset == value:
			return
		split_offset = value
		emit_changed()


@export_category( "Editor Dock" )
## Follow the newest result card.
@export
var autoscroll:bool = false:
	set( value ):
		if autoscroll == value:
			return
		autoscroll = value
		emit_changed()


## Open the run report in the Inspector when a run starts.
@export
var inspector:bool = false:
	set( value ):
		if inspector == value:
			return
		inspector = value
		emit_changed()


@export_category( "Paths" )
## Tokens of added rows that were checked before the run list stored [member enabled_runs].
@export
var enabled_variants:PackedStringArray = PackedStringArray():
	set( value ):
		if enabled_variants == value:
			return
		enabled_variants = value
		emit_changed()


## Binary that runs the reused play pack as template_debug. The play_debug row keeps this path.
@export_global_file( "*.exe" )
var template_debug:String = "":
	set( value ):
		if template_debug == value:
			return
		template_debug = value
		emit_changed()


## Binary that runs the reused play pack as template_release. Empty refuses that menu item.
@export_global_file( "*.exe" )
var template_release:String = "":
	set( value ):
		if template_release == value:
			return
		template_release = value
		emit_changed()


## Folders of TR_Case scripts. An empty list uses [constant DEFAULT_CASES_DIR].
@export_dir
var test_cases:PackedStringArray = PackedStringArray( [ DEFAULT_CASES_DIR ] ):
	set( value ):
		if test_cases == value:
			return
		test_cases = value
		emit_changed()


## Folders searched for hook scripts. [code]hook_catalog.gd[/code] caches each
## script that extends TR_Hook, with its options script and shared resource.
## [member CaseSession.hook_paths] adds a script for that run alone.
## Empty, or a path that is not [code]res://[/code], becomes the hooks folder
## beside this script. The export default cannot know that folder.
@export_dir
var hooks:PackedStringArray = PackedStringArray():
	set( value ):
		if hooks == value:
			return
		hooks = value
		HookCatalog.stale()
		emit_changed()


## Folder for run logs and the live log.
## A [code]user://[/code] path, a [code]res://[/code] path, or an absolute path.
## Empty uses [constant DEFAULT_OUTPUT_DIR].
@export_global_dir
var output:String = DEFAULT_OUTPUT_DIR:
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
@export
var output_file_pattern:String = DEFAULT_RESULT_PATTERN:
	set( value ):
		if output_file_pattern == value:
			return
		output_file_pattern = value
		emit_changed()


@export_category( "Run" )

## Inclusive [constant Log.Level]. Notice is quiet. The numbers are that enum.
@export_enum( "Notice:15", "Info:31", "Debug:63", "Trace:127" )
var logging_level:int = Log.Level.NOTICE:
	set( value ):
		if logging_level == value:
			return
		logging_level = value
		emit_changed()


## Checked launch rows. Bit 0 is the editorscript variant.
## The options inspector does not draw this. [member enabled_runs] is the profile list.
@export_storage
var enabled_run_kinds:int = 1:
	set( value ):
		if enabled_run_kinds == value:
			return
		enabled_run_kinds = value
		emit_changed()


## One row per launch. EditorScript, Play Editor, and Headless stay, and they cannot be removed.
## [code]play_debug[/code] and [code]play_release[/code] are ordinary rows. An empty [member PlayVariant.exe] refuses that row.
@export
var play_variants:Array[PlayVariant] = []:
	set( value ):
		play_variants = value
		if not _assigning_variants:
			_assigning_variants = true
			_assign_variant_ids()
			_assigning_variants = false
			ensure_play_variants()
		emit_changed()


## One bool per launch token. Project Settings lists these.
## The options inspector uses the variant checkbox and the launch menu.
var _run_flags:Dictionary[String, bool] = {}

@export
var enabled_runs:Dictionary[String, bool]:
	get:
		return _run_flag_map( _run_flags )
	set( value ):
		var merged:Dictionary[String, bool] = _run_flag_map( value )
		if _run_flags == merged:
			return
		_run_flags = merged
		emit_changed()


## One bool per detected hook script. A missing path stays on.
## A hook with its own enabled flag is not gated by this dictionary.
var _hook_flags:Dictionary[String, bool] = {}

@export
var enabled_hooks:Dictionary[String, bool]:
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
@export
var hook_opts:Array[TR_HookOpts]:
	get:
		var found:Array[TR_HookOpts] = []
		for path:String in HookCatalog.paths():
			var cfg:TR_HookOpts = HookCatalog.configuration_for( path )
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
	for path:String in HookCatalog.paths():
		var on:bool = true
		if stored.has( path ):
			on = stored[ path ]
		shown[ path ] = on
	return shown


## The inspector shows these rows while Advanced is off.
func _validate_property( property:Dictionary ) -> void:
	var prop_name:String = property.name
	match prop_name:
		"autoscroll", "inspector", "enabled_runs", "logging_level", "output", "output_file_pattern", "play_variants":
			var usage:int = property.usage
			property.usage = usage | PROPERTY_USAGE_EDITOR_BASIC_SETTING
		"hook_opts":
			var shown:int = property.usage
			property.usage = shown & ~PROPERTY_USAGE_STORAGE
		"template_debug", "template_release", "enabled_variants", "enabled_run_kinds":
			property.usage = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_SCRIPT_VARIABLE


## True when [param id] is a checked launch row.
## [member enabled_runs] is the list. A token that is not there yet uses the stored bit or variant token.
func has_run_kind( id:int ) -> bool:
	var token:String = _launch_token( id )
	var flags:Dictionary[String, bool] = enabled_runs
	if flags.has( token ):
		return flags[ token ]
	return false


## Set one launch row. The profile dictionary and the launch menu both read this.
func set_run_enabled( id:int, on:bool ) -> void:
	var token:String = _launch_token( id )
	if token == "":
		return

	var flags:Dictionary[String, bool] = {}
	for key:String in enabled_runs:
		flags[ key ] = enabled_runs[ key ]
	flags[ token ] = on
	enabled_runs = flags


# The current editor rows, then each added row. [method ensure_play_variants] keeps that order.
func _launch_ids() -> Array[int]:
	ensure_play_variants()
	var order:Array[int] = []
	for variant:PlayVariant in play_variants:
		if variant == null or variant.launch_id < 0:
			continue
		order.append( variant.launch_id )
	return order


# Token stored in [member enabled_runs]. Each row uses its resource name.
func _launch_token( id:int ) -> String:
	ensure_play_variants()
	for variant:PlayVariant in play_variants:
		if variant != null and variant.launch_id == id:
			return variant.resource_name
	return ""


# Current launch tokens, with [param stored] winning. A new token uses the old bit or variant list.
func _run_flag_map( stored:Dictionary ) -> Dictionary[String, bool]:
	var shown:Dictionary[String, bool] = {}
	for id:int in _launch_ids():
		var token:String = _launch_token( id )
		if token == "":
			continue

		var on:bool = false
		if stored.has( token ):
			var value:Variant = stored[ token ]
			if value is bool:
				on = value
		elif token == _builtin_token( PlayVariant.HostMode.EDITOR ):
			on = true
		shown[ token ] = on
	return shown


# Resource name of one current-editor row.
func _builtin_token( which:PlayVariant.HostMode ) -> String:
	match which:
		PlayVariant.HostMode.EDITOR:
			return "editorscript"
		PlayVariant.HostMode.SCRIPT:
			return "headless"
		_:
			return "play_editor"


# Label of one current-editor row.
func _current_editor_label( which:PlayVariant.HostMode ) -> String:
	match which:
		PlayVariant.HostMode.EDITOR:
			return "(Current Editor) EditorScript"
		PlayVariant.HostMode.SCRIPT:
			return "(Current Editor) ScriptHost"
		_:
			return "(Current Editor) Play"


# True when [param row] is the current-editor row for [param which].
func _builtin_ok( row:PlayVariant, which:PlayVariant.HostMode ) -> bool:
	if row == null or not row.read_only:
		return false
	if row.host != which or row.launch_id < 0:
		return false
	if row.resource_name != _builtin_token( which ):
		return false
	if row.label != _current_editor_label( which ):
		return false
	return row.build == PlayVariant.Build.EDITOR


# EditorScript, Play, and ScriptHost keep their place. A missing row is created.
func _pin_builtin( claimed:Dictionary, which:PlayVariant.HostMode ) -> PlayVariant:
	var token:String = _builtin_token( which )
	var row:PlayVariant = null
	if claimed.has( token ):
		var found:Variant = claimed[ token ]
		if found is PlayVariant:
			row = found
	if row == null:
		row = PlayVariant.new()
		row.resource_name = token
	row.read_only = true
	row.resource_name = token
	row.build = PlayVariant.Build.EDITOR
	row.host = which
	row.label = _current_editor_label( which )
	return row


## EditorScript, Play, and ScriptHost stay at the front of the list.
## [code]play_debug[/code] and [code]play_release[/code] are not inserted.
func ensure_play_variants() -> void:
	if _assigning_variants:
		return

	var rows:Array[PlayVariant] = play_variants
	var ready:bool = rows.size() >= 3
	if ready:
		ready = _builtin_ok( rows[ 0 ], PlayVariant.HostMode.EDITOR )
	if ready:
		ready = _builtin_ok( rows[ 1 ], PlayVariant.HostMode.PLAY )
	if ready:
		ready = _builtin_ok( rows[ 2 ], PlayVariant.HostMode.SCRIPT )
	if ready:
		for index:int in range( 3, rows.size() ):
			var mid:PlayVariant = rows[ index ]
			if mid == null or _is_builtin_token( mid.resource_name ):
				ready = false
				break
	if ready:
		return

	_assigning_variants = true
	var claimed:Dictionary = {}
	var middle:Array[PlayVariant] = []
	for variant:PlayVariant in rows:
		if variant == null:
			continue

		var token:String = variant.resource_name
		if _is_builtin_token( token ):
			if not claimed.has( token ):
				claimed[ token ] = variant
				continue
			variant.read_only = false
			variant.resource_name = ""
			variant.launch_id = -1
		elif variant.read_only and not claimed.has( _builtin_token( variant.host ) ):
			variant.resource_name = _builtin_token( variant.host )
			claimed[ variant.resource_name ] = variant
			continue
		middle.append( variant )

	var next:Array[PlayVariant] = []
	next.append( _pin_builtin( claimed, PlayVariant.HostMode.EDITOR ) )
	next.append( _pin_builtin( claimed, PlayVariant.HostMode.PLAY ) )
	next.append( _pin_builtin( claimed, PlayVariant.HostMode.SCRIPT ) )
	for item:PlayVariant in middle:
		next.append( item )
	play_variants = next
	_assign_variant_ids()
	_assigning_variants = false


# True when [param token] is one of the three current-editor resource names.
func _is_builtin_token( token:String ) -> bool:
	return token == _builtin_token( PlayVariant.HostMode.EDITOR ) \
		or token == _builtin_token( PlayVariant.HostMode.PLAY ) \
		or token == _builtin_token( PlayVariant.HostMode.SCRIPT )


# Each row keeps a free launch id. An empty name becomes [code]play_<id>[/code].
func _assign_variant_ids() -> void:
	var used:Dictionary = {}
	var next_id:int = 0
	for variant:PlayVariant in play_variants:
		if variant == null:
			continue

		if variant.read_only:
			variant.build = PlayVariant.Build.EDITOR
		if variant.launch_id < 0 or used.has( variant.launch_id ):
			while used.has( next_id ):
				next_id += 1
			variant.launch_id = next_id
			next_id += 1
		elif variant.launch_id >= next_id:
			next_id = variant.launch_id + 1

		if variant.resource_name == "":
			variant.resource_name = "play_%d" % variant.launch_id
		used[ variant.launch_id ] = true
		if variant.resource_name == "play_debug":
			template_debug = variant.exe
		elif variant.resource_name == "play_release":
			template_release = variant.exe


## Give each row a launch id. An empty [member Resource.resource_name] becomes [code]play_<id>[/code].
func assign_play_variants() -> void:
	if _assigning_variants:
		return

	_assigning_variants = true
	_assign_variant_ids()
	_assigning_variants = false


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
	if _shared is TR_Opts:
		var loaded:TR_Opts = _shared
		loaded.ensure_play_variants()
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
	var removed:bool = _writing.erase( id )
	if not removed:
		push_error( "TR_Opts._store: write guard missing" )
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

#endregion Paths
