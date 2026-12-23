@tool
extends VBoxContainer

##[codeblock lang=text]
##│ ___             _ _        ___               _
##│| _ \___ ____  _| | |_ ___ | _ \__ _ _ _  ___| |
##│|   / -_|_-< || | |  _(_-< |  _/ _` | ' \/ -_) |
##│|_|_\___/__/\_,_|_|\__/__/ |_| \__,_|_||_\___|_|
##╰──────────────────────────────────────────────────
##[/codeblock]Cards for each run, and the help page.
##
## Description.
##[br][br]
## More detail…
#[br][color=goldenrod]TODO[/color]:

const PlayVariant = preload("uid://cyi5moua4b0el")
const CaseSession = preload( "uid://blrcpfnrs606p" )
const Service = preload( "uid://dmaf85hvsuhon" )
const InfoBox = preload( "uid://gli414sa5hot" )
const INFO_BOX = preload( "uid://dt0eqt7nuorql" )


## Status values on a report row.
const Status = CaseSession.Status

## Help page shown from the Help button.
const HELP_PATH:String = "res://addons/enetheru.test-runner/ui/help.md"

# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

## The list scrolls inside this. A new card is brought into view here.
@onready var scroll_container: ScrollContainer = $ScrollContainer

## One card per result, in the order they finished.
@onready var list: VBoxContainer = $ScrollContainer/List

# Follow the newest card until the user scrolls or clicks a case.
@onready var _autoscroll: CheckBox = $Tools/Autoscroll

# Open the run report in the Inspector when a run starts.
@onready var _autoinspect: CheckBox = $Tools/Autoinspect

# The popup has to take the click. Passthrough was landing every press on the editor.
@onready var _help_popup: PopupPanel = $PopupPanel

# The help file after headings and code spans are marked.
@onready var _help_text: RichTextLabel = $PopupPanel/HelpText

# The dock assigns this in [method bind_service].
var _service:Service = null

# Editor run that [signal Service.test_started] opened. The finish seals this one.
var _live:InfoBox.Run = null

# EditorScript run opened for a path. A progress line stays on that run.
var _editor_run:Dictionary = {}

# File paths the tree has marked. Empty paints no cards.
var _marked:PackedStringArray = PackedStringArray()

# Last case card the user clicked. Independent of the tree marks.
var _active:InfoBox = null

# Run whose case is in progress. The progress colour stays on the run.
var _running:InfoBox.Run = null

# Play or headless run opened before that host started. Keyed by case path.
var _host_run:Dictionary = {}

# Paths already filled for the open host. The batch must not add a second run.
var _host_done:Dictionary = {}

# Newest run. Autoscroll follows this one.
var _latest:Control = null

# True while a run holds the tree marks. Card clicks do not change them.
var _hold_marks:bool = false

# True while this panel is moving the scroll bar.
var _scroll_lock:bool = false


#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

## A card click asks the tree to mark [param path]. Shift sets [param additive].
signal case_picked( path:String, additive:bool )

## The run button on a launch type. The tree runs [param path] as [param kind_id].
signal case_run( path:String, kind_id:int )

## The replay button on a running row. The tree stops the open job.
signal run_cancel

## No card remains for this case. The tree clears that row's result.
signal result_cleared( path:String )

## One run put back on the list. The tree paints that column.
signal result_shown( path:String, kind_id:int, row:TR_Result )


#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

#region Tool events - Help, Clear, the view checks, and the options resource.
#MARK: Tool events
func                        __Tool_events____________              ()->void:pass
# │ _____         _                   _
# │|_   _|__  ___| |  _____ _____ _ _| |_ ___
# │  | |/ _ \/ _ \ | / -_) V / -_) ' \  _(_-<
# │  |_|\___/\___/_| \___|\_/\___|_||_\__/__/
# ╰───────────────────────────────────────────

