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

	_tree_panel.bind_service( service )
	_results_panel.bind_service( service )


func _exit_tree() -> void:
	if _split_moved \
	and is_instance_valid( _split ):
		_store_split()


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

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
