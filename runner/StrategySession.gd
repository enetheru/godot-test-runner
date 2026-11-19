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

## Child outcomes, hook failures, skips, and repeats. Not log text.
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


static func strategy_files( folder:String ) -> Array[String]:
	var out:Array[String] = []
	for file_name:String in DirAccess.get_files_at( folder ):
		if file_name.ends_with( ".gd" ) and is_strategy_path( folder.path_join( file_name ) ):
			out.append( file_name )

	out.sort()
	return out


## Case scripts and strategy scripts in [param folder], sorted by name.
static func row_files( folder:String ) -> Array[String]:
	var names:Array[String] = []
	for file_name:String in TR_CaseSession.case_files( folder ):
		names.append( file_name )

	for file_name:String in strategy_files( folder ):
		if names.has( file_name ):
			continue

		names.append( file_name )

	names.sort()
	return names


static func run_editor(
			script:GDScript,
			scene_tree:SceneTree,
			run_host:TR_CaseSession.Host = TR_CaseSession.Host.EDITOR,
			path:String = "" ) -> TR_Result:
	var walk := TR_StrategySession.new()
	walk.host = run_host
	walk.tree = scene_tree
	var where:String = path if path != "" else script.resource_path
	await walk.run_path_await( where )
	return walk.record()


func run_path_sync( path:String ) -> void:
	_begin( path )
	_dispatch_sync( path )
	_seal()


func run_path_await( path:String ) -> void:
	_begin( path )
	await _dispatch_await( path )
	_seal()


## Fields the hosts share.
func record() -> TR_Result:
	var row := TR_Result.new()
	row.status = status
	row.runcode = runcode
	row.host = host
	row.flavour = flavour
	row.hint = hint
	row.path = case_path
	row.output = output.duplicate()
	row.sections = sections.duplicate( true )
	row.extra = extra.duplicate( true )
	return row


func _begin( path:String ) -> void:
	runcode = TR_CaseSession.TEST_OK
	status = Status.UNKNOWN
	output = PackedStringArray()
	sections = []
	extra = {}
	case_path = path
	hint = Engine.is_editor_hint()
	flavour = _flavour()


func _dispatch_sync( path:String ) -> void:
	if is_dir( path ):
		_folder_sync( path )
		return

	if is_strategy_path( path ):
		_strategy_sync( path )
		return

	if TR_CaseSession.is_case_path( path ):
		var ran:TR_CaseSession = _run_case_path_sync( path )
		_absorb( ran.sections )
		_take( path.get_file(), Status.PASS, ran.record(), false )
		return

	runcode = TR_CaseSession.TEST_FAILED
	_keep( "not a case or strategy" )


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


func _folder_sync( folder:String ) -> void:
	if not _enter( folder ):
		return

	_walk_names_sync( folder )


func _folder_await( folder:String ) -> void:
	if not _enter( folder ):
		return

	await _walk_names_await( folder )


func _walk_names_sync( folder:String ) -> void:
	for file_name:String in _child_files( folder ):
		var path:String = folder.path_join( file_name )
		var sub:TR_StrategySession = _child_walk()
		sub.run_path_sync( path )
		_absorb( sub.sections )
		_take( file_name, Status.PASS, sub.record(), false )

	for dir_name:String in _child_dirs( folder ):
		var path:String = folder.path_join( dir_name )
		var sub:TR_StrategySession = _child_walk()
		sub.run_path_sync( path )
		_absorb( sub.sections )
		_take( dir_name, Status.PASS, sub.record(), false )


func _walk_names_await( folder:String ) -> void:
	for file_name:String in _child_files( folder ):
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


func _strategy_sync( path:String ) -> void:
	if not _enter( path ):
		return

	var body:TR_StrategyScript = _load_strategy( path )
	if body == null:
		runcode = TR_CaseSession.TEST_FAILED
		_keep( "not a strategy" )
		return

	_children_sync( body, path )


func _strategy_await( path:String ) -> void:
	if not _enter( path ):
		return

	var body:TR_StrategyScript = _load_strategy( path )
	if body == null:
		runcode = TR_CaseSession.TEST_FAILED
		_keep( "not a strategy" )
		return

	await _children_await( body, path )


