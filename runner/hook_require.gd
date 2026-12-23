@tool
extends RefCounted

##[codeblock lang=text]
##│ _  _          _     ___               _
##│| || |___  ___| |__ | _ \___ __ _ _  _(_)_ _ ___
##│| __ / _ \/ _ \ / / |   / -_) _` | || | | '_/ -_)
##│|_||_\___/\___/_\_\ |_|_\___\__, |\_,_|_|_| \___|
##╰───────────────────────────────|_|─────────────────
##[/codeblock]A hook folder names the engine class it needs.
##
## [method decline] reads [code]require.cfg[/code] beside the hook scripts.
## False means the scanner may load that folder.
## [method declined] is the folders left unloaded, path to missing class.

# Name of the text file in the hook folder.
const _FILE:String = "require.cfg"

# Folder path → missing engine class. [method clear] drops this.
static var _declined:Dictionary = {}


## Drop the refusals from the last scan.
static func clear() -> void:
	_declined = {}


## True when [param folder_path] must stay unloaded. The missing class is kept for [method declined].
static func decline( folder_path:String ) -> bool:
	var missing:StringName = _missing_class( folder_path )
	if missing.is_empty():
		return false

	_declined[ folder_path ] = missing
	return true


## Folders [method decline] refused on the last scan. The key is the folder path. The value is the missing engine class.
static func declined() -> Dictionary:
	return _declined.duplicate()


# Engine class from require.cfg when this binary does not have it. Empty when the folder may be scanned.
static func _missing_class( folder_path:String ) -> StringName:
	var path:String = folder_path.path_join( _FILE )
	if not FileAccess.file_exists( path ):
		return &""

	var cfg:ConfigFile = ConfigFile.new()
	var loaded:Error = cfg.load( path )
	if loaded != OK:
		push_error( "hook_require: require.cfg unreadable %s (%s)" % [ path, error_string( loaded ) ] )
		return &"require.cfg"

	var named:String = str( cfg.get_value( "engine", "class", "" ) ).strip_edges()
	if named.is_empty():
		push_error( "hook_require: require.cfg has no class %s" % path )
		return &"require.cfg"

	var engine_class:StringName = StringName( named )
	if ClassDB.class_exists( engine_class ):
		return &""
	return engine_class
