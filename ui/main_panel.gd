@tool
extends VBoxContainer

##[codeblock lang=text]
##│ __  __      _        ___               _
##│|  \/  |__ _(_)_ _   | _ \__ _ _ _  ___| |
##│| |\/| / _` | | ' \  |  _/ _` | ' \/ -_) |
##│|_|  |_\__,_|_|_||_| |_| \__,_|_||_\___|_|
##╰────────────────────────────────────────────
##[/codeblock]Main Panel
##
## Description.
##[br][br]
## More detail…
#[br][color=goldenrod]TODO[/color]:

const Service = preload( "uid://dmaf85hvsuhon" )
const TreePanel = preload("uid://dofeuh6tpv4h8")
const ResultsPanel = preload("uid://5asj1u6v5r8k")


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

## The plugin assigns this before the dock enters the tree.
var service:Service = null

# Scene nodes. Assigned when the dock is ready.
# The split, the tree, and the result cards.
@onready var _split: HSplitContainer = $TestOutput
@onready var _tree_panel:TreePanel = $TestOutput/TreePanel
@onready var _results_panel:ResultsPanel = $TestOutput/ResultsPanel

# True after the user moves the split. The exit path writes that offset.
var _split_moved:bool = false


#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

func _on_split_drag_started() -> void:
	_split_moved = true


func _on_split_drag_ended() -> void:
	_store_split()


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _ready() -> void:
	if not _split.drag_started.is_connected( _on_split_drag_started ):
		@warning_ignore( "return_value_discarded" )
		_split.drag_started.connect( _on_split_drag_started )

	if not _split.drag_ended.is_connected( _on_split_drag_ended ):
		@warning_ignore( "return_value_discarded" )
		_split.drag_ended.connect( _on_split_drag_ended )

	_restore_split.call_deferred()

	_bind_panels()
	_tree_panel.bind_service( service )
	_results_panel.bind_service( service )
	_results_panel.restore_shown()


func _exit_tree() -> void:
	if _split_moved \
	and is_instance_valid( _split ):
		_store_split()


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

# The tree owns the marks. The results list paints them and asks the tree when a card is clicked.
func _bind_panels() -> void:
	_connect( _tree_panel.marks_changed, _results_panel.mirror_marks, "marks" )
	_connect( _tree_panel.row_chosen, _results_panel.focus_path, "row" )
	_connect( _tree_panel.marks_held, _results_panel.hold_marks, "hold" )
	_connect( _results_panel.case_picked, _tree_panel.select_case, "pick" )
	_connect( _results_panel.case_run, _tree_panel.launch_case, "case run" )
	_connect( _results_panel.run_cancel, _tree_panel.cancel, "run cancel" )
	_connect( _results_panel.result_cleared, _tree_panel.clear_path_status, "result cleared" )
	_connect( _results_panel.result_shown, _tree_panel.show_stored, "result shown" )
	_connect( _tree_panel.run_inspect, _results_panel.open_run, "inspect" )


# Connect once. A second ready must not stack the same callback.
func _connect( sig:Signal, method:Callable, what:String ) -> void:
	if sig.is_connected( method ):
		return

	var err:int = sig.connect( method )
	if err != OK:
		push_error( "main_panel: %s connect failed (%s)" % [ what, error_string( err ) ] )


func _store_split() -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return

	if is_instance_valid( _split ):
		var offsets:PackedInt32Array = _split.split_offsets
		if not offsets.is_empty():
			var px:int = offsets[ 0 ]
			if opts.split_offset != px:
				opts.split_offset = px


func _restore_split() -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null \
	or opts.split_offset < 0 \
	or not is_instance_valid( _split ):
		return

	var offsets:PackedInt32Array = _split.split_offsets
	if offsets.is_empty():
		offsets = PackedInt32Array( [ opts.split_offset ] )
	else:
		offsets[ 0 ] = opts.split_offset

	_split.split_offsets = offsets
