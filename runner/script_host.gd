extends MainLoop

##[codeblock lang=text]
##│ ___         _      _   _  _        _
##│/ __| __ _ _(_)_ __| |_| || |___ __| |_
##│\__ \/ _| '_| | '_ \  _| __ / _ (_-<  _|
##│|___/\__|_| |_| .__/\__|_||_\___/__/\__|
##╰──────────────|_|─────────────────────────
##[/codeblock]Script host. Point `-s` here, and pass case paths after `--`.
##
## Description.
##[br][br]
## More detail…
##
## This process has a loop and no scene tree. A case whose
## [method TR_Case._features] mask includes [code]NEEDS_TREE[/code]
## is refused before its body starts.
##
## [signal iterated] fires at the start of each later turn, after the
## platform frame mark. Capture waits on it instead of a scene-tree timer.

const CaseSession = preload( "uid://blrcpfnrs606p" )
const StrategySession = preload("uid://yfn2jm4gvf36")
const RunHost = CaseSession.RunHost


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# TR_Case paths after `--`. _initialize reads them.
var _paths: PackedStringArray = PackedStringArray()

# Kept until [signal StrategySession.Turn.idle].
var _turn: StrategySession.Turn

# True when no case path was passed.
var _empty: bool = false

# True after the first turn has started the walk.
var _started: bool = false

# True after the last path has been reported.
var _quit: bool = false


#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

## Fired once per main-loop turn after the first. Capture awaits this.
signal iterated


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _initialize() -> void:
	_paths = CaseSession.case_paths()
	_empty = _paths.is_empty()
	if not _empty:
		return

	var session := CaseSession.new()
	session.host = RunHost.SCRIPT
	session.refuse( "no path" )
	CaseSession.report( session.record() )


func _process( _delta: float ) -> bool:
	if _empty or _quit:
		return true

	if not _started:
		_started = true
		_arm_turn()
		return false

	iterated.emit()
	return _quit


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _arm_turn() -> void:
	_turn = StrategySession.Turn.new()
	_turn.host = RunHost.SCRIPT
	for path: String in _paths:
		_turn.add_path( path )

	var reported_err: int = _turn.reported.connect( _report_row )
	if reported_err != OK:
		push_error( "script report connect failed (%s)" % error_string( reported_err ) )

	var idle_err: int = _turn.idle.connect( _mark_quit )
	if idle_err != OK:
		push_error( "script idle connect failed (%s)" % error_string( idle_err ) )

	_turn.arm()


func _report_row( row: TR_Result ) -> void:
	CaseSession.report( row )


func _mark_quit() -> void:
	_quit = true