# The popup has to take the click. Passthrough was landing every press on the editor.
func _on_help_pressed() -> void:
	# Click-through made every press land on the editor, which hid the popup.
	_help_popup.mouse_passthrough = false
	_help_popup.wrap_controls = false
	_help_text.text = _help_bbcode( _load_help() )
	var bounds:Vector2 = get_viewport_rect().size
	var width:int = maxi( mini( int( bounds.x * 0.62 ), 880 ), 520 )
	var height:int = maxi( mini( int( bounds.y * 0.72 ), 760 ), 420 )
	_help_popup.size = Vector2i( width, height )
	_help_popup.popup_centered()
	_help_text.call_deferred( "scroll_to_line", 0 )
	_help_text.call_deferred( "grab_focus" )


# Clear lives on the service. This button only asks.
func _on_clear_pressed() -> void:
	if is_instance_valid( _service ):
		_service.clear_results()


# The options resource is edited in the inspector.
func _on_options_pressed() -> void:
	if not Engine.is_editor_hint():
		return

	EditorInterface.inspect_object( TR_Opts.shared() )


# Turning Autoinspect on shows the run that is open. Turning it off leaves the Inspector.
func _on_autoinspect_toggled( on:bool ) -> void:
	_keep_checks()
	if not on or not Engine.is_editor_hint():
		return

	var run:InfoBox.Run = _live if _live != null else _running
	if run == null or run.report == null:
		return

	EditorInterface.inspect_object( run.report, "", true )


# Turning autoscroll on jumps to the newest card. Turning it off leaves the view.
func _on_autoscroll_toggled( on:bool ) -> void:
	_keep_checks()
	if on and is_instance_valid( _latest ):
		_reveal_card( _latest )


# A scroll the user made turns autoscroll off. The programmatic scroll does not.
func _on_user_scroll( _value:float ) -> void:
	if _scroll_lock:
		return

	_pause_autoscroll()


# The launch-type button asks the tree to run this case as that type.
func _on_kind_run( path:String, kind_id:int ) -> void:
	case_run.emit( path, kind_id )


# The replay button on a running launch stops the open job.
func _on_run_cancel() -> void:
	run_cancel.emit()


# The header click selects the case and makes this card active.
func _on_card_chosen( additive:bool, card:InfoBox ) -> void:
	_pause_autoscroll()
	_set_active( card )
	if _hold_marks or card.script_path() == "":
		return

	case_picked.emit( card.script_path(), additive )


# Remove drops this card. A later run of the same case builds a new one.
func _on_card_removed( card:InfoBox ) -> void:
	var path:String = card.script_path()
	if _active == card:
		_active = null

	if _latest == card:
		_latest = null

	list.remove_child( card )
	card.queue_free()

	if path == "" \
	or _newest( path ) != null:
		return

	Service.forget_shown( path )
	result_cleared.emit( path )

#endregion Tool events


#region Service events - The service reports a row, a batch, or a cleared list.
#MARK: Service events
func                        __Service_events_________              ()->void:pass
# │ ___              _                          _
# │/ __| ___ _ ___ _(_)__ ___   _____ _____ _ _| |_ ___
# │\__ \/ -_) '_\ V / / _/ -_) / -_) V / -_) ' \  _(_-<
# │|___/\___|_|  \_/|_\__\___| \___|\_/\___|_||_\__/__/
# ╰─────────────────────────────────────────────────────

# EditorScript has no batch. The card has to exist before the case writes into the slot.
func _on_test_started( path:String, title:String, description:String, hooks:Dictionary ) -> void:
	var card:InfoBox = _ensure_case( path, _card_name( path, title ), description )
	var run:InfoBox.Run = card.add_run( CaseSession.launch_id_for_host( PlayVariant.HostMode.EDITOR ) )
	run.set_content( "Running", "" )
	_set_running( run )
	_note_latest( card )
	_live = run
	_editor_run[ path ] = run
	_show_report( card, run )
	hooks[&"slot"] = run.hook_slot()


# The run stored more records. The cell and the open inspector apply them.
func _on_test_recorded( path:String, pieces:Array ) -> void:
	var found:Variant = _editor_run.get( path, null )
	if not found is InfoBox.Run:
		return

	var run:InfoBox.Run = found
	for item:Variant in pieces:
		if item is Dictionary:
			var piece:Dictionary = item
			run.apply( piece )
	if run.report != null:
		run.report.touch()


