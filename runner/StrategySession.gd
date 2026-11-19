@tool
class_name TR_StrategySession
extends RefCounted

## Walks a strategy, or a folder of cases and strategies.
##
## A case child gets a [TR_CaseSession]. A strategy child gets this walk
## again. The host is the one the starter set. [method record] is the
## result the panel, play, and the script host read.

const Status = TR_CaseSession.Status


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

var host:TR_CaseSession.Host = TR_CaseSession.Host.EDITOR

var tree:SceneTree

var status:Status = Status.UNKNOWN

var runcode:int = TR_CaseSession.TEST_FAILED

var output:PackedStringArray = PackedStringArray()

## Hook blocks gathered from the cases this walk ran.
var sections:Array = []

## Hook failures copied from a child. [code]hook_pre[/code] and [code]hook_post[/code].
var extra:Dictionary = {}

var case_path:String = ""

var flavour:String = ""

var hint:bool = false

# Paths already entered. Shared with a nested walk.
var _seen:Dictionary = {}


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

static func is_strategy_script( scr:Script ) -> bool:
	if scr == null \
	or scr.get_global_name() == &"TR_StrategyScript" \
	or scr.is_abstract():
		return false

	var current:Script = scr.get_base_script()
	while current != null:
		if current.get_global_name() == &"TR_StrategyScript":
			return true

		current = current.get_base_script()

	return false


static func is_strategy_path( path:String ) -> bool:
	if not path.ends_with( ".gd" ) or not ResourceLoader.exists( path ):
		return false

	var loaded:Resource = load( path )
	if not loaded is Script:
		return false

	var scr:Script = loaded
	return is_strategy_script( scr )


static func is_dir( path:String ) -> bool:
	if path.ends_with( ".gd" ):
		return false

	return DirAccess.open( path ) != null


## True when [param file_name] in [param folder] is a case or a strategy.
static func is_row_name( folder:String, file_name:String ) -> bool:
	if not file_name.ends_with( ".gd" ):
		return false

	var path:String = folder.path_join( file_name )
	return TR_CaseSession.is_case_path( path ) or is_strategy_path( path )


## Case scripts and strategy scripts in [param folder], sorted by name.
static func row_files( folder:String ) -> Array[String]:
	var names:Array[String] = []
	for file_name:String in DirAccess.get_files_at( folder ):
		if is_row_name( folder, file_name ):
			names.append( file_name )

	names.sort()
	return names


static func run_editor(
			script:GDScript,
			scene_tree:SceneTree,
			run_host:TR_CaseSession.Host = TR_CaseSession.Host.EDITOR,
			path:String = "" ) -> TR_Result:
	var where:String = path if path != "" else script.resource_path
	return await run_recorded( where, run_host, scene_tree )


## One path on [param run_host]. A null tree uses the script host's loop.
static func run_recorded(
			path:String,
			run_host:TR_CaseSession.Host,
			scene_tree:SceneTree = null ) -> TR_Result:
	if is_dir( path ) or is_strategy_path( path ):
		var walk := TR_StrategySession.new()
		walk.host = run_host
		walk.tree = scene_tree
		await walk.run_path_await( path )
		return walk.record()

	var session := TR_CaseSession.new()
	session.host = run_host
	if scene_tree != null:
		session.attach_tree( scene_tree )
	else:
		session.attach_loop()

	var loaded:Resource = load( path )
	if not loaded is GDScript:
		session.refuse( "not a script", path )
		return session.record()

	var scr:GDScript = loaded
	var case:TR_Case = session.instantiate( scr )
	if case == null:
		session.refuse( "not a case", path )
		return session.record()

	await session.run_await( case )
	return session.record()


func run_path_await( path:String ) -> void:
	_begin( path )
	await _dispatch_await( path )
	_seal()


## Fields the hosts share.
func record() -> TR_Result:
	return TR_Result.from_run(
			status, runcode, host, flavour, hint, case_path,
			output, sections, extra )


func _begin( path:String ) -> void:
	runcode = TR_CaseSession.TEST_OK
	status = Status.UNKNOWN
	output = PackedStringArray()
	sections = []
	extra = {}
	case_path = path
	hint = Engine.is_editor_hint()
	flavour = _flavour()


func _dispatch_await( path:String ) -> void:
	if is_dir( path ):
		await _folder_await( path )
		return

	if is_strategy_path( path ):
		await _strategy_await( path )
		return

	if TR_CaseSession.is_case_path( path ):
		var ran:TR_CaseSession = await _run_case_path_await( path )
		_absorb( ran.sections )
		_take( path.get_file(), Status.PASS, ran.record(), false )
		return

	runcode = TR_CaseSession.TEST_FAILED
	_keep( "not a case or strategy" )


func _folder_await( folder:String ) -> void:
	if not _enter( folder ):
		return

	await _walk_names_await( folder )


func _walk_names_await( folder:String ) -> void:
	for file_name:String in row_files( folder ):
		var path:String = folder.path_join( file_name )
		var sub:TR_StrategySession = _child_walk()
		await sub.run_path_await( path )
		_absorb( sub.sections )
		_take( file_name, Status.PASS, sub.record(), false )

	for dir_name:String in _child_dirs( folder ):
		var path:String = folder.path_join( dir_name )
		var sub:TR_StrategySession = _child_walk()
		await sub.run_path_await( path )
		_absorb( sub.sections )
		_take( dir_name, Status.PASS, sub.record(), false )


