extends RefCounted

const CaseSession = preload("case_session.gd")
const StrategySession = preload("strategy_session.gd")
const Turn = preload("strategy_turn.gd")
const _WalkFrame = preload("strategy_walk_frame.gd")


enum Op { CONT, WAIT, POP }
enum Phase { ENTER, FILES, DIRS, CHILDREN, OPEN_CASE, AFTER_CASE, AFTER_CHILD, AFTER_NESTED, SEAL }
enum Kind { WALK, PLAIN, BODY }


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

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


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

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


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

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
		session.child_name = str( child.get( &"name", "" ) ).strip_edges()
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
	session.child_name = str( child.get( &"name", "" ) ).strip_edges()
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