# The live card is the one test_started opened. A finish with no card has nothing to fill.
func _on_test_finished( _path:String, row:TR_Result, _info_text:String ) -> void:
	if _live == null:
		return

	var logged:String = "\n".join( TR_Result.plain( row.output ) )
	var label:String = TR_Result.label( row.status, row.runcode, logged, row.phase_name() )
	_live.take( row )
	_live.keep_log( row.output )
	_live.seal( label )
	_set_running( null )
	_note_latest( _latest )
	_live = null


# Play and headless open a Running card before the process starts.
func _on_host_started( kind_id:int, paths:PackedStringArray ) -> void:
	for path:String in paths:
		var card:InfoBox = _case_card( path )
		var run:InfoBox.Run = card.add_run( kind_id )
		run.set_content( "Running", "" )
		run.set_running( true )
		_running = run
		var _cleared:bool = _host_done.erase( path )
		_host_run[ path ] = run
		_note_latest( card )
		_show_report( card, run )


# A case in the open batch finished. The card from [method _on_host_started] is filled.
func _on_host_row( kind_id:int, row:TR_Result ) -> void:
	_apply_host_row( kind_id, row )


# Text from a one-case host, while that process is still running.
func _on_host_line( path:String, text:String ) -> void:
	var stored:Variant = _host_run.get( path, null )
	if stored is InfoBox.Run:
		var run:InfoBox.Run = stored
		run.append_output( text )


# Play and headless finish a host at once. A path the report missed still gets a card.
func _on_host_batch( kind_id:int, paths:PackedStringArray ) -> void:
	var seen:Dictionary = {}
	for row:TR_Result in CaseSession.load_report():
		if row.path == "":
			continue
		_apply_host_row( kind_id, row )
		seen[ row.path ] = true

	for path:String in paths:
		if seen.has( path ):
			continue
		var missing:TR_Result = TR_Result.new()
		missing.path = path
		missing.status = Status.FAIL
		missing.runcode = FAILED
		missing.reason = "No result."
		missing.output.append( TR_Result.mark( missing.reason ) )
		_apply_host_row( kind_id, missing )


# The service already dropped the stored rows. These cards are still on screen.
func _on_results_cleared() -> void:
	_live = null
	_active = null
	_running = null
	_latest = null
	_editor_run.clear()
	_host_run.clear()
	_host_done.clear()
	for child:Node in list.get_children():
		list.remove_child( child )
		child.queue_free()

#endregion Service events

#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

## Connect Help, Clear, and Options before the first result arrives.
func _ready() -> void:
	# Before the toggled signals, so restoring a check does not write it back.
	_apply_checks()
	var opts:TR_Opts = TR_Opts.shared()
	if opts != null:
		_connect( opts.changed, _apply_checks, "opts" )

	var help_btn:Button = $Tools/Help
	_connect( help_btn.pressed, _on_help_pressed, "Help" )

	var clear_btn:Button = $Tools/ClearResults
	_connect( clear_btn.pressed, _on_clear_pressed, "Clear" )

	var options_btn:Button = $Tools/Options
	_connect( options_btn.pressed, _on_options_pressed, "Options" )

	if _autoscroll != null:
		_connect( _autoscroll.toggled, _on_autoscroll_toggled, "Autoscroll" )

	if _autoinspect != null:
		_connect( _autoinspect.toggled, _on_autoinspect_toggled, "Autoinspect" )

	var bar:VScrollBar = scroll_container.get_v_scroll_bar()
	_connect( bar.value_changed, _on_user_scroll, "scroll" )


