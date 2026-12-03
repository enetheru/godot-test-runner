@tool
extends VBoxContainer

# Test Runner
# TODO - make the script names clickable to load them up in the editor.

const Log = preload( "uid://br7jtx5cntuan" )

# Scripts
const Service = preload( "uid://dmaf85hvsuhon" )
const CaseSession = preload("uid://blrcpfnrs606p")
const StrategySession = preload("uid://yfn2jm4gvf36")
const TestRows = preload( "uid://dk7mtestrows1" )


const CaseMenu = preload( "uid://bmxtuig6f1i7d" )
const CaseInspector = preload( "case_inspector.gd" )

const TreePanel = preload("uid://dofeuh6tpv4h8")
const TestTree = preload( "uid://dvvnrjmjouxec" )

const ResultsPanel = preload("uid://5asj1u6v5r8k")
const ResultsCard = preload( "uid://gli414sa5hot" )


# Classes
const TestDef = TestRows.TestDef
const TestResult = TestRows.TestResult
const Status = CaseSession.Status


# Scenes
const HELP_PATH:String = "res://addons/enetheru.test-runner/ui/help.md"

# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# The plugin assigns this before the dock enters the tree.

## ProjectSettings mirror.
var opts:TR_Opts

# Scene nodes. Assigned when the dock is ready.

# Top row, left. Reload is connected in the scene.
@onready var _run_btn: Button = $Buttons/Left/Run
@onready var _run_kind: MenuButton = $Buttons/Left/RunKind
@onready var _selection_label: Label = $Buttons/Selection

# Help popup.
@onready var _help_popup: PopupPanel = $PopupPanel
@onready var _help_text: RichTextLabel = $PopupPanel/HelpText

# List filter, the tree, and the info cards.
@onready var _split: HSplitContainer = $TestOutput
@onready var _tree_panel:TreePanel = $TestOutput/TreePanel
@onready var _results_panel:ResultsPanel = $TestOutput/ResultsPanel

# True after the user moves the split. The exit path writes that offset.
var _split_moved:bool = false

# _ready copies opts onto these, and keeps the Run icon for the cancel swap.

# Icon swapped onto the Run button while a walk can be cancelled.
var _play_icon: Texture2D

# Folders of TR_Case scripts.
var _case_paths:PackedStringArray = PackedStringArray([TR_Opts.DEFAULT_CASES_DIR])

# Inclusive log ceiling for the next run.
var _test_lvl:int = Log.Level.DEFAULT

# The plugin assigns this before the dock enters the tree.
var _service:Service = null

# Built on demand after the dock is ready.

# Same Run TR_Case With menu as the FileSystem dock. Built on the first right-click.
var _run_menu: CaseMenu

# Popup from the last right-click. Replaced on the next one.
var _case_popup: PopupMenu

# A dock walk.

# File rows captured when Run As opened. EditorScript walks this list.
var _pending_rows:Array[TreeItem] = []

# Walks inside process_selection. The menu counter can hit zero early.
var _walks: int = 0

# Cancel for a dock walk. The case menu keeps its own halt flag.
var _halt_walk: bool = false

# Command runs one host column at a time and stops on the first miss.
#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

func _on_run_pressed() -> void:
	if _walks > 0 or CaseMenu.set_count > 0:
		var stopping: bool = ( _walks > 0 and _halt_walk ) or CaseMenu.halt_set
		if stopping:
			return
		if _walks > 0:
			_halt_walk = true
			CaseMenu.halt_set = true
		if CaseMenu.set_count > 0:
			CaseMenu.halt_set = true
		# The open case may be waiting out its own timer. Leave that case now.
		CaseSession.stop_live()
		if is_instance_valid( _service ):
			_service.halt()
		# The command flag is cleared here. The walk may still be leaving.
		_release_run()
		_apply_run_button()
		return

	await _tree_panel.launch( _checked_run_ids(), _should_halt )


func _on_set_changed( _active: bool ) -> void:
	_apply_run_button()


