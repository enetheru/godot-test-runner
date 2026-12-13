extends Node

##[codeblock lang=text]
##│ ___ _
##│| _ \ |__ _ _  _ ___ _ _
##│|  _/ / _` | || / -_) '_|
##│|_| |_\__,_|\_, \___|_|
##╰────────────|__/───────────
##[/codeblock]Play host. Run this scene and pass case paths after `--`.
##
## Description.
##[br][br]
## More detail…

## The tree is the game tree. Hint follows the executable, so an editor
## binary playing this scene reports hint false.

const CaseSession = preload( "uid://blrcpfnrs606p" )
const StrategySession = preload("uid://yfn2jm4gvf36")
const RunHost = CaseSession.RunHost

# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# Kept until [signal StrategySession.Turn.idle]. A local would free it.
var _turn: StrategySession.Turn


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _ready() -> void:
	# The pack lists this scene as the project main scene. It is still the play host.
	CaseSession.player_scene = true
	var paths: PackedStringArray = CaseSession.case_paths()
	if paths.is_empty():
		var session := CaseSession.new()
		session.host = RunHost.PLAY
		session.refuse( "no path" )
		CaseSession.report( session.record() )
		get_tree().quit()
		return

	# Leave _ready before the first case. A timer added during entry is rejected.
	_turn = StrategySession.Turn.new()
	_turn.host = RunHost.PLAY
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
	CaseSession.report( row )


func _quit_play() -> void:
	get_tree().quit()
