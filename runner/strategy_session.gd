@tool
extends RefCounted

## Walks a strategy, or a folder of cases and strategies.
##
## A case child gets a [CaseSession]. A strategy child gets this walk
## again. The host is the one the starter set. [method record] is the
## result the panel, play, and the script host read.

const CaseSession = preload("uid://blrcpfnrs606p")
const StrategySession = preload("strategy_session.gd")

const Status = CaseSession.Status


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

var host:CaseSession.Host = CaseSession.Host.EDITOR

## Scene tree for a tree host. Null on the script host.
var scene_tree:SceneTree

var status:Status = Status.UNKNOWN

var runcode:int = FAILED

var output:Array[String] = []

## Hook blocks gathered from the cases this walk ran.
var sections:Array = []

## Hook failures copied from a child. [code]hook_pre[/code] and [code]hook_post[/code].
var extra:Dictionary = {}

# Child results in walk order. [method record] copies them onto the row.
var _child_rows:Array[TR_Result] = []

var case_path:String = ""

## Menu row that started this process.
var launch:CaseSession.Launch = CaseSession.Launch.EDITORSCRIPT

var hint:bool = false

## Editor results. Child cases report through this, same as [member CaseSession.noted]. Empty when unused.
var noted:Callable = Callable()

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
	or scr.get_global_name() == &"TR_Strategy" \
	or scr.is_abstract():
		return false

	var current:Script = scr.get_base_script()
	while current != null:
		if current.get_global_name() == &"TR_Strategy":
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


## Editor folders list [code].gd[/code]. An exported pack lists [code].gdc[/code] and [code].gd.remap[/code] for that script.
static func script_file_name( file_name:String ) -> String:
	if file_name.ends_with( ".gd.remap" ):
		return file_name.trim_suffix( ".remap" )
	if file_name.ends_with( ".gdc" ):
		return file_name.trim_suffix( "c" )
	if file_name.ends_with( ".gd" ):
		return file_name
	return ""


## True when [param file_name] in [param folder] is a case or a strategy.
## A [constant TR_Case.Flags.STRATEGY_CHILD] script is left out.
## An exported name counts as its [code].gd[/code] script.
static func is_row_name( folder:String, file_name:String ) -> bool:
	var script_name:String = script_file_name( file_name )
	if script_name.is_empty():
		return false

	var path:String = folder.path_join( script_name )
	if CaseSession.is_strategy_child( path ):
		return false

	return CaseSession.is_case_path( path ) or is_strategy_path( path )


## Case scripts and strategy scripts in [param folder], sorted by name.
## One [code].gd[/code] name per script. A pack lists the same script twice.
static func row_files( folder:String ) -> Array[String]:
	var names:Array[String] = []
	var seen:Dictionary = {}
	for file_name:String in DirAccess.get_files_at( folder ):
		var script_name:String = script_file_name( file_name )
		if script_name.is_empty() or seen.has( script_name ):
			continue
		if not is_row_name( folder, script_name ):
			continue
		seen[ script_name ] = true
		names.append( script_name )

	names.sort()
	return names


static func run_editor(
			script:GDScript,
			host_tree:SceneTree,
			run_host:CaseSession.Host = CaseSession.Host.EDITOR,
			path:String = "",
			on_note:Callable = Callable() ) -> TR_Result:
	var where:String = path if path != "" else script.resource_path
	return await run_recorded( where, run_host, host_tree, on_note )


## One path on [param run_host]. A null tree uses the script host's loop.
## [Turn] starts the case on a later turn. This call waits for [signal Turn.idle].
static func run_recorded(
			path:String,
			run_host:CaseSession.Host,
			host_tree:SceneTree = null,
			on_note:Callable = Callable() ) -> TR_Result:
	var turn := Turn.new()
	turn.host = run_host
	turn.tree = host_tree
	turn.noted = on_note
	turn.add_path( path )
	turn.arm()
	await turn.idle
	return turn.one_row()


