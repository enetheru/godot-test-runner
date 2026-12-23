@tool
extends RefCounted

##[codeblock lang=text]
##│ _  _          _      ___      _        _
##│| || |___  ___| |__  / __|__ _| |_ __ _| |___  __ _
##│| __ / _ \/ _ \ / / | (__/ _` |  _/ _` | / _ \/ _` |
##│|_||_\___/\___/_\_\  \___\__,_|\__\__,_|_\___/\__, |
##╰──────────────────────────────────────────────|___/───
##[/codeblock]The hook scripts and the folders a missing engine class leaves out.
##
## [method declined] lists the folders left unloaded. [method paths] is the script list.
## [method script_for] and [method configuration_for] read one cached row.

# Nested hook folders stop here. The same cap as the case walk.
const _MAX_DEPTH:int = 32

# Name of the text file in the hook folder.
const _FILE:String = "require.cfg"


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# False after the folder list changes, until [method scan] runs.
static var _ready:bool = false

# Path, resource path, and uid text → one scan row.
static var _rows:Dictionary = {}

# Scanned hook paths, in folder order.
static var _order:Array[String] = []

# Folder path → missing engine class. [method scan] drops this.
static var _declined:Dictionary = {}


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## Walk the saved hook folders. Keep each script that extends TR_Hook, and cache
## its options script and shared resource.
static func scan() -> void:
	_rows.clear()
	_order = []
	_declined = {}

	var visited:Dictionary = {}
	for root:String in _roots():
		_scan_dir( root, 0, visited )

	_ready = true


## The saved folder list changed. The next read scans again.
static func stale() -> void:
	_ready = false


## Hook script paths from the last scan, in folder order.
static func paths() -> PackedStringArray:
	if not _ready:
		scan()
	return PackedStringArray( _order )


## Folders the last scan left unloaded. The key is the folder path. The value is the missing engine class.
static func declined() -> Dictionary:
	if not _ready:
		scan()
	return _declined.duplicate()


## Cached row for [param script_path]. Empty when the scan did not keep that path.
## [code]script[/code] is the hook [GDScript]. [code]opts_script[/code] is the
## options [GDScript], or null. [code]shared[/code] is the shared [TR_HookOpts], or null.
static func row( script_path:String ) -> Dictionary:
	if not _ready:
		scan()

	var key:String = script_path.strip_edges()
	if key.is_empty() or not _rows.has( key ):
		return {}

	var found:Variant = _rows[ key ]
	if found is Dictionary:
		return found
	return {}


## Cached hook script for [param script_path]. Null when the scan did not keep it.
static func script_for( script_path:String ) -> GDScript:
	var found:Dictionary = row( script_path )
	var scr:Variant = found.get( &"script", null )
	if scr is GDScript:
		return scr
	return null


## Shared options resource for the hook script at [param script_path].
static func configuration_for( script_path:String ) -> TR_HookOpts:
	var found:Dictionary = row( script_path )
	var shared_v:Variant = found.get( &"shared", null )
	if shared_v is TR_HookOpts:
		return shared_v
	return null


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

static func _extends_script( scr:Script, base:Script ) -> bool:
	var current:Script = scr
	while current != null:
		if current == base:
			return true

		current = current.get_base_script()
	return false


static func _roots() -> PackedStringArray:
	var out:Array[String] = []
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return PackedStringArray()

	for entry:String in opts.hooks:
		var cleaned:String = _clean_dir( entry, "" )
		if cleaned.is_empty() or out.has( cleaned ):
			continue
		out.append( cleaned )
	return PackedStringArray( out )


static func _scan_dir( folder_path:String, depth:int, visited:Dictionary ) -> void:
	if depth > _MAX_DEPTH:
		return

	var key:String = _visit_key( folder_path )
	if key.is_empty() or visited.has( key ):
		return
	visited[ key ] = true

	var opened:DirAccess = DirAccess.open( folder_path )
	if opened == null:
		# A missing folder is not a case failure. The card stays the case result.
		push_warning( "hook_catalog: missing %s" % folder_path )
		return

	if _decline( folder_path ):
		return

	var file_names:PackedStringArray = DirAccess.get_files_at( folder_path )
	file_names.sort()
	for file_name:String in file_names:
		var script_name:String = _script_name( file_name )
		if script_name.is_empty():
			continue
		_consider( folder_path.path_join( script_name ) )

	if depth == _MAX_DEPTH:
		return

	var folder_names:PackedStringArray = DirAccess.get_directories_at( folder_path )
	folder_names.sort()
	for folder_name:String in folder_names:
		if folder_name.is_empty() or folder_name.begins_with( "." ):
			continue
		_scan_dir( folder_path.path_join( folder_name ), depth + 1, visited )


