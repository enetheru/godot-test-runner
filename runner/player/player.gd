extends Node

## Play host. Run this scene and pass case paths after `--`.
##
## The tree is the game tree. Hint follows the executable, so an editor
## binary playing this scene reports hint false.

const CaseSessionScript = preload( "uid://blrcpfnrs606p" )


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _ready() -> void:
	# The root is still entering the tree. A timer added now is rejected.
	await get_tree().process_frame

	var paths: PackedStringArray = CaseSessionScript.case_paths()
	if paths.is_empty():
		var session := CaseSessionScript.new()
		session.host = CaseSessionScript.Host.PLAY
		session.refuse( "no path" )
		CaseSessionScript.report( session.record() )
		get_tree().quit()
		return

	for path: String in paths:
		await _run_path( path )
	get_tree().quit()


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _run_path( path: String ) -> void:
	var row: TR_Result = await TR_StrategySession.run_recorded(
			path, CaseSessionScript.Host.PLAY, get_tree() )
	CaseSessionScript.report( row )