## The header is wider than a narrow pane. The split can move, and the pane clips.
func _get_minimum_size() -> Vector2:
	var height:float = 0.0
	var gap:float = float( get_theme_constant( &"separation" ) )
	var seen:int = 0
	for child:Node in get_children():
		if not child is Control:
			continue
		var control:Control = child
		if not control.visible:
			continue
		if seen > 0:
			height += gap
		height += control.get_combined_minimum_size().y
		seen += 1
	return Vector2( 0, height )


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## The dock passes the shared service once this panel is ready.
func bind_service( svc:Service ) -> void:
	if is_instance_valid( _service ):
		_disconnect( _service.test_started, _on_test_started )
		_disconnect( _service.test_recorded, _on_test_recorded )
		_disconnect( _service.test_finished, _on_test_finished )
		_disconnect( _service.host_started, _on_host_started )
		_disconnect( _service.host_row, _on_host_row )
		_disconnect( _service.host_line, _on_host_line )
		_disconnect( _service.host_batch, _on_host_batch )
		_disconnect( _service.results_cleared, _on_results_cleared )

	_service = svc
	if not is_instance_valid( svc ):
		return

	_connect( svc.test_started, _on_test_started, "test_started" )
	# EditorScript runs the body on this stack. The card updates after that body returns.
	_connect( svc.test_recorded, _on_test_recorded, "test_recorded", CONNECT_DEFERRED )
	_connect( svc.test_finished, _on_test_finished, "test_finished" )
	_connect( svc.host_started, _on_host_started, "host_started" )
	_connect( svc.host_row, _on_host_row, "host_row" )
	_connect( svc.host_line, _on_host_line, "host_line" )
	_connect( svc.host_batch, _on_host_batch, "host_batch" )
	_connect( svc.results_cleared, _on_results_cleared, "results_cleared" )


## The list from the last session.
## A list that already has cards, or a run that is open, stays as it is.
func restore_shown() -> void:
	if list.get_child_count() > 0:
		return

	if is_instance_valid( _service ) and _service.selection_active():
		return

	for item:Variant in Service.shown_runs():
		if not item is Dictionary:
			continue

		var packed:Dictionary = item
		var path:String = str( packed.get( &"path", "" ) )
		var row_v:Variant = packed.get( &"row", null )
		if path == "" or not row_v is TR_Result:
			continue

		var row:TR_Result = row_v
		var launch:int = row.launch
		var card:InfoBox = _case_card( path )
		var run:InfoBox.Run = card.add_run( launch )
		_finish_host_run( run, row )
		result_shown.emit( path, launch, row )

	_paint_cards()


## Blue cards follow these file paths. An empty list leaves every card unselected.
func mirror_marks( paths:PackedStringArray ) -> void:
	_marked = paths
	_paint_cards()


## Make the newest card for [param path] active and turn autoscroll off.
func focus_path( path:String ) -> void:
	_pause_autoscroll()
	var card:InfoBox = _newest( path )
	if card == null:
		return

	_set_active( card )


## While a run holds the marks, card clicks do not change the tree.
func hold_marks( held:bool ) -> void:
	_hold_marks = held


## Open the latest run of [param kind_id] on [param path].
func open_run( path:String, kind_id:int ) -> void:
	var card:InfoBox = _newest( path )
	if card == null:
		return

	card.open_latest( kind_id )


#region Cards - Build a result card and bring it into view.
#MARK: Cards
func                        __Cards__________________              ()->void:pass
# │  ___             _
# │ / __|__ _ _ _ __| |___
# │| (__/ _` | '_/ _` (_-<
# │ \___\__,_|_| \__,_/__/
# ╰────────────────────────

## A card with a title, already in the list.
func create_info( title:String ) -> InfoBox:
	var info_box:InfoBox = INFO_BOX.instantiate()
	list.add_child( info_box )
	info_box.show()
	if not info_box.is_node_ready():
		await info_box.ready

	info_box.set_title( title )
	_adopt( info_box )
	return info_box


## One card for a play or headless case. A failure log is the reason. A pass log follows the service level.
func card_for_case( kind_id:int, row:TR_Result ) -> void:
	var card:InfoBox = _case_card( row.path )
	var run:InfoBox.Run = card.add_run( kind_id )
	_finish_host_run( run, row )
	_note_latest( card )


# The case card for [param path]. The first call builds it.
func _case_card( path:String ) -> InfoBox:
	var case_title:String = ""
	var case_description:String = ""
	var opened:Variant = _open_case( path )
	if opened is TR_Case:
		var body:TR_Case = opened
		case_title = body._title().strip_edges()
		case_description = body._description().strip_edges()

	return _ensure_case( path, _card_name( path, case_title ), case_description )