func _on_reload_pressed() -> void:
	if is_instance_valid( _service ):
		_service.reload()
	_tree_panel.regenerate_tree()
	# TODO, reload tests should have some effect on the results list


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


func _on_options_pressed() -> void:
	if not Engine.is_editor_hint():
		return

	var target:Resource = opts if opts != null else TR_Opts.shared()
	EditorInterface.inspect_object( target )


func _on_opts_changed() -> void:
	var prev_cases:PackedStringArray = _case_paths
	_apply_opts()
	if not is_node_ready():
		return

	if prev_cases == _case_paths:
		return

	if is_instance_valid( _service ):
		_service.reload()
	_tree_panel.regenerate_tree()


func _on_clear_results_pressed() -> void:
	clear_results_ui()


func _on_case_popup_hide() -> void:
	if is_instance_valid( _case_popup ):
		_case_popup.queue_free()
	_case_popup = null


func _on_run_kind_index_pressed( index:int ) -> void:
	var popup := _run_kind.get_popup()
	popup.toggle_item_checked( index )

	_refresh_run_kind_title()
	_tree_panel.set_run_kinds( _checked_run_ids() )
	_apply_run_button()


#region Split Events
#MARK: Split Events
func                        __Split_Events___________              ()->void:pass
# │ ___      _ _ _     ___             _
# │/ __|_ __| (_) |_  | __|_ _____ _ _| |_ ___
# │\__ \ '_ \ | |  _| | _|\ V / -_) ' \  _(_-<
# │|___/ .__/_|_|\__| |___|\_/\___|_||_\__/__/
# ╰────|_|─────────────────────────────────────

func _on_split_drag_started() -> void:
	_split_moved = true


func _on_split_drag_ended() -> void:
	_store_flag( &"split_offset", _split_px() )

#endregion Split Events


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _ready() -> void:
	if opts != null \
	and not opts.changed.is_connected( _on_opts_changed ):
		@warning_ignore( "return_value_discarded" )
		opts.changed.connect( _on_opts_changed )

	_apply_opts()

	_play_icon = _run_btn.icon
	CaseMenu.set_changed = _on_set_changed
	_on_set_changed( CaseMenu.set_count > 0 )

	_build_run_kinds()


	if not _split.drag_started.is_connected( _on_split_drag_started ):
		@warning_ignore( "return_value_discarded" )
		_split.drag_started.connect( _on_split_drag_started )
	if not _split.drag_ended.is_connected( _on_split_drag_ended ):
		@warning_ignore( "return_value_discarded" )
		_split.drag_ended.connect( _on_split_drag_ended )

	_restore_split.call_deferred()
	_bind_selection_label()
	_bind_panels()
	if not _tree_panel.walk_started.is_connected( _on_selection_started ):
		var walk_err:int = _tree_panel.walk_started.connect( _on_selection_started )
		if walk_err != OK:
			push_error( "main_panel: walk_started connect failed (%s)" % error_string( walk_err ) )
	if not _tree_panel.walk_finished.is_connected( _on_selection_finished ):
		var done_err:int = _tree_panel.walk_finished.connect( _on_selection_finished )
		if done_err != OK:
			push_error( "main_panel: walk_finished connect failed (%s)" % error_string( done_err ) )
	# The plugin scanned before this dock entered the tree.
	_tree_panel.regenerate_tree()


func _exit_tree() -> void:
	if _split_moved and is_instance_valid( _split ):
		_store_flag( &"split_offset", _split_px() )

	if opts != null \
	and opts.changed.is_connected( _on_opts_changed ):
		opts.changed.disconnect( _on_opts_changed )

	if CaseMenu.set_changed == _on_set_changed:
		CaseMenu.set_changed = Callable()

	if is_instance_valid( _run_kind ) \
	and _run_kind.get_popup().index_pressed.is_connected( _on_run_kind_index_pressed ):
		_run_kind.get_popup().index_pressed.disconnect( _on_run_kind_index_pressed )


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