## Fields the hosts share.
func record() -> TR_Result:
	var row:TR_Result = TR_Result.from_run(
			status, runcode, host, launch, hint, case_path,
			output, sections, extra )
	for child:TR_Result in _child_rows:
		row.children.append( child )
	return row


func _begin( path:String ) -> void:
	runcode = OK
	status = Status.UNKNOWN
	output = []
	sections = []
	extra = {}
	_child_rows = []
	case_path = path
	hint = Engine.is_editor_hint()
	launch = CaseSession.detect_launch( host )


func _case_file( path:String ) -> bool:
	return CaseSession.is_case_path( path ) \
		and not is_strategy_path( path ) \
		and not is_dir( path )


func _child_walk() -> StrategySession:
	var sub := StrategySession.new()
	sub.host = host
	sub.scene_tree = scene_tree
	sub._seen = _seen
	sub.noted = noted
	return sub


func _load_strategy( path:String ) -> TR_Strategy:
	var loaded:Resource = load( path )
	if not loaded is GDScript:
		return null

	var scr:GDScript = loaded
	if not scr.can_instantiate():
		return null

	var made:Variant = scr.new()
	if made is TR_Strategy:
		return made

	return null


func _instantiate( session:CaseSession, path:String ) -> TR_Case:
	var loaded:Resource = load( path )
	if not loaded is Script:
		return null

	var scr:Script = loaded
	return session.instantiate( scr )


func _prepared( path:String ) -> CaseSession:
	var session := CaseSession.new()
	session.host = host
	session.case_path = path
	session.noted = noted
	if scene_tree != null:
		session.attach_tree( scene_tree )
	else:
		session.attach_loop()

	return session


func _absorb( rows:Array ) -> void:
	for row:Variant in rows:
		if row is Dictionary:
			sections.append( row )


func _phrase( code:Status, which:int ) -> String:
	var name:String = "UNKNOWN"
	var key:Variant = Status.find_key( code )
	if key != null:
		name = str( key )
	if which < 0 or which == CaseSession.Phase.RUN:
		return name

	var phase_key:Variant = CaseSession.Phase.find_key( which )
	if phase_key == null:
		return name

	return "%s %s" % [ phase_key, name ]


func _take(
		child_name:String,
		expect:Status,
		got:TR_Result,
		hook_plant:bool,
		expect_phase:int = -1,
		fold_sections:bool = false
		) -> void:
	var wanted:Status = expect if expect != Status.UNKNOWN else Status.PASS
	_keep( "%s status=%s expected=%s" % [
		child_name,
		_phrase( got.status, got.phase ),
		_phrase( wanted, expect_phase ),
	] )
	for row:String in got.output:
		_keep( "\t" + row, false )
	if fold_sections:
		_keep_sections( got.sections )

	var missed:bool = got.status != wanted
	if not missed and expect_phase >= 0 and got.phase != expect_phase:
		missed = true
	if missed:
		runcode = FAILED

	got.title = child_name
	_child_rows.append( got )

	if hook_plant:
		return

	if got.extra.get( &"hook_pre", false ) or got.extra.get( &"hook_post", false ):
		runcode = FAILED


func _enter( path:String ) -> bool:
	var key:String = path.trim_suffix( "/" )
	if key == "":
		return true

	if _seen.has( key ):
		_keep( "repeat %s" % key )
		runcode = FAILED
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
	status = Status.PASS if runcode == OK else Status.FAIL


func _keep_sections( rows:Array ) -> void:
	for row:Variant in rows:
		if not row is Dictionary:
			continue
		var hd:Dictionary = row
		var title:String = str( hd.get( &"name", "" ) ).strip_edges()
		var text:String = str( hd.get( &"text", "" ) ).strip_edges()
		if title == "" or text == "":
			continue
		_keep( "\t--- %s ---" % title, false )
		for part:String in text.split( "\n" ):
			_keep( "\t" + part, false )


func _keep( text:String, live:bool = true ) -> void:
	output.append( text )
	if live and noted.is_valid():
		noted.call( "", text )