# True when require.cfg names an engine class this binary does not have. The missing class is kept for [method declined].
static func _decline( folder_path:String ) -> bool:
	var missing:StringName = _missing_class( folder_path )
	if missing.is_empty():
		return false

	_declined[ folder_path ] = missing
	return true


# Engine class from require.cfg when this binary does not have it. Empty when the folder may be scanned.
static func _missing_class( folder_path:String ) -> StringName:
	var path:String = folder_path.path_join( _FILE )
	if not FileAccess.file_exists( path ):
		return &""

	var cfg:ConfigFile = ConfigFile.new()
	var loaded:Error = cfg.load( path )
	if loaded != OK:
		push_error( "hook_catalog: require.cfg unreadable %s (%s)" % [ path, error_string( loaded ) ] )
		return &"require.cfg"

	var named:String = str( cfg.get_value( "engine", "class", "" ) ).strip_edges()
	if named.is_empty():
		push_error( "hook_catalog: require.cfg has no class %s" % path )
		return &"require.cfg"

	var engine_class:StringName = StringName( named )
	if ClassDB.class_exists( engine_class ):
		return &""
	return engine_class


# Editor folders list .gd. An exported pack lists .gdc and .gd.remap.
static func _script_name( file_name:String ) -> String:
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


static func _consider( script_path:String ) -> void:
	if script_path.is_empty() \
	or not ResourceLoader.exists( script_path ):
		return

	var gd:GDScript = load( script_path )
	if gd == null:
		push_error( "hook_catalog: not a script %s" % script_path )
		return

	if not _extends_script( gd, TR_Hook ):
		return

	if not gd.can_instantiate():
		push_error( "hook_catalog: cannot instantiate %s" % script_path )
		return

	var opts_gd:GDScript = null
	var shared_opts:TR_HookOpts = null
	# The loaded script is a [TR_Hook]. The analyzer only sees [GDScript].
	@warning_ignore( "unsafe_method_access" )
	var named:Variant = gd._hook_opts()
	if named != null and not named is GDScript:
		push_error( "hook_catalog: options script is not a script %s" % script_path )
	elif named is GDScript:
		var named_gd:GDScript = named
		if not _extends_script( named_gd, TR_HookOpts ):
			push_error( "hook_catalog: options script does not extend TR_HookOpts %s" % script_path )
		else:
			opts_gd = named_gd
			@warning_ignore( "unsafe_method_access" )
			var shared_v:Variant = opts_gd.shared()
			if shared_v is TR_HookOpts:
				shared_opts = shared_v
			elif shared_v != null:
				push_error( "hook_catalog: shared options are not TR_HookOpts %s" % script_path )

	var stored:Dictionary = {
		&"script": gd,
		&"opts_script": opts_gd,
		&"shared": shared_opts,
	}
	_remember( script_path, gd, stored )


static func _remember( script_path:String, gd:GDScript, stored:Dictionary ) -> void:
	var res_path:String = gd.resource_path
	if _rows.has( script_path ) \
	or ( not res_path.is_empty() and _rows.has( res_path ) ):
		return

	_order.append( script_path )
	_rows[ script_path ] = stored
	if not res_path.is_empty() and res_path != script_path:
		_rows[ res_path ] = stored

	var uid:int = ResourceLoader.get_resource_uid( script_path )
	if uid == -1 and not res_path.is_empty():
		uid = ResourceLoader.get_resource_uid( res_path )
	if uid == -1:
		return

	var uid_text:String = ResourceUID.id_to_text( uid )
	if uid_text.is_empty() or uid_text == script_path:
		return
	_rows[ uid_text ] = stored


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