# Fill the run [signal Service.host_started] opened. A later batch must not add a second one.
func _apply_host_row( kind_id:int, row:TR_Result ) -> void:
	if row.path != "" and _host_done.has( row.path ):
		return

	row.show()
	var stored:Variant = _host_run.get( row.path, null )
	if stored is InfoBox.Run:
		var run:InfoBox.Run = stored
		_finish_host_run( run, row )
		var _removed:bool = _host_run.erase( row.path )
		if row.path != "":
			_host_done[ row.path ] = true
		_note_latest( _newest( row.path ) )
		return

	card_for_case( kind_id, row )
	if row.path != "":
		_host_done[ row.path ] = true


# The status word and the report. The streamed log stays. Running paint comes off this run.
func _finish_host_run( run:InfoBox.Run, row:TR_Result ) -> void:
	var logged:String = "\n".join( TR_Result.plain( row.output ) )
	var word:String = TR_Result.label( row.status, row.runcode, logged, row.phase_name() )
	run.take( row )
	run.keep_log( row.output )
	run.seal( word )
	run.set_running( false )
	if _running == run:
		_running = null


# Open the report when Autoinspect is on. The report exists either way, so lines have somewhere to land.
func _show_report( card:InfoBox, run:InfoBox.Run ) -> void:
	var report:RunReport = card.open_report( run )
	if _autoinspect == null or not _autoinspect.button_pressed or not Engine.is_editor_hint():
		return

	EditorInterface.inspect_object( report, "", true )


## The case card for [param path]. The first call builds it. A later run reuses it.
func _ensure_case( path:String, title:String, description:String ) -> InfoBox:
	var existing:InfoBox = _newest( path )
	if existing != null:
		return existing

	var card:InfoBox = INFO_BOX.instantiate()
	# The scene root is saved full-rect. The list keeps the card as tall as its content.
	card.set_anchors_preset( Control.PRESET_TOP_LEFT )
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	list.add_child( card )
	card.show()
	# The list is already in the tree, so add_child runs _ready before it returns.
	card.set_title( title )
	card.set_script_path( path )
	card.set_description( description )
	_adopt( card )
	return card


# A new run is the latest result. Autoscroll is the only reason to follow it.
func _note_latest( run:Control ) -> void:
	_latest = run
	_paint_cards()
	if _autoscroll != null and _autoscroll.button_pressed:
		_reveal_card( run )


# The active card is the one the user clicked. The list scrolls to it.
func _set_active( card:InfoBox ) -> void:
	_active = card
	_paint_cards()
	_reveal_card( card )


# The running paint tracks the run in progress. It does not take the active case.
func _set_running( run:InfoBox.Run ) -> void:
	if _running != null and _running != run:
		_running.set_running( false )
	_running = run
	if run != null:
		run.set_running( true )





func _pause_autoscroll() -> void:
	if _autoscroll != null and _autoscroll.button_pressed:
		_autoscroll.button_pressed = false


func _adopt( card:InfoBox ) -> void:
	if card.has_meta( &"adopted" ):
		return

	card.set_meta( &"adopted", true )
	_connect( card.chosen, _on_card_chosen.bind( card ), "card click" )
	_connect( card.kind_run, _on_kind_run, "kind run" )
	_connect( card.run_cancel, _on_run_cancel, "run cancel" )
	_connect( card.removed, _on_card_removed.bind( card ), "card remove" )
	_paint_cards()


func _paint_cards() -> void:
	for child:Node in list.get_children():
		if not child is InfoBox:
			continue

		var card:InfoBox = child
		var path:String = card.script_path()
		var selected:bool = path != "" and path in _marked
		card.set_view( selected, card == _active )


# The last card built for this path. Earlier runs of the same case stay in the list.
func _newest( path:String ) -> InfoBox:
	var found:InfoBox = null
	for child:Node in list.get_children():
		if not child is InfoBox:
			continue

		var card:InfoBox = child
		if card.script_path() == path:
			found = card

	return found


# Later cards sit below the fold. The scroll waits until the card has a height.
func _reveal_card( card:Control ) -> void:
	# Later cards sit below the fold. Scroll next frame, after the log has a height.
	var tree:SceneTree = get_tree()
	if tree == null:
		return

	var follow:Callable = _scroll_card.bind( card )
	_connect( tree.process_frame, follow, "process_frame", CONNECT_ONE_SHOT )


