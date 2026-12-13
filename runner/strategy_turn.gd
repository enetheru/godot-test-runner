extends RefCounted

const CaseSession = preload("case_session.gd")
const StrategySession = preload("strategy_session.gd")
const _WalkFrame = preload("strategy_walk_frame.gd")
const RunHost = CaseSession.RunHost


class _BodyJob:
	var session:CaseSession
	var case_body:TR_Case


# One queue for every host. Each case starts from [signal _turn] on the main
# thread. The handler returns without awaiting [method CaseSession.run].

# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

var host:RunHost = RunHost.EDITOR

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


#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

## One finished root path, or one planted body.
signal reported( row:TR_Result )

## The queue has nothing left to start.
signal idle

signal _turn


#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

func _on_turn() -> void:
	_queued = false
	if _closed or _case_open:
		return

	_advance()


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


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _init() -> void:
	var turn_err: int = _turn.connect( _on_turn )
	if turn_err != OK:
		push_error( "turn connect failed (%s)" % error_string( turn_err ) )


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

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


func push_walk( walk:StrategySession, path:String ) -> void:
	var frame := _WalkFrame.new()
	frame.kind = _WalkFrame.Kind.WALK
	frame.walk = walk
	frame.path = path
	frame.report = false
	frame.phase = _WalkFrame.Phase.ENTER
	_stack.append( frame )


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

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


func _emit_row( row:TR_Result ) -> void:
	rows.append( row )
	reported.emit( row )


func _close() -> void:
	if _closed:
		return

	_closed = true
	idle.emit.call_deferred()
