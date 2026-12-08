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

const CaseSession = preload( "uid://blrcpfnrs606p" )
const Log = preload( "uid://br7jtx5cntuan" )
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

# The popup has to take the click. Passthrough was landing every press on the editor.
@onready var _help_popup: PopupPanel = $PopupPanel

# The help file after headings and code spans are marked.
@onready var _help_text: RichTextLabel = $PopupPanel/HelpText

# The dock assigns this in [method bind_service].
var _service:Service = null

# Editor run that [signal Service.test_started] opened. The finish fills this run.
var _live:InfoBox.Run = null

# File paths the tree has marked. Empty paints no cards.
var _marked:PackedStringArray = PackedStringArray()

# Last case card the user clicked. Independent of the tree marks.
var _active:InfoBox = null

# Run whose case is in progress. The progress colour stays on the run.
var _running:InfoBox.Run = null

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


#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

#region Tool events - Clear and Help.
#MARK: Tool events
func                        __Tool_events____________              ()->void:pass
# │ _____         _                   _
# │|_   _|__  ___| |  _____ _____ _ _| |_ ___
# │  | |/ _ \/ _ \ | / -_) V / -_) ' \  _(_-<
# │  |_|\___/\___/_| \___|\_/\___|_||_\__/__/
# ╰───────────────────────────────────────────

# Clear lives on the service. This button only asks.
func _on_clear_pressed() -> void:
	if is_instance_valid( _service ):
		_service.clear_results()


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


# Turning autoscroll on jumps to the newest card. Turning it off leaves the view.
func _on_autoscroll_toggled( on:bool ) -> void:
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


# The header click selects the case and makes this card active.
func _on_card_chosen( additive:bool, card:InfoBox ) -> void:
	_pause_autoscroll()
	_set_active( card )
	if _hold_marks or card.script_path() == "":
		return

	case_picked.emit( card.script_path(), additive )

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
	var card:InfoBox = await _ensure_case( path, _card_name( path, title ), description )
	var run:InfoBox.Run = card.add_run( CaseSession.Launch.EDITORSCRIPT )
	run.set_content( "Running", "" )
	_set_running( run )
	_note_latest( card )
	_live = run
	hooks[&"slot"] = run.hook_slot()


# The live card is the one test_started opened. A finish with no card has nothing to fill.
func _on_test_finished( _path:String, row:TR_Result, info_text:String ) -> void:
	if _live == null:
		return

	var label:String = TR_Result.label( row.status, row.runcode, info_text, row.phase_name() )
	_live.set_content( label, info_text )
	_live.take( row )
	_set_running( null )
	_note_latest( _latest )
	_live = null


# Play and headless finish a host at once. A path the report missed still gets a card.
func _on_host_batch( kind_id:int, paths:PackedStringArray ) -> void:
	var seen:Dictionary = {}
	for row:TR_Result in CaseSession.load_report():
		if row.path == "":
			continue
		row.show()
		await card_for_case( kind_id, row )
		seen[row.path] = true

	for path:String in paths:
		if seen.has( path ):
			continue
		var missing:TR_Result = TR_Result.new()
		missing.path = path
		missing.status = Status.FAIL
		missing.runcode = FAILED
		missing.reason = "No result."
		missing.output.append( missing.reason )
		missing.show()
		await card_for_case( kind_id, missing )


# The service already dropped the stored rows. These cards are still on screen.
func _on_results_cleared() -> void:
	_live = null
	_active = null
	_running = null
	_latest = null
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

## Connect Clear and Help before the first result arrives.
func _ready() -> void:
	var clear_btn:Button = $Tools/ClearResults
	_connect( clear_btn.pressed, _on_clear_pressed, "Clear" )

	var help_btn:Button = $Tools/Help
	_connect( help_btn.pressed, _on_help_pressed, "Help" )

	if _autoscroll != null:
		_connect( _autoscroll.toggled, _on_autoscroll_toggled, "Autoscroll" )

	var bar:VScrollBar = scroll_container.get_v_scroll_bar()
	_connect( bar.value_changed, _on_user_scroll, "scroll" )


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
		_disconnect( _service.test_finished, _on_test_finished )
		_disconnect( _service.host_batch, _on_host_batch )
		_disconnect( _service.results_cleared, _on_results_cleared )

	_service = svc
	if not is_instance_valid( svc ):
		return

	_connect( svc.test_started, _on_test_started, "test_started" )
	_connect( svc.test_finished, _on_test_finished, "test_finished" )
	_connect( svc.host_batch, _on_host_batch, "host_batch" )
	_connect( svc.results_cleared, _on_results_cleared, "results_cleared" )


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
	var path:String = row.path
	var case_title:String = ""
	var case_description:String = ""
	var opened:Variant = _open_case( path )
	if opened is TR_Case:
		var body:TR_Case = opened
		case_title = body._title().strip_edges()
		case_description = body._description().strip_edges()

	var card:InfoBox = await _ensure_case( path, _card_name( path, case_title ), case_description )
	var run:InfoBox.Run = card.add_run( kind_id )
	var logged:String = "\n".join( PackedStringArray( row.output ) )
	var word:String = TR_Result.label( row.status, row.runcode, logged, row.phase_name() )
	var info_text:String = ""
	if word != "OK" and word != "WARNING":
		info_text = _failure_text( row )
	elif Log.allows( _log_lvl(), Log.Level.INFO ):
		info_text = logged
	run.set_content( word, info_text )
	run.take( row )
	_note_latest( card )


## The case card for [param path]. The first call builds it. A later run reuses it.
func _ensure_case( path:String, title:String, description:String ) -> InfoBox:
	var existing:InfoBox = _newest( path )
	if existing != null:
		return existing

	var card:InfoBox = INFO_BOX.instantiate()
	list.add_child( card )
	card.show()
	if not card.is_node_ready():
		await card.ready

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


# Log lines, otherwise the refused reason, otherwise the status label.
func _failure_text( row:TR_Result ) -> String:
	if not row.output.is_empty():
		return "\n".join( PackedStringArray( row.output ) )

	if row.reason != "":
		return row.reason

	return TR_Result.label( row.status, row.runcode, "", row.phase_name() )


# The service carries the editor log ceiling.
func _log_lvl() -> int:
	if is_instance_valid( _service ):
		return _service.lvl

	return Log.Level.DEFAULT

#endregion Cards

#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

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
