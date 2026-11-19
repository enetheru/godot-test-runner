extends MainLoop

## Script host. Point `-s` here, and pass case paths after `--`.
##
## This process has a loop and no scene tree. A case marked `NEEDS_TREE`
## is refused before its body starts.
##
## [signal iterated] fires at the start of each later turn, after the
## platform frame mark. Capture waits on it instead of a scene-tree timer.

const CaseSessionScript = preload( "uid://blrcpfnrs606p" )

## Fired once per main-loop turn after the first. Capture awaits this.
signal iterated


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# TR_Case paths after `--`. _initialize reads them.
var _paths: PackedStringArray = PackedStringArray()

# Next path. _process advances it.
var _index: int = 0

# True when no case path was passed.
var _empty: bool = false

# True after the first turn has started the walk.
var _started: bool = false

# True after the last path has been reported.
var _quit: bool = false


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _initialize() -> void:
	_paths = CaseSessionScript.case_paths()
	_empty = _paths.is_empty()
	if not _empty:
		return

	var session := CaseSessionScript.new()
	session.host = CaseSessionScript.Host.SCRIPT
	session.refuse( "no path" )
	CaseSessionScript.report( session.record() )


func _process( _delta: float ) -> bool:
	if _empty or _quit:
		return true

	if not _started:
		_started = true
		@warning_ignore("missing_await")
		_drive()
		return false

	iterated.emit()
	return _quit


func _drive() -> void:
	while _index < _paths.size():
		var path: String = _paths[ _index ]
		_index += 1
		await _run_path( path )

	_quit = true


func _run_path( path: String ) -> void:
	if TR_StrategySession.is_dir( path ) \
	or TR_StrategySession.is_strategy_path( path ):
		var walk := TR_StrategySession.new()
		walk.host = CaseSessionScript.Host.SCRIPT
		await walk.run_path_await( path )
		CaseSessionScript.report( walk.record() )
		return

	var session := CaseSessionScript.new()
	session.host = CaseSessionScript.Host.SCRIPT
	session.attach_loop()
	var loaded: Resource = load( path )
	if loaded is GDScript:
		var scr: GDScript = loaded
		var case: TR_Case = session.instantiate( scr )
		if case == null:
			session.refuse( "not a case", path )
		else:
			await session.run_await( case )
	else:
		session.refuse( "not a script", path )

	CaseSessionScript.report( session.record() )
