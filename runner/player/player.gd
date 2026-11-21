extends Node

## Play host. Run this scene and pass case paths after `--`.
##
## The tree is the game tree. Hint follows the executable, so an editor
## binary playing this scene reports hint false.

const CaseSessionScript = preload( "uid://blrcpfnrs606p" )

# Kept until [signal TR_StrategySession.Turn.idle]. A local would free it.
var _turn: TR_StrategySession.Turn


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _ready() -> void:
	var paths: PackedStringArray = CaseSessionScript.case_paths()
	if paths.is_empty():
		var session := CaseSessionScript.new()
		session.host = CaseSessionScript.Host.PLAY
		session.refuse( "no path" )
		CaseSessionScript.report( session.record() )
		get_tree().quit()
		return

	# Leave _ready before the first case. A timer added during entry is rejected.
	_turn = TR_StrategySession.Turn.new()
	_turn.host = CaseSessionScript.Host.PLAY
	_turn.tree = get_tree()
	for path: String in paths:
		_turn.add_path( path )

	var reported_err: int = _turn.reported.connect( _report_row )
	if reported_err != OK:
		push_error( "play report connect failed (%s)" % error_string( reported_err ) )

	var idle_err: int = _turn.idle.connect( _quit_play )
	if idle_err != OK:
		push_error( "play idle connect failed (%s)" % error_string( idle_err ) )

	var frame_err: int = get_tree().process_frame.connect( _turn.arm, CONNECT_ONE_SHOT )
	if frame_err != OK:
		push_error( "play frame connect failed (%s)" % error_string( frame_err ) )


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _report_row( row: TR_Result ) -> void:
	CaseSessionScript.report( row )


func _quit_play() -> void:
	get_tree().quit()