func bind_service( svc:Service ) -> void:
	_service = svc
	_apply_opts()
	if is_node_ready():
		_bind_panels()


func _bind_panels() -> void:
	if not is_instance_valid( _service ):
		return

	_tree_panel.bind_service( _service )
	_results_panel.bind_service( _service )
	if not _service.selection_started.is_connected( _on_selection_started ):
		var started:int = _service.selection_started.connect( _on_selection_started )
		if started != OK:
			push_error( "main_panel: selection_started connect failed (%s)" % error_string( started ) )
	if not _service.selection_finished.is_connected( _on_selection_finished ):
		var finished:int = _service.selection_finished.connect( _on_selection_finished )
		if finished != OK:
			push_error( "main_panel: selection_finished connect failed (%s)" % error_string( finished ) )


func _on_selection_started() -> void:
	_walks += 1
	CaseMenu.begin_set()
	_apply_run_button()


func _on_selection_finished( _stopped:bool ) -> void:
	_walks = maxi( _walks - 1, 0 )
	if _walks == 0:
		_halt_walk = false
	CaseMenu.end_set()
	_apply_run_button()


## Log level from TESTS_SET. Writes [member opts] and ProjectSettings.
func set_lvl( level:int ) -> void:
	_store_flag( &"lvl", level )


## Clear ResultsCards and tree status. The rows, the filter, and which folders are open stay.
func clear_results_ui() -> void:
	if is_instance_valid( _service ):
		_service.clear_results()
	_clear_stored_results( _tree_panel._test_list )
	_tree_panel.clear_marks()

	if _results_panel:
		for child in _results_panel.get_children():
			_results_panel.remove_child( child )
			child.queue_free()


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

## EditorScript starter for [method Service.launch]. The rows were stored on the panel.
func _run_rows_as_editor( _paths:PackedStringArray ) -> bool:
	var rows:Array[TreeItem] = []
	rows.assign( _pending_rows )
	return await _walk_rows( rows )


## True when Cancel stopped this walk. Later checked runs stay unstarted.
func _walk_rows( rows:Array[TreeItem] ) -> bool:
	_walks += 1
	CaseMenu.begin_set()
	_apply_run_button()

	var stopped := false
	for file_item:TreeItem in rows:
		if _halt_walk or CaseMenu.halt_set:
			stopped = true
			break

		if not is_instance_valid( file_item ):
			continue

		# The menu counter can drop after one script. This walk is still open.
		_apply_run_button()

		if is_instance_valid( _service ):
			await _service.process_test( _tree_panel.row_path( file_item ) )
		if _tree_panel._break_on_fail and _tree_panel._column_missed( _tree_panel.row_path( file_item ) ):
			stopped = true
			break

	_walks = maxi( _walks - 1, 0 )
	if _walks == 0:
		_halt_walk = false

	CaseMenu.end_set()
	_apply_run_button()
	return stopped


func _build_run_kinds() -> void:
	if _run_kind == null:
		return

	if not Engine.is_editor_hint():
		_run_kind.visible = false
		return

	var popup := _run_kind.get_popup()
	popup.clear()
	# The menu draws the mark. It does not change it.
	popup.hide_on_item_selection = false
	popup.hide_on_checkable_item_selection = false
	_add_run_kind( popup, "EditorScript", CaseSession.Launch.EDITORSCRIPT, true )
	_add_run_kind( popup, "Play Editor", CaseSession.Launch.PLAY_EDITOR, false )
	_add_run_kind( popup, "Play template_debug", CaseSession.Launch.PLAY_DEBUG, false )
	_add_run_kind( popup, "Play template_release", CaseSession.Launch.PLAY_RELEASE, false )
	_add_run_kind( popup, "Headless -s", CaseSession.Launch.HEADLESS, false )
	if not popup.index_pressed.is_connected( _on_run_kind_index_pressed ):
		var err:int = popup.index_pressed.connect( _on_run_kind_index_pressed )
		if err != OK:
			push_error( "main_panel._build_run_kinds: connect failed (%s)" % error_string( err ) )

	_refresh_run_kind_title()
	_apply_run_button()