# process_frame is the first moment the card has a height.
func _scroll_card( box:Control ) -> void:
	if not is_instance_valid( box ):
		return

	_scroll_lock = true
	scroll_container.ensure_control_visible( box )
	_scroll_lock = false


# [method TR_Case._title] when it is set. Otherwise the script path without [code]res://[/code] or the extension.
func _card_name( script_path:String, title:String ) -> String:
	if title != "":
		return title

	var base:String = script_path.get_basename()
	if base.begins_with( "res://" ):
		return base.substr( "res://".length() )

	return base


# A case instance for the card. Null when the path is not a case.
func _open_case( script_path:String ) -> Variant:
	var loaded:Resource = load( script_path )
	if not loaded is GDScript:
		return null

	var scr:GDScript = loaded
	if not scr.can_instantiate():
		return null

	var made:Variant = scr.new()
	if made is TR_Case or made is TR_Strategy:
		return made

	return null

#endregion Cards

#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

# The panel checks follow the options resource. A change that started here is left alone.
func _apply_checks() -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return

	if _autoscroll != null and _autoscroll.button_pressed != opts.autoscroll:
		_autoscroll.set_pressed_no_signal( opts.autoscroll )
		if opts.autoscroll and is_instance_valid( _latest ):
			_reveal_card( _latest )

	if _autoinspect != null and _autoinspect.button_pressed != opts.inspector:
		_autoinspect.set_pressed_no_signal( opts.inspector )
		if opts.inspector and Engine.is_editor_hint():
			var run:InfoBox.Run = _live if _live != null else _running
			if run != null and run.report != null:
				EditorInterface.inspect_object( run.report, "", true )


# A scroll that clears Autoscroll, and either toggle, land here.
func _keep_checks() -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return

	if _autoscroll != null and opts.autoscroll != _autoscroll.button_pressed:
		opts.autoscroll = _autoscroll.button_pressed

	if _autoinspect != null and opts.inspector != _autoinspect.button_pressed:
		opts.inspector = _autoinspect.button_pressed


# Connect once. A second ready must not stack the same callback.
func _connect( sig:Signal, method:Callable, what:String, flags:int = 0 ) -> void:
	if sig.is_connected( method ):
		return

	var err:int = sig.connect( method, flags )
	if err != OK:
		push_error( "results_panel: %s connect failed (%s)" % [ what, error_string( err ) ] )


# A missing callback must not be disconnected. Godot reports that as an error.
func _disconnect( sig:Signal, method:Callable ) -> void:
	if sig.is_connected( method ):
		sig.disconnect( method )


#region Help - The help file, with headings and code spans marked.
#MARK: Help
func                        __Help___________________              ()->void:pass
# │ _  _     _
# │| || |___| |_ __
# │| __ / -_) | '_ \
# │|_||_\___|_| .__/
# ╰───────────|_|────

# The help page is a file, not a string in this script.
func _load_help() -> String:
	var body:String = FileAccess.get_file_as_string( HELP_PATH )
	if FileAccess.get_open_error() != OK:
		return "The help file failed to load."

	return body


# Headings and `code` spans. The rest of the line stays as written.
func _help_bbcode( md:String ) -> String:
	var out:String = ""
	var started:bool = false
	for raw:String in md.split( "\n" ):
		if started:
			out += "\n"
		started = true
		var line:String = raw.strip_edges()
		if line.is_empty():
			continue

		if line.begins_with( "## " ):
			out += "[font_size=18][b]%s[/b][/font_size]" % _md_inline( line.substr( 3 ) )
			continue

		if line.begins_with( "# " ):
			out += "[font_size=22][b]%s[/b][/font_size]" % _md_inline( line.substr( 2 ) )
			continue

		out += _md_inline( line )
	return out


# Backticks in the help file are code spans. The rest of the line stays as written.
func _md_inline( line:String ) -> String:
	var parts:PackedStringArray = line.split( "`" )
	var out:String = ""
	for i:int in parts.size():
		if i % 2 == 1:
			out += "[code]%s[/code]" % parts[i]
		else:
			out += parts[i]
	return out

#endregion Help
