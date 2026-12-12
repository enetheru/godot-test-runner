@tool
class_name TR_HookOpts
extends Resource

##[codeblock lang=text]
##│ _  _          _      ___       _
##│| || |___  ___| |__  / _ \ _ __| |_ ___
##│| __ / _ \/ _ \ / / | (_) | '_ \  _(_-<
##│|_||_\___/\___/_\_\  \___/| .__/\__/__/
##╰──────────────────────────|_|────────────
##[/codeblock]Base for a hook's options resource.
##
## [method shared] is that resource. The base returns null.
## A derived script overrides it with the saved resource.


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# Path of the opts script to the loaded companion, or false when there is none.
static var _inspectors:Dictionary = {}

# True while a companion is loading, so a nested parse does not load it again.
static var _inspector_busy:Dictionary = {}


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

static func shared() -> TR_HookOpts:
	return null


## True when this resource has an [code]enabled[/code] property.
func uses_enabled() -> bool:
	for prop:Dictionary in get_property_list():
		if str( prop.get( &"name", "" ) ) == "enabled":
			return true

	return false


## The [code]enabled[/code] flag. True when this resource has no such property.
func hook_enabled() -> bool:
	if not uses_enabled():
		return true

	return bool( get( &"enabled" ) )


## Write the [code]enabled[/code] flag. No effect when this resource has no such property.
func set_hook_enabled( on:bool ) -> void:
	if not uses_enabled():
		return

	set( &"enabled", on )


## ProjectSettings prefix for this resource. Empty lets the plugin name it from the hook file.
func settings_prefix() -> String:
	return ""


## Editor for [param prop_name]. Null keeps the default control.
##
## The companion script is optional. It sits beside this script:
## [code]tracy_opts.gd[/code] looks for [code]tracy_opts_inspector.gd[/code]
## in the same folder. When that file is absent, the addon's [code]ui[/code]
## folder is used. The file is loaded only in the editor, and only once,
## so a nested inspector does not load it again.
func property_editor( prop_name:String ) -> Object:
	if not OS.has_feature( "editor" ):
		return null

	var scr:GDScript = _inspector_script()
	if scr == null:
		return null

	return scr.call( &"for_property", prop_name )


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _inspector_script() -> GDScript:
	var opts_path:String = get_script().resource_path
	if opts_path.is_empty():
		return null

	if _inspectors.has( opts_path ):
		var cached:Variant = _inspectors[ opts_path ]
		if cached is GDScript:
			return cached
		return null

	if _inspector_busy.get( opts_path, false ):
		return null

	_inspector_busy[ opts_path ] = true
	var companion:String = _inspector_companion( opts_path )
	var scr:GDScript = null
	if ResourceLoader.exists( companion ):
		var loaded:Resource = load( companion )
		if loaded is GDScript:
			scr = loaded

	if scr == null:
		_inspectors[ opts_path ] = false
	else:
		_inspectors[ opts_path ] = scr

	_inspector_busy[ opts_path ] = false
	return scr


func _inspector_companion( opts_path:String ) -> String:
	var leaf:String = opts_path.get_file().get_basename() + "_inspector.gd"
	var beside:String = opts_path.get_base_dir().path_join( leaf )
	if ResourceLoader.exists( beside ):
		return beside

	var addon:String = _addon_of( opts_path )
	if addon.is_empty():
		return ""
	return addon.path_join( "ui" ).path_join( leaf )


# Addon folder for a script that lives under addons/.
func _addon_of( script_path:String ) -> String:
	var dir:String = script_path.get_base_dir()
	while not dir.is_empty():
		var parent:String = dir.get_base_dir()
		if parent.get_file() == "addons":
			return dir
		if parent == dir:
			return ""
		dir = parent
	return ""