func _add_run_kind( popup:PopupMenu, label:String, id:int, on:bool ) -> void:
	popup.add_item( label, id )
	var index := popup.get_item_index( id )
	popup.set_item_as_checkable( index, true )
	popup.set_item_checked( index, on )


func _refresh_run_kind_title() -> void:
	if _run_kind == null:
		return

	var labels:Array[String] = []
	var popup := _run_kind.get_popup()
	for index:int in popup.item_count:
		if not popup.is_item_checked( index ):
			continue

		labels.append( popup.get_item_text( index ) )

	if labels.is_empty():
		_run_kind.text = "No run"
		return

	if labels.size() == 1:
		_run_kind.text = labels[0]
		return

	_run_kind.text = "%d runs" % labels.size()


func _checked_run_ids() -> Array[CaseSession.Launch]:
	var ids:Array[CaseSession.Launch] = []
	if _run_kind == null or not _run_kind.visible:
		return ids

	var popup := _run_kind.get_popup()
	for index:int in popup.item_count:
		if popup.is_item_checked( index ):
			ids.append( popup.get_item_id( index ) )

	return ids


func _bind_selection_label() -> void:
	if not is_instance_valid( _tree_panel ):
		return

	if not _tree_panel.selection_changed.is_connected( _refresh_selection_label ):
		var err:int = _tree_panel.selection_changed.connect( _refresh_selection_label )
		if err != OK:
			push_error( "main_panel: selection_changed connect failed (%s)" % error_string( err ) )


func _refresh_selection_label( names:PackedStringArray ) -> void:
	var label:Label = _ensure_selection_label()
	if label == null:
		return

	if names.is_empty():
		label.text = "All"
		label.tooltip_text = "Every row still on screen."
		return

	var title:String = ", ".join( names )
	label.text = title
	label.tooltip_text = title


func _ensure_selection_label() -> Label:
	if is_instance_valid( _selection_label ):
		return _selection_label

	var buttons:Node = get_node_or_null( "Buttons" )
	if buttons == null:
		return null

	var found:Node = buttons.get_node_or_null( "Selection" )
	if found is Label:
		var existing:Label = found
		_selection_label = existing
		return existing

	var created := Label.new()
	created.name = "Selection"
	created.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	created.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	created.clip_text = true
	created.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	created.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	created.mouse_filter = Control.MOUSE_FILTER_STOP
	buttons.add_child( created )
	var left:Node = buttons.get_node_or_null( "Left" )
	if left != null:
		buttons.move_child( created, left.get_index() + 1 )

	_selection_label = created
	return created


func _show_run_menu( paths:PackedStringArray, at:Vector2, run_rows:bool = false ) -> bool:
	if not Engine.is_editor_hint():
		return false

	if _run_menu == null:
		_run_menu = CaseMenu.new()
	_run_menu.editor_runner = _run_rows_as_editor if run_rows else Callable()
	if paths.is_empty() and not run_rows:
		return false

	var popup:PopupMenu = _run_menu.make_run_menu( paths, "Run As" )
	if popup == null:
		return false

	# A hide from the menu we are replacing must not free the one just opened.
	var previous:PopupMenu = _case_popup
	_case_popup = null
	if is_instance_valid( previous ):
		if previous.popup_hide.is_connected( _on_case_popup_hide ):
			previous.popup_hide.disconnect( _on_case_popup_hide )
		previous.queue_free()
	_case_popup = popup
	add_child( popup )
	popup.popup( Rect2i( Vector2i( at ), Vector2i.ZERO ) )
	var err:int = popup.popup_hide.connect( _on_case_popup_hide, CONNECT_ONE_SHOT as Object.ConnectFlags )
	if err != OK:
		push_error( "main_panel._show_run_menu: hide connect failed (%s)" % error_string( err ) )
	return true