# One queue for every host. Each case starts from [signal _turn] on the main
# thread. The handler returns without awaiting [method CaseSession.run].
class Turn:
	## One finished root path, or one planted body.
	signal reported( row:TR_Result )

	## The queue has nothing left to start.
	signal idle

	var host:CaseSession.Host = CaseSession.Host.EDITOR

	var tree:SceneTree

	## Same callback as [member StrategySession.noted]. Copied onto each walk.
	var noted:Callable = Callable()

	## Called before the next root. True skips the roots still queued.
	var should_stop:Callable = Callable()

	var rows:Array[TR_Result] = []

	var _roots:Array = []

	var _stack:Array = []

	var _case_open:bool = false

	var _queued:bool = false

	var _closed:bool = false

	signal _turn


	func _init() -> void:
		var turn_err: int = _turn.connect( _on_turn )
		if turn_err != OK:
			push_error( "turn connect failed (%s)" % error_string( turn_err ) )


	func add_path( path:String ) -> void:
		_roots.append( path )


	func add_body( session:CaseSession, case_body:TR_Case ) -> void:
		var job := _BodyJob.new()
		job.session = session
		job.case_body = case_body
		_roots.append( job )


	func arm() -> void:
		if _queued or _closed:
			return

		_queued = true
		_turn.emit.call_deferred()


	func one_row() -> TR_Result:
		if rows.is_empty():
			var missing := TR_Result.new()
			missing.status = CaseSession.Status.FAIL
			missing.runcode = FAILED
			missing.reason = "no result"
			return missing

		return rows[ 0 ]


	func _on_turn() -> void:
		_queued = false
		if _closed or _case_open:
			return

		_advance()


	func _advance() -> void:
		while true:
			if _case_open or _closed:
				return

			if _stack.is_empty():
				if not _pull_root():
					_close()
					return

				continue

			var frame: _WalkFrame = _stack.back()
			var op: int = frame.poll( self )
			if op == _WalkFrame.Op.WAIT:
				return

			if op != _WalkFrame.Op.POP:
				continue

			_stack.pop_back()
			if _stack.is_empty():
				if frame.report:
					_emit_row( frame.row )

				continue

			var parent: _WalkFrame = _stack.back()
			parent.receive( frame )


	func _pull_root() -> bool:
		if _roots.is_empty():
			return false

		if should_stop.is_valid() and should_stop.call():
			_roots.clear()
			return false

		var item: Variant = _roots[ 0 ]
		_roots.remove_at( 0 )
		var frame := _WalkFrame.new()
		frame.report = true
		if item is String:
			var path: String = item
			frame.path = path
			if StrategySession.is_dir( path ) or StrategySession.is_strategy_path( path ):
				frame.kind = _WalkFrame.Kind.WALK
				frame.walk = _make_walk()
				frame.phase = _WalkFrame.Phase.ENTER
			else:
				frame.kind = _WalkFrame.Kind.PLAIN
				frame.phase = _WalkFrame.Phase.OPEN_CASE
		elif item is _BodyJob:
			var job: _BodyJob = item
			frame.kind = _WalkFrame.Kind.BODY
			frame.session = job.session
			frame.case_body = job.case_body
			frame.phase = _WalkFrame.Phase.OPEN_CASE
		else:
			return _pull_root()

		_stack.append( frame )
		return true


	func _make_walk() -> StrategySession:
		var walk := StrategySession.new()
		walk.host = host
		walk.scene_tree = tree
		walk.noted = noted
		return walk


	func push_walk( walk:StrategySession, path:String ) -> void:
		var frame := _WalkFrame.new()
		frame.kind = _WalkFrame.Kind.WALK
		frame.walk = walk
		frame.path = path
		frame.report = false
		frame.phase = _WalkFrame.Phase.ENTER
		_stack.append( frame )


	func _launch( session:CaseSession, case_body:TR_Case ) -> void:
		_case_open = true
		var err: int = session.finished.connect( _on_case_finished, CONNECT_ONE_SHOT )
		if err != OK:
			push_error( "case finished connect failed (%s)" % error_string( err ) )
			_case_open = false
			return

		# Await would join this case under the turn.
		@warning_ignore( "missing_await" )
		session.run( case_body )


	func _on_case_finished() -> void:
		_case_open = false
		# The capture's disconnect is still unwinding. The next case waits one frame.
		if tree != null:
			var frame_err: int = tree.process_frame.connect( _on_turn, CONNECT_ONE_SHOT )
			if frame_err != OK:
				push_error( "turn frame connect failed (%s)" % error_string( frame_err ) )
				arm()
			return

		arm()


	func _emit_row( row:TR_Result ) -> void:
		rows.append( row )
		reported.emit( row )


	func _close() -> void:
		if _closed:
			return

		_closed = true
		idle.emit.call_deferred()