func _strategy_await( path:String ) -> void:
	if not _enter( path ):
		return

	var body:TR_StrategyScript = _load_strategy( path )
	if body == null:
		runcode = TR_CaseSession.TEST_FAILED
		_keep( "not a strategy" )
		return

	await _children_await( body, path )


func _children_await( body:TR_StrategyScript, path:String ) -> void:
	for child_v:Variant in body._children():
		if not child_v is Dictionary:
			continue

		var child:Dictionary = child_v
		if child.has( &"skip" ):
			_keep( str( child.skip ) )
			continue

		var got:TR_Result = TR_Result.new()
		if child.get( &"case" ) is TR_Case:
			var plant:TR_Case = child.case
			var ran:TR_CaseSession = await _run_body_await( plant, path )
			got = ran.record()
			_absorb( ran.sections )
		elif child.get( &"path" ) is String:
			var child_path:String = child.path
			if _case_file( child_path ):
				var ran_file:TR_CaseSession = await _run_case_path_await( child_path )
				got = ran_file.record()
				_absorb( ran_file.sections )
			else:
				var sub:TR_StrategySession = _child_walk()
				await sub.run_path_await( child_path )
				got = sub.record()
				_absorb( sub.sections )
		else:
			runcode = TR_CaseSession.TEST_FAILED
			_keep( "child has no case" )
			continue

		var expect:Status = TR_CaseSession.status_from( child.get( &"expect", Status.PASS ), Status.PASS )
		var hook_plant:bool = child.get( &"hook_plant", false )
		_take(
			str( child.get( &"name", path ) ),
			expect,
			got,
			hook_plant )
		if not body._accept( child, got.status ):
			runcode = TR_CaseSession.TEST_FAILED


func _case_file( path:String ) -> bool:
	return TR_CaseSession.is_case_path( path ) \
		and not is_strategy_path( path ) \
		and not is_dir( path )


func _child_walk() -> TR_StrategySession:
	var sub := TR_StrategySession.new()
	sub.host = host
	sub.tree = tree
	sub._seen = _seen
	return sub


func _load_strategy( path:String ) -> TR_StrategyScript:
	var loaded:Resource = load( path )
	if not loaded is GDScript:
		return null

	var scr:GDScript = loaded
	if not scr.can_instantiate():
		return null

	var made:Variant = scr.new()
	if made is TR_StrategyScript:
		return made

	return null


func _run_case_path_await( path:String ) -> TR_CaseSession:
	var session:TR_CaseSession = _prepared( path )
	var body:TR_Case = _instantiate( session, path )
	if body == null:
		session.refuse( "not a case", path )
		return session

	await session.run_await( body )
	return session


func _run_body_await( body:TR_Case, path:String ) -> TR_CaseSession:
	var session:TR_CaseSession = _prepared( path )
	await session.run_await( body )
	return session


func _instantiate( session:TR_CaseSession, path:String ) -> TR_Case:
	var loaded:Resource = load( path )
	if not loaded is Script:
		return null

	var scr:Script = loaded
	return session.instantiate( scr )


func _prepared( path:String ) -> TR_CaseSession:
	var session := TR_CaseSession.new()
	session.host = host
	session.case_path = path
	if tree != null:
		session.attach_tree( tree )
	else:
		session.attach_loop()

	return session


func _absorb( rows:Array ) -> void:
	for row:Variant in rows:
		if row is Dictionary:
			sections.append( row )


func _take(
		child_name:String,
		expect:Status,
		got:TR_Result,
		hook_plant:bool
		) -> void:
	var wanted:Status = expect if expect != Status.UNKNOWN else Status.PASS
	_keep( "%s status=%s expected=%s" % [
		child_name, Status.find_key( got.status ), Status.find_key( wanted ),
	] )
	for row:String in got.output:
		_keep( "\t" + row )

	if got.status != wanted:
		runcode = TR_CaseSession.TEST_FAILED

	if hook_plant:
		return

	if got.extra.get( &"hook_pre", false ) or got.extra.get( &"hook_post", false ):
		runcode = TR_CaseSession.TEST_FAILED


func _enter( path:String ) -> bool:
	var key:String = path.trim_suffix( "/" )
	if key == "":
		return true

	if _seen.has( key ):
		_keep( "repeat %s" % key )
		runcode = TR_CaseSession.TEST_FAILED
		return false

	_seen[ key ] = true
	return true


func _child_dirs( folder:String ) -> Array[String]:
	var names:Array[String] = []
	for dir_name:String in DirAccess.get_directories_at( folder ):
		if dir_name.begins_with( "." ):
			continue

		names.append( dir_name )

	names.sort()
	return names


func _seal() -> void:
	status = Status.PASS if runcode == TR_CaseSession.TEST_OK else Status.FAIL


func _keep( text:String ) -> void:
	if output.append( text ):
		push_error( "TR_StrategySession._keep: append failed" )


func _flavour() -> String:
	if OS.has_feature( "template_release" ):
		return "template_release"

	if OS.has_feature( "template_debug" ):
		return "template_debug"

	if OS.has_feature( "editor" ):
		return "editor"

	return "unknown"