func _clear_stored_results( defs:Array ) -> void:
	for def_v:Variant in defs:
		if not def_v is TestDef:
			continue

		var test_def:TestDef = def_v
		test_def.results.clear()
		_clear_stored_results( test_def.children )


func _store_editor_run( script_path:String, ran:TR_Result ) -> void:
	if is_instance_valid( _service ):
		_service.store_editor_run( script_path, ran )


## Copy [member opts] onto the service.
func _apply_opts() -> void:
	_case_paths = TR_Opts.cases_roots()
	if opts != null:
		_test_lvl = opts.lvl

	if is_instance_valid( _service ):
		_service.set_lvl( _test_lvl )


func _load_help() -> String:
	var body:String = FileAccess.get_file_as_string( HELP_PATH )
	if FileAccess.get_open_error() != OK:
		return "The help file failed to load."

	return body


## Headings and `code` spans. The rest of the line stays as written.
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


func _md_inline( line:String ) -> String:
	var parts:PackedStringArray = line.split( "`" )
	var out:String = ""
	for i:int in parts.size():
		if i % 2 == 1:
			out += "[code]%s[/code]" % parts[i]
		else:
			out += parts[i]
	return out


## Write one flag on [member opts]. The settings helper stores it.
func _store_flag( prop:StringName, value:Variant ) -> void:
	if opts != null \
	and opts.get( prop ) != value:
		opts.set( prop, value )
	_apply_opts()


# The command callback is not a coroutine. This is the hand-back.
func _release_run() -> void:
	if is_instance_valid( _service ):
		_service.is_running = false


# Play and headless stop on the menu flag. Run sets that flag.
func _should_halt() -> bool:
	return _halt_walk or CaseMenu.halt_set


#region UI
#MARK: UI
func                        __UI_____________________              ()->void:pass
# │ _   _ ___
# │| | | |_ _|
# │| |_| || |
# │ \___/|___|
# ╰────────────

func _apply_run_button() -> void:
	if not is_node_ready():
		return

	var active: bool = _walks > 0 or CaseMenu.set_count > 0
	var cancelling: bool = active and ( ( _walks > 0 and _halt_walk ) or CaseMenu.halt_set )

	if _run_kind != null:
		_run_kind.disabled = active

	if cancelling:
		_run_btn.text = "Cancelling"
		_run_btn.icon = null
		_run_btn.disabled = true
		_run_btn.tooltip_text = "The current script is still finishing."
		return

	if active:
		_run_btn.text = "Cancel"
		_run_btn.icon = null
		_run_btn.disabled = false
		_run_btn.tooltip_text = "After the current script finishes, leave the rest of the set unrun."
		return

	var picking:bool = Engine.is_editor_hint() and _checked_run_ids().is_empty()
	_run_btn.text = "Play"
	_run_btn.icon = _play_icon
	_run_btn.disabled = picking
	_run_btn.tooltip_text = "Check a run in the menu." if picking else "Start the checked runs for the rows on screen."

#endregion UI

#region Split
#MARK: Split
func                        __Split__________________              ()->void:pass
# │ ___      _ _ _
# │/ __|_ __| (_) |_
# │\__ \ '_ \ | |  _|
# │|___/ .__/_|_|\__|
# ╰────|_|────────────

func _split_px() -> int:
	if not is_instance_valid( _split ):
		return 0

	var offsets:PackedInt32Array = _split.split_offsets
	if offsets.is_empty():
		return 0

	return offsets[ 0 ]


func _restore_split() -> void:
	if opts == null or opts.split_offset < 0 or not is_instance_valid( _split ):
		return

	var offsets:PackedInt32Array = _split.split_offsets
	if offsets.is_empty():
		offsets = PackedInt32Array( [ opts.split_offset ] )
	else:
		offsets[ 0 ] = opts.split_offset

	_split.split_offsets = offsets

#endregion Split