func _children_sync( body:TR_StrategyScript, path:String ) -> void:
	for child_v:Variant in body._children():
		if not child_v is Dictionary:
			continue

		var child:Dictionary = child_v
		if child.has( &"skip" ):
			_skip( str( child.skip ) )
			continue

		var got:TR_Result = TR_Result.new()
		if child.get( &"case" ) is TR_Case:
			var plant:TR_Case = child.case
			var ran:TR_CaseSession = _run_body_sync( plant, path )
			got = ran.record()
			_absorb( ran.sections )
		elif child.get( &"path" ) is String:
			var child_path:String = child.path
			if _case_file( child_path ):
				var ran_file:TR_CaseSession = _run_case_path_sync( child_path )
				got = ran_file.record()
				_absorb( ran_file.sections )
			else:
				var sub:TR_StrategySession = _child_walk()
				sub.run_path_sync( child_path )
				got = sub.record()
				_absorb( sub.sections )
		else:
			runcode = TR_CaseSession.TEST_FAILED
			_keep( "child has no case" )
			continue

		var expect:Status = child.get( &"expect", Status.PASS )
		var hook_plant:bool = child.get( &"hook_plant", false )
		_take(
			str( child.get( &"name", path ) ),
			expect,
			got,
			hook_plant )
		if not body._accept( child, got.status ):
			runcode = TR_CaseSession.TEST_FAILED


func _children_await( body:TR_StrategyScript, path:String ) -> void:
	for child_v:Variant in body._children():
		if not child_v is Dictionary:
			continue

		var child:Dictionary = child_v
		if child.has( &"skip" ):
			_skip( str( child.skip ) )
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

		var expect:Status = child.get( &"expect", Status.PASS )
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


func _run_case_path_sync( path:String ) -> TR_CaseSession:
	var session:TR_CaseSession = _prepared( path )
	var body:TR_Case = _instantiate( session, path )
	if body == null:
		session.refuse( "not a case", path )
		return session

	session.run_sync( body )
	return session


func _run_case_path_await( path:String ) -> TR_CaseSession:
	var session:TR_CaseSession = _prepared( path )
	var body:TR_Case = _instantiate( session, path )
	if body == null:
		session.refuse( "not a case", path )
		return session

	await session.run_await( body )
	return session


func _run_body_sync( body:TR_Case, path:String ) -> TR_CaseSession:
	var session:TR_CaseSession = _prepared( path )
	session.run_sync( body )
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
	var child:Dictionary = {
		&"name": child_name,
		&"status": got.status,
		&"expected": wanted,
		&"path": got.path,
		&"reason": got.reason,
		&"extra": got.extra.duplicate( true ),
	}
	var kids:Array = extra.get( &"children", [] )
	kids.append( child )
	extra.children = kids

	_keep( "%s status=%s expected=%s" % [
		child_name, Status.find_key( got.status ), Status.find_key( wanted ),
	] )
	for row:String in got.output:
		_keep( "\t" + row )

	if got.status != wanted:
		runcode = TR_CaseSession.TEST_FAILED

	if hook_plant:
		return

	var nested:Dictionary = child.extra
	if nested.get( &"hook_pre", false ) or nested.get( &"hook_post", false ):
		runcode = TR_CaseSession.TEST_FAILED


func _enter( path:String ) -> bool:
	var key:String = path.trim_suffix( "/" )
	if key == "":
		return true

	if _seen.has( key ):
		_repeat( key )
		return false

	_seen[ key ] = true
	return true


func _skip( why:String ) -> void:
	var skips:Array = extra.get( &"skips", [] )
	skips.append( why )
	extra.skips = skips
	_keep( why )


func _repeat( key:String ) -> void:
	var repeats:Array = extra.get( &"repeats", [] )
	repeats.append( key )
	extra.repeats = repeats
	_keep( "repeat %s" % key )
	runcode = TR_CaseSession.TEST_FAILED


func _child_files( folder:String ) -> Array[String]:
	return row_files( folder )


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
