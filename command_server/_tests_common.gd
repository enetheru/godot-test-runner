@tool
extends RefCounted

##[codeblock lang=text]
##│ _____       _         ___
##│|_   _|__ __| |_ ___  / __|___ _ __  _ __  ___ _ _
##│  | |/ -_|_-<  _(_-< | (__/ _ \ '  \| '  \/ _ \ ' \
##│  |_|\___/__/\__/__/  \___\___/_|_|_|_|_|_\___/_||_|
##╰──────────────────────────────────────────────────────
##[/codeblock]Shared helpers for TESTS_* Command Server handlers.
##
## Description.
##[br][br]
## More detail…

const Log = preload( "uid://br7jtx5cntuan" )
const Plugin = preload( "../plugin.gd" )
const Service = preload( "../runner/service.gd" )

const SERVICE_MISSING := "ERROR: TestRunner service not available (enable enetheru.test-runner)"


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

static func find_test_runner_plugin() -> Plugin:
	if not Engine.is_editor_hint():
		return null
	var base:Control = EditorInterface.get_base_control()
	if not is_instance_valid( base ):
		return null
	var tree:SceneTree = base.get_tree()
	if not is_instance_valid( tree ):
		return null
	return _find_plugin( tree.root )


static func get_service() -> Service:
	var plugin:Plugin = find_test_runner_plugin()
	if not is_instance_valid( plugin ):
		return null
	return plugin.get_test_runner_service()


static func dict_error( arguments:Dictionary ) -> String:
	if arguments.has( &"error" ):
		return str( arguments[&"error"] )
	if arguments.has( "error" ):
		return str( arguments["error"] )
	return ""


static func bool_arg( arguments:Dictionary, key:StringName, default_v:bool = false ) -> bool:
	var v:Variant = default_v
	if arguments.has( key ):
		v = arguments[key]
	elif arguments.has( String( key ) ):
		v = arguments[String( key )]
	return v if v is bool else default_v


static func string_arg( arguments:Dictionary, key:StringName, default_v:String = "" ) -> String:
	var v:Variant = default_v
	if arguments.has( key ):
		v = arguments[key]
	elif arguments.has( String( key ) ):
		v = arguments[String( key )]
	return str( v ) if v != null else default_v


## Parse trailing flag tokens: level= / lvl=, parallel, and play=.
## Returns remaining positional tokens plus the flags.
static func parse_flags( args:String ) -> Dictionary:
	var tokens:PackedStringArray = args.strip_edges().split( " ", false )
	var positional:Array = []
	var lvl:int = -1
	var lvl_set:bool = false
	var parallel_set:bool = false
	var parallel:bool = false
	var play_set:bool = false
	var play:String = ""

	for t:String in tokens:
		var low:String = t.to_lower()
		if low == "level" or low == "lvl":
			return {
				&"error": "ERROR: level needs notice, info, debug, or trace",
			}
		if low.begins_with( "level=" ) or low.begins_with( "lvl=" ):
			var name:String = low.substr( low.find( "=" ) + 1 )
			var got:int = Log.parse_level( name )
			if got < 0:
				return { &"error": "ERROR: bad level '%s'" % name }
			if lvl_set and lvl != got:
				return { &"error": "ERROR: level given twice" }
			lvl = got
			lvl_set = true
		elif low == "parallel" or low == "parallel=1" or low == "parallel=true":
			parallel = true
			parallel_set = true
		elif low == "parallel=0" or low == "parallel=false":
			parallel = false
			parallel_set = true
		elif low.begins_with( "parallel=" ):
			return { &"error": "ERROR: bad flag token '%s'" % t }
		elif low.begins_with( "play=" ):
			var which:String = low.substr( low.find( "=" ) + 1 )
			if which != "editor" and which != "debug" \
					and which != "release" and which != "all":
				return { &"error": "ERROR: bad play '%s' (editor|debug|release|all)" % which }
			if play_set and play != which:
				return { &"error": "ERROR: play given twice" }
			play = which
			play_set = true
		else:
			positional.append( t )

	return {
		&"positional": positional,
		&"lvl": lvl,
		&"parallel": parallel,
		&"lvl_set": lvl_set,
		&"parallel_set": parallel_set,
		&"play": play,
		&"play_set": play_set,
	}


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

static func _find_plugin( n:Node ) -> Plugin:
	var scr:Script = n.get_script()
	if scr == Plugin:
		return n as Plugin
	if is_instance_valid( scr ):
		var path:String = scr.resource_path
		if path.ends_with( "enetheru.test-runner/plugin.gd" ) \
		or path.ends_with( "test-runner/plugin.gd" ):
			return n as Plugin

	for c:Node in n.get_children():
		var found:Plugin = _find_plugin( c )
		if is_instance_valid( found ):
			return found

	return null
