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

# The popup has to take the click. Passthrough was landing every press on the editor.
@onready var _help_popup: PopupPanel = $PopupPanel

# The help file after headings and code spans are marked.
@onready var _help_text: RichTextLabel = $PopupPanel/HelpText

# The dock assigns this in [method bind_service].
var _service:Service = null

# Card for the editor run that [signal Service.test_started] opened.
var _live:InfoBox = null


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
	var card:InfoBox = INFO_BOX.instantiate()
	list.add_child( card )
	card.show()
	card.set_title( _card_name( path, title ) )
	card.set_script_path( path )
	card.set_description( description )
	_reveal_card( card )
	_live = card
	hooks[&"slot"] = card.hook_slot()


# The live card is the one test_started opened. A finish with no card has nothing to fill.
func _on_test_finished( _path:String, row:TR_Result, info_text:String ) -> void:
	if _live == null:
		return

	var label:String = "FAILED"
	if row.runcode != CaseSession.TEST_FAILED:
		if "warn" in info_text.to_lower():
			label = "WARNING"
		else:
			label = "OK"
	if row.status == Status.TIMEOUT:
		label = TR_Result.word( row.status )

	_live.set_content( label, info_text )
	_reveal_card( _live )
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
		missing.runcode = CaseSession.TEST_FAILED
		missing.reason = "No result."
		missing.output.append( missing.reason )
		missing.show()
		await card_for_case( kind_id, missing )


# The service already dropped the stored rows. These cards are still on screen.
func _on_results_cleared() -> void:
	_live = null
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
	if not clear_btn.pressed.is_connected( _on_clear_pressed ):
		var clear_err:int = clear_btn.pressed.connect( _on_clear_pressed )
		if clear_err != OK:
			push_error( "results_panel: Clear connect failed (%s)" % error_string( clear_err ) )

	var help_btn:Button = $Tools/Help
	if not help_btn.pressed.is_connected( _on_help_pressed ):
		var help_err:int = help_btn.pressed.connect( _on_help_pressed )
		if help_err != OK:
			push_error( "results_panel: Help connect failed (%s)" % error_string( help_err ) )


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## The dock passes the shared service once this panel is ready.
func bind_service( svc:Service ) -> void:
	if is_instance_valid( _service ):
		if _service.test_started.is_connected( _on_test_started ):
			_service.test_started.disconnect( _on_test_started )
		if _service.test_finished.is_connected( _on_test_finished ):
			_service.test_finished.disconnect( _on_test_finished )
		if _service.host_batch.is_connected( _on_host_batch ):
			_service.host_batch.disconnect( _on_host_batch )
		if _service.results_cleared.is_connected( _on_results_cleared ):
			_service.results_cleared.disconnect( _on_results_cleared )

	_service = svc
	if not is_instance_valid( svc ):
		return

	var started:int = svc.test_started.connect( _on_test_started )
	if started != OK:
		push_error( "results_panel: test_started connect failed (%s)" % error_string( started ) )
	var finished:int = svc.test_finished.connect( _on_test_finished )
	if finished != OK:
		push_error( "results_panel: test_finished connect failed (%s)" % error_string( finished ) )
	var batched:int = svc.host_batch.connect( _on_host_batch )
	if batched != OK:
		push_error( "results_panel: host_batch connect failed (%s)" % error_string( batched ) )
	var cleared:int = svc.results_cleared.connect( _on_results_cleared )
	if cleared != OK:
		push_error( "results_panel: results_cleared connect failed (%s)" % error_string( cleared ) )


#region Cards - Build a result card and bring it into view.
#MARK: Cards
func                        __Cards__________________              ()->void:pass
# │  ___             _
# │ / __|__ _ _ _ __| |___
# │| (__/ _` | '_/ _` (_-<
# │ \___\__,_|_| \__,_/__/
# ╰────────────────────────

## A card with a title, already in the list and scrolled into view.
func create_info( title:String ) -> InfoBox:
	var info_box:InfoBox = INFO_BOX.instantiate()
	list.add_child( info_box )
	info_box.show()
	if not info_box.is_node_ready():
		await info_box.ready

	info_box.set_title( title )
	_reveal_card( info_box )
	return info_box


## One card for a play or headless case. A failure log is the reason. A pass log follows the service level.
func card_for_case( kind_id:int, row:TR_Result ) -> void:
	var path:String = row.path
	var passed:bool = row.status == Status.PASS
	var kind_name:String = "Run"
	match kind_id:
		CaseSession.Launch.PLAY_EDITOR:
			kind_name = "Play Editor"
		CaseSession.Launch.PLAY_DEBUG:
			kind_name = "Play template_debug"
		CaseSession.Launch.PLAY_RELEASE:
			kind_name = "Play template_release"
		CaseSession.Launch.HEADLESS:
			kind_name = "Headless -s"

	var case_title:String = ""
	var case_description:String = ""
	var opened:Variant = _open_case( path )
	if opened is TR_Case:
		var body:TR_Case = opened
		case_title = body._title().strip_edges()
		case_description = body._description().strip_edges()

	var header:String = "%s  %s" % [ kind_name, _card_name( path, case_title ) ]
	var info_box:InfoBox = await create_info( header )
	info_box.set_script_path( path )
	info_box.set_description( case_description )
	var word:String = "OK" if passed else "FAILED"
	var info_text:String = ""
	if not passed:
		info_text = _failure_text( row )
	elif Log.allows( _log_lvl(), Log.Level.INFO ):
		info_text = "\n".join( PackedStringArray( row.output ) )
	info_box.set_content( word, info_text )
	_reveal_card( info_box )


# Later cards sit below the fold. The scroll waits until the card has a height.
func _reveal_card( card:Control ) -> void:
	# Later cards sit below the fold. Scroll next frame, after the log has a height.
	var tree:SceneTree = get_tree()
	if tree == null:
		return

	var follow:Callable = _scroll_card.bind( card )
	if tree.process_frame.is_connected( follow ):
		return

	var err:int = tree.process_frame.connect( follow, CONNECT_ONE_SHOT )
	if err != OK:
		push_error( "results_panel._reveal_card: process_frame failed (%s)" % error_string( err ) )


# process_frame is the first moment the card has a height.
func _scroll_card( box:Control ) -> void:
	if not is_instance_valid( box ):
		return

	scroll_container.ensure_control_visible( box )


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

	return TR_Result.word( row.status )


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