class _BodyJob:
	var session:CaseSession
	var case_body:TR_Case


class _WalkFrame:
	enum Op { CONT, WAIT, POP }
	enum Phase { ENTER, FILES, DIRS, CHILDREN, OPEN_CASE, AFTER_CASE, AFTER_CHILD, AFTER_NESTED, SEAL }
	enum Kind { WALK, PLAIN, BODY }

	var kind: int = Kind.WALK
	var phase: int = Phase.ENTER
	var walk: StrategySession
	var path: String = ""
	var report: bool = false
	var names: Array[String] = []
	var index: int = 0
	var body: TR_Strategy
	var children: Array = []
	var child_i: int = 0
	var child: Dictionary = {}
	var session: CaseSession
	var case_body: TR_Case
	var row: TR_Result


	func poll( turn:Turn ) -> int:
		if kind == Kind.PLAIN or kind == Kind.BODY:
			return _poll_direct( turn )

		return _poll_walk( turn )


	func receive( done:_WalkFrame ) -> void:
		if phase == Phase.FILES or phase == Phase.DIRS:
			walk._absorb( done.walk.sections )
			walk._take( done.path.get_file(), CaseSession.Status.PASS, done.row, false )
			return

		if phase == Phase.AFTER_NESTED:
			_took_strategy( done.row, done.walk.sections )


	func _poll_direct( turn:Turn ) -> int:
		if phase == Phase.AFTER_CASE:
			row = session.record()
			return Op.POP

		if kind == Kind.PLAIN and not _open_plain( turn ):
			row = session.record()
			return Op.POP

		phase = Phase.AFTER_CASE
		turn._launch( session, case_body )
		return Op.WAIT


	func _open_plain( turn:Turn ) -> bool:
		session = CaseSession.new()
		session.host = turn.host
		session.noted = turn.noted
		if turn.tree != null:
			session.attach_tree( turn.tree )
		else:
			session.attach_loop()

		var loaded: Resource = load( path )
		if not loaded is GDScript:
			session.refuse( "not a script", path )
			return false

		var scr: GDScript = loaded
		case_body = session.instantiate( scr )
		if case_body == null:
			session.refuse( "not a case", path )
			return false

		return true


	func _poll_walk( turn:Turn ) -> int:
		if phase == Phase.ENTER:
			return _enter( turn )

		if phase == Phase.FILES or phase == Phase.DIRS:
			return _names( turn )

		if phase == Phase.CHILDREN:
			return _next_child( turn )

		if phase == Phase.OPEN_CASE:
			return _open_walk_case( turn )

		if phase == Phase.AFTER_CASE:
			walk._absorb( session.sections )
			walk._take( path.get_file(), CaseSession.Status.PASS, session.record(), false )
			phase = Phase.SEAL
			return Op.CONT

		if phase == Phase.AFTER_CHILD:
			_took_strategy( session.record(), session.sections )
			return Op.CONT

		walk._seal()
		row = walk.record()
		return Op.POP


	func _enter( _turn:Turn ) -> int:
		walk._begin( path )
		if StrategySession.is_dir( path ):
			if not walk._enter( path ):
				phase = Phase.SEAL
				return Op.CONT

			names = StrategySession.row_files( path )
			index = 0
			phase = Phase.FILES
			return Op.CONT

		if StrategySession.is_strategy_path( path ):
			if not walk._enter( path ):
				phase = Phase.SEAL
				return Op.CONT

			body = walk._load_strategy( path )
			if body == null:
				walk.runcode = FAILED
				walk._keep( "not a strategy" )
				phase = Phase.SEAL
				return Op.CONT

			children = body._children()
			child_i = 0
			phase = Phase.CHILDREN
			return Op.CONT

		if CaseSession.is_case_path( path ):
			phase = Phase.OPEN_CASE
			return Op.CONT

		walk.runcode = FAILED
		walk._keep( "not a case or strategy" )
		phase = Phase.SEAL
		return Op.CONT


	func _names( turn:Turn ) -> int:
		if index >= names.size():
			if phase == Phase.FILES:
				names = walk._child_dirs( path )
				index = 0
				phase = Phase.DIRS
				return Op.CONT

			phase = Phase.SEAL
			return Op.CONT

		var child_path: String = path.path_join( names[ index ] )
		index += 1
		if StrategySession.is_strategy_path( child_path ) \
		and not CaseSession.path_runs( walk.launch, child_path ):
			return Op.CONT

		var sub: StrategySession = walk._child_walk()
		turn.push_walk( sub, child_path )
		return Op.CONT


	func _next_child( turn:Turn ) -> int:
		if child_i >= children.size():
			phase = Phase.SEAL
			return Op.CONT

		var item: Variant = children[ child_i ]
		child_i += 1
		if not item is Dictionary:
			return Op.CONT

		child = item
		if child.has( &"skip" ):
			walk._keep( str( child.skip ) )
			return Op.CONT

		if child.get( &"case" ) is TR_Case:
			session = walk._prepared( path )
			case_body = child.case
			phase = Phase.AFTER_CHILD
			turn._launch( session, case_body )
			return Op.WAIT

		if child.get( &"path" ) is String:
			var child_path: String = child.path
			if walk._case_file( child_path ):
				return _open_strategy_file( turn, child_path )

			phase = Phase.AFTER_NESTED
			var sub: StrategySession = walk._child_walk()
			turn.push_walk( sub, child_path )
			return Op.CONT

		walk.runcode = FAILED
		walk._keep( "child has no case" )
		return Op.CONT


	func _open_strategy_file( turn:Turn, child_path:String ) -> int:
		session = walk._prepared( child_path )
		case_body = walk._instantiate( session, child_path )
		if case_body == null:
			session.refuse( "not a case", child_path )
			_took_strategy( session.record(), session.sections )
			return Op.CONT

		phase = Phase.AFTER_CHILD
		turn._launch( session, case_body )
		return Op.WAIT


	func _took_strategy( got:TR_Result, _extra_sections:Array ) -> void:
		# The child line carries its own hook block. Absorbing it stacks one
		# tracy-capture section on the strategy for every child.
		var expect:CaseSession.Status = CaseSession.read_expect( child )
		var expect_phase:int = CaseSession.read_expect_phase( child )
		var hook_plant:bool = child.get( &"hook_plant", false )
		walk._take( str( child.get( &"name", path ) ), expect, got, hook_plant, expect_phase, true )
		if body != null and not body._accept( child, got.status, got.phase ):
			walk.runcode = FAILED

		phase = Phase.CHILDREN


	func _open_walk_case( turn:Turn ) -> int:
		session = walk._prepared( path )
		case_body = walk._instantiate( session, path )
		if case_body == null:
			session.refuse( "not a case", path )
			walk._absorb( session.sections )
			walk._take( path.get_file(), CaseSession.Status.PASS, session.record(), false )
			phase = Phase.SEAL
			return Op.CONT

		phase = Phase.AFTER_CASE
		turn._launch( session, case_body )
		return Op.WAIT
