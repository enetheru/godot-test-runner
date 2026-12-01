@tool
extends VBoxContainer

# Test Runner
# TODO - make the script names clickable to load them up in the editor.



# Scripts
const CaseSession = preload("uid://blrcpfnrs606p")
const StrategySession = preload("uid://yfn2jm4gvf36")

const InfoBox = preload( "uid://gli414sa5hot" )
const TestRows = preload( "uid://dk7mtestrows1" )
const Log = preload( "uid://br7jtx5cntuan" )
const CaseMenu = preload( "uid://bmxtuig6f1i7d" )
const Service = preload( "uid://dmaf85hvsuhon" )
const TestTree = preload( "uid://dvvnrjmjouxec" )
const CaseInspector = preload( "case_inspector.gd" )

# Classes
const TestDef = TestRows.TestDef
const TestResult = TestRows.TestResult
const Status = CaseSession.Status


# Scenes
const INFO_BOX = preload( "uid://dt0eqt7nuorql" )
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
@onready var _list_filter: LineEdit = $TestOutput/TestList/FilterRow/Filter
@onready var _tests_tree: TestTree = $TestOutput/TestList/TestsTree
@onready var _info_items: VBoxContainer = $TestOutput/InfoList/ScrollContainer/InfoItems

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

# Rows from the last discovery.
var _test_list:Array[TestDef]

# A dock walk.

# File rows captured when Run As opened. EditorScript walks this list.
var _pending_rows:Array[TreeItem] = []

# Walks inside process_selection. The menu counter can hit zero early.
var _walks: int = 0

# Cancel for a dock walk. The case menu keeps its own halt flag.
var _halt_walk: bool = false

# Command runs one host column at a time and stops on the first miss.
var _break_on_fail: bool = false
var _column_kind_id: int = -1
var _column_fail: String = ""
var _column_lines: Array = []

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
		# The command flag is cleared here. The walk may still be leaving.
		_release_run()
		_apply_run_button()
		return

	# Outside the editor the run menu is hidden, so the rows run here.
	if not Engine.is_editor_hint():
		await process_selection()
		return

	var files := _selection_files()
	if files.is_empty():
		return

	var kinds:Array[CaseSession.Launch] = _checked_run_ids()
	if kinds.is_empty():
		return

	_pending_rows = files
	for kind_id:CaseSession.Launch in kinds:
		if _halt_walk or CaseMenu.halt_set:
			break
		if await _launch_kind( kind_id, files ):
			break


func _on_set_changed( _active: bool ) -> void:
	_apply_run_button()



func _on_reload_pressed() -> void:
	if is_instance_valid( _service ):
		_service.reload()
	regenerate_tree()
	# TODO, reload tests should have some effect on the results list


func _on_filter_text_changed( new_text:String ) -> void:
	_tests_tree.apply_filter( new_text, _checked_run_ids() )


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
	regenerate_tree()


func _on_clear_results_pressed() -> void:
	clear_results_ui()


func _on_case_popup_hide() -> void:
	if is_instance_valid( _case_popup ):
		_case_popup.queue_free()
	_case_popup = null


#region TestTree
#MARK: TestTree
func                        __TestTree_______________              ()->void:pass
# │ _____       _  _____
# │|_   _|__ __| ||_   _| _ ___ ___
# │  | |/ -_|_-<  _|| || '_/ -_) -_)
# │  |_|\___/__/\__||_||_| \___\___|
# ╰──────────────────────────────────

## One file, one run kind. EditorScript walks the row. The other kinds launch.
func _on_run_requested( item:TreeItem, kind_id:int ) -> void:
	if _walks > 0 or CaseMenu.set_count > 0:
		return

	if not _tests_tree.is_file_item( item ):
		return

	var files:Array[TreeItem] = [item]
	_launch_kind.call_deferred( kind_id, files )


func _on_file_picked( item:TreeItem ) -> void:
	var metadata:Variant = item.get_metadata( 0 )
	if not metadata:
		return

	var test_def:TestDef = metadata
	var file_path:String = _tests_tree.row_path( item )
	if Engine.is_editor_hint():
		EditorInterface.get_file_system_dock().navigate_to_path( file_path )
		var loaded:Resource = load( file_path )
		if loaded is GDScript:
			var viewer := CaseInspector.new()
			if viewer.can_show( loaded ):
				# Keeps the script editor from taking the main screen.
				EditorInterface.inspect_object( loaded, "", true )
	var item_results:TestResult = test_def.results.get( item )
	if item_results and item_results.latest:
		item_results.latest.call_deferred( "grab_focus" )


func _on_context_menu_requested( item:TreeItem, at:Vector2 ) -> void:
	if not Engine.is_editor_hint():
		return

	if not is_instance_valid( item ):
		return

	var files:Array[TreeItem] = _tests_tree.files_under( item )
	if files.is_empty():
		return

	_pending_rows = files
	# EditorScript runs these rows. Play and Headless still use the case paths.
	if not _show_run_menu( _tests_tree.case_paths_of( files ), at, true ):
		return


func _on_tree_folded( paths:PackedStringArray ) -> void:
	_store_flag( &"tree_folded", paths )

#endregion TestTree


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

	if not _tests_tree.run_requested.is_connected( _on_run_requested ):
		@warning_ignore( "return_value_discarded" )
		_tests_tree.run_requested.connect( _on_run_requested )
	if not _tests_tree.context_menu_requested.is_connected( _on_context_menu_requested ):
		@warning_ignore( "return_value_discarded" )
		_tests_tree.context_menu_requested.connect( _on_context_menu_requested )
	if not _tests_tree.file_picked.is_connected( _on_file_picked ):
		@warning_ignore( "return_value_discarded" )
		_tests_tree.file_picked.connect( _on_file_picked )
	if not _tests_tree.fold_changed.is_connected( _on_tree_folded ):
		@warning_ignore( "return_value_discarded" )
		_tests_tree.fold_changed.connect( _on_tree_folded )
	if not _split.drag_started.is_connected( _on_split_drag_started ):
		@warning_ignore( "return_value_discarded" )
		_split.drag_started.connect( _on_split_drag_started )
	if not _split.drag_ended.is_connected( _on_split_drag_ended ):
		@warning_ignore( "return_value_discarded" )
		_split.drag_ended.connect( _on_split_drag_ended )

	_restore_split.call_deferred()
	_bind_selection_label()
	# The plugin scanned before this dock entered the tree.
	regenerate_tree()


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


## Log level from TESTS_SET. Writes [member opts] and ProjectSettings.
func set_lvl( level:int ) -> void:
	_store_flag( &"lvl", level )


func collect_tests() -> Array[TestDef]:
	var tests:Array[TestDef] = []
	var cases_branch:TestDef = _cases_branch()
	if cases_branch != null:
		tests.append( cases_branch )
	return tests


## Run every case on one host, then the next host.
## Cases that can share a process stay in one launch. [code]OWN_PROCESS[/code] stays alone.
## Stops when a result is not a pass. [param on_done] receives the text.
## Each launch uses the same card path as the Run button.
func run_play_set(
			paths:PackedStringArray,
			kind_ids:Array,
			on_done:Callable ) -> void:
	var lines:Array = []
	_tests_tree.drop_kind_cache()
	if _walks > 0 or CaseMenu.set_count > 0:
		_finish_play( on_done, "ERROR: test runner is already running" )
		return
	var items:Array[TreeItem] = []
	for path:String in paths:
		var item:TreeItem = _file_for_path( path )
		if item == null:
			lines.append( "ERROR: no tree row for %s" % path )
			_finish_play( on_done, "\n".join( lines ) )
			return
		items.append( item )
	_break_on_fail = true
	for kind_v:Variant in kind_ids:
		var kind_id:int = kind_v
		var files:Array[TreeItem] = []
		for item:TreeItem in items:
			if _tests_tree.kind_allows( kind_id, item ):
				files.append( item )
		if files.is_empty():
			continue
		_column_kind_id = kind_id
		_column_fail = ""
		_column_lines = PackedStringArray()
		var stopped:bool = await _launch_kind( kind_id, files )
		for line:String in _column_lines:
			lines.append( line )
		if not _column_fail.is_empty():
			lines.append( _column_fail )
			_break_on_fail = false
			_finish_play( on_done, "ERROR: TESTS_RUN play stopped\n" + "\n".join( lines ) )
			return
		if stopped:
			_break_on_fail = false
			_release_run()
			_finish_play( on_done, "ERROR: TESTS_RUN play cancelled" )
			return
	_break_on_fail = false
	var done:String = "OK: TESTS_RUN play complete"
	if lines.size() > 0:
		done = "OK: TESTS_RUN play complete\n" + "\n".join( lines )
	_finish_play( on_done, done )


func regenerate_tree() -> void:
	_test_list = collect_tests()
	_pending_rows.clear()
	_tests_tree.rebuild( _test_list )
	if opts != null:
		_tests_tree.apply_folded( opts.tree_folded )
	_apply_list_filter()
	_refresh_selection_label()


## Clear InfoBoxes and tree status. The rows, the filter, and which folders are open stay.
func clear_results_ui() -> void:
	if is_instance_valid( _service ):
		_service.clear_results()
	_clear_stored_results( _test_list )
	_tests_tree.clear_marks()

	if _info_items:
		for child in _info_items.get_children():
			_info_items.remove_child( child )
			child.queue_free()



func process_test( file_item:TreeItem ) -> void:
	if not _tests_tree.is_file_item( file_item ):
		return

	if not _tests_tree.kind_allows( CaseSession.Launch.EDITORSCRIPT, file_item ):
		return

	var test_def:TestDef = file_item.get_metadata(0)
	var script_path:String = _tests_tree.row_path( file_item )
	var case_title:String = ""
	var case_description:String = ""
	var opened:Variant = _open_case( script_path )
	if opened is TR_Case:
		var body:TR_Case = opened
		case_title = body._title().strip_edges()
		case_description = body._description().strip_edges()
	elif opened is TR_Strategy:
		var plan:TR_Strategy = opened
		case_title = plan._title().strip_edges()
		case_description = plan._description().strip_edges()

	var info_box:InfoBox = await create_info( _card_name( script_path, case_title ) )
	info_box.set_script_path( script_path )
	info_box.set_description( case_description )
	var info_text := ""

	# We're only keeping around one rest result per test.
	var result:TestResult = test_def.results.get_or_add( file_item, TestResult.new() )
	result.latest = info_box
	result.retcode = CaseSession.TEST_FAILED
	result.output = ["Only Just Created"]
	_tests_tree.remember( script_path, CaseSession.Launch.EDITORSCRIPT, TestTree.Mark.RUN )
	_tests_tree.paint_kind( file_item, CaseSession.Launch.EDITORSCRIPT )
	_tests_tree.set_status( file_item, TestTree.Status.INPROGRESS )

	var script:GDScript = load( script_path )
	if script == null or not script.can_instantiate():
		result.output = ["Cannot instantiate '%s'" % script_path ]
	elif CaseSession.is_case_path( script_path ):
		await _run_loaded( script, result, info_box.hook_slot() )
	elif StrategySession.is_strategy_path( script_path ):
		await _run_loaded( script, result )
		info_text = "Empty" if result.output.is_empty() else _join_lines( result.output )
	else:
		result.output = ["Not a case: %s" % script_path ]

	if Log.allows( _test_lvl, Log.Level.INFO ) \
	or result.retcode == CaseSession.TEST_FAILED:
		info_text = "Empty" if result.output.is_empty() \
			else _join_lines( result.output )

	_finish_editor( file_item, script_path, result, info_box, info_text )


func process_selection() -> void:
	await _walk_rows( _selection_files() )


func create_info( title:String ) -> InfoBox:
	var info_box:InfoBox = INFO_BOX.instantiate()
	_info_items.add_child(info_box)
	info_box.show()
	if not info_box.is_node_ready(): await info_box.ready

	info_box.set_title( title )
	_reveal_card( info_box )
	return info_box


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass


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



func _reveal_card( card:Node ) -> void:
	# Later cards sit below the fold. Scroll next frame, after the log has a height.
	var box:Control = card as Control
	if box == null or not is_instance_valid( box ):
		return

	var tree:SceneTree = get_tree()
	if tree == null:
		return

	var follow:Callable = _scroll_card.bind( box )
	if tree.process_frame.is_connected( follow ):
		return

	var err:int = tree.process_frame.connect( follow, CONNECT_ONE_SHOT as Object.ConnectFlags )
	if err != OK:
		push_error( "main_panel._reveal_card: process_frame failed (%s)" % error_string( err ) )



func _scroll_card( box:Control ) -> void:
	if not is_instance_valid( box ):
		return

	var scroll:ScrollContainer = _info_items.get_parent() as ScrollContainer
	if scroll == null:
		return

	scroll.ensure_control_visible( box )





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
	# One frame so Cancel paints before the first script, and a click can land.
	var scene_tree:SceneTree = get_tree()
	if scene_tree != null:
		await scene_tree.process_frame # FIXME, this is a code smell.

	var stopped := false
	for file_item:TreeItem in rows:
		if _halt_walk or CaseMenu.halt_set:
			stopped = true
			break

		if not is_instance_valid( file_item ):
			continue

		# The menu counter can drop after one script. This walk is still open.
		_apply_run_button()

		await process_test( file_item )
		if _break_on_fail and _column_missed( _tests_tree.row_path( file_item ) ):
			stopped = true
			break

	_walks = maxi( _walks - 1, 0 )
	if _walks == 0:
		_halt_walk = false

	CaseMenu.end_set()
	_apply_run_button()
	return stopped


func _selection_files() -> Array[TreeItem]:
	return _tests_tree.selected_files()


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


func _on_run_kind_index_pressed( index:int ) -> void:
	var popup := _run_kind.get_popup()
	popup.toggle_item_checked( index )

	_refresh_run_kind_title()
	_apply_list_filter()
	_apply_run_button()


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


func _join_lines( rows:Array ) -> String:
	var parts:Array[String] = []
	for row:Variant in rows:
		parts.append( str( row ) )

	return "\n".join( PackedStringArray( parts ) )


## Editor host while this dock is in the editor. Play host while a game is running.
## A card slot marks a case. A strategy has no slot, and keeps its full output.
func _run_loaded( script:GDScript, result:TestResult, slot:Control = null ) -> void:
	_apply_opts()
	var host:CaseSession.Host = CaseSession.Host.EDITOR if Engine.is_editor_hint() else CaseSession.Host.PLAY
	var ran:TR_Result
	if slot != null:
		ran = await CaseSession.run_editor( script, get_tree(), host, script.resource_path, slot )
	else:
		ran = await StrategySession.run_editor( script, get_tree(), host, script.resource_path )
	_store_editor_run( script.resource_path, ran )
	# The command reads the same report file the play hosts write.
	CaseSession.report( ran )
	result.retcode = ran.runcode
	result.status = ran.status
	result.output = []
	if slot != null and ran.runcode != CaseSession.TEST_OK:
		result.output.append( _failure_text( ran ) )
		return
	for row:String in ran.output:
		result.output.append( row )








func _apply_list_filter() -> void:
	var pattern := ""
	if _list_filter != null:
		pattern = _list_filter.text
	_tests_tree.apply_filter( pattern, _checked_run_ids() )


func _bind_selection_label() -> void:
	if not is_instance_valid( _tests_tree ):
		return

	if not _tests_tree.multi_selected.is_connected( _on_tree_selection ):
		var multi_err:int = _tests_tree.multi_selected.connect( _on_tree_selection )
		if multi_err != OK:
			push_error( "main_panel._bind_selection_label: multi_selected failed (%s)" % error_string( multi_err ) )
	if not _tests_tree.cell_selected.is_connected( _on_tree_selection ):
		var cell_err:int = _tests_tree.cell_selected.connect( _on_tree_selection )
		if cell_err != OK:
			push_error( "main_panel._bind_selection_label: cell_selected failed (%s)" % error_string( cell_err ) )
	if not _tests_tree.nothing_selected.is_connected( _on_tree_selection ):
		var none_err:int = _tests_tree.nothing_selected.connect( _on_tree_selection )
		if none_err != OK:
			push_error( "main_panel._bind_selection_label: nothing_selected failed (%s)" % error_string( none_err ) )

	_refresh_selection_label()


func _on_tree_selection( _item:Variant = null, _column:int = 0, _selected:bool = false ) -> void:
	_refresh_selection_label()


func _refresh_selection_label() -> void:
	var label:Label = _ensure_selection_label()
	if label == null or not is_instance_valid( _tests_tree ):
		return

	var root:TreeItem = _tests_tree.get_root()
	var picked:Array[TreeItem] = _tests_tree.marked_rows()
	if root == null or picked.is_empty() or root in picked:
		label.text = "All"
		label.tooltip_text = "Every row still on screen."
		return

	var names:Array[String] = []
	for item:TreeItem in picked:
		names.append( item.get_text( 0 ) )

	var title:String = ", ".join( PackedStringArray( names ) )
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





func _on_split_drag_started() -> void:
	_split_moved = true


func _on_split_drag_ended() -> void:
	_store_flag( &"split_offset", _split_px() )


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


## Write one flag on [member opts]. The settings helper stores it.
func _store_flag( prop:StringName, value:Variant ) -> void:
	if opts != null \
	and opts.get( prop ) != value:
		opts.set( prop, value )
	_apply_opts()


# One outer row so every case can run as one strategy.
func _cases_branch() -> TestDef:
	var scan:Array = _case_scan()
	if scan.is_empty():
		return null

	var branch:TestDef = TestDef.new()
	branch.name = "All Test Cases"

	if scan.size() == 1:
		var only:Dictionary = scan[ 0 ]
		_fill_case_root( branch, only )
	else:
		for entry:Dictionary in scan:
			var child:TestDef = TestDef.new()
			child.name = str( entry.label )
			_fill_case_root( child, entry )

			if child.test_scripts.is_empty() \
			and child.children.is_empty():
				continue

			branch.children.append( child )

	if branch.test_scripts.is_empty() \
	and branch.children.is_empty():
		return null

	return branch


# The dock holds the service. A second panel finds the same node.
func _case_scan() -> Array:
	var svc:Service = _service
	if not is_instance_valid( svc ):
		var found:Node = Service.editor_service()
		if found is Service:
			svc = found

	if not is_instance_valid( svc ):
		var none:Array = []
		return none

	return svc.case_scan


# Copies one cached root. The service already walked this folder.
func _fill_case_root( def:TestDef, entry:Dictionary ) -> void:
	def.folder_path = str( entry.root )
	def.test_scripts = entry.files
	for node_v:Variant in entry.tree:
		if not ( node_v is Dictionary ):
			continue

		var node:Dictionary = node_v
		var child:TestDef = _prune_case_def( _test_def_from_node( node ) )
		if child != null:
			def.children.append( child )


func _prune_case_def( def:TestDef ) -> TestDef:
	var kept:Array = []
	for child_v:Variant in def.children:
		if child_v is TestDef:
			var child:TestDef = child_v
			var pruned:TestDef = _prune_case_def( child )
			if pruned != null:
				kept.append( pruned )

	def.children = kept
	if def.test_scripts.is_empty() and def.children.is_empty():
		return null

	return def


func _test_def_from_node( node:Dictionary ) -> TestDef:
	var def:TestDef = TestDef.new()
	def.name = str( node.name )
	def.folder_path = str( node.folder_path )
	def.test_scripts = node.test_scripts
	for child_v:Variant in node.children:
		if child_v is Dictionary:
			var child:Dictionary = child_v
			def.children.append( _test_def_from_node( child ) )

	return def


# The command callback is not a coroutine. This is the hand-back.
func _release_run() -> void:
	if is_instance_valid( _service ):
		_service.is_running = false


func _finish_play( on_done:Callable, text:String ) -> void:
	_release_run()
	if on_done.is_valid():
		on_done.call( text )


# Record passes up to the first miss. A miss stops the next batch.
func _column_missed( path:String ) -> bool:
	return _column_record( _column_kind_id, path, _report_row( path ) )


func _watch_column( kind_id:int, paths:PackedStringArray, rows:Array[TR_Result] ) -> void:
	var by_path:Dictionary = {}
	for row:TR_Result in rows:
		if row.path != "":
			by_path[row.path] = row
	for path:String in paths:
		var row:TR_Result = null
		if by_path.has( path ):
			row = by_path[path]
		if _column_record( kind_id, path, row ):
			CaseMenu.halt_set = true
			_halt_walk = true
			return


func _column_record( kind_id:int, path:String, row:TR_Result ) -> bool:
	var kind_name:String = _play_kind_name( kind_id )
	var passed:bool = row != null \
			and row.status == Status.PASS \
			and row.runcode == CaseSession.TEST_OK
	if not passed:
		_column_fail = "FAIL %s %s" % [ kind_name, _play_failure( row ) ]
		return true
	_column_lines.append( "PASS %s %s" % [ kind_name, path ] )
	return false


func _file_for_path( script_path:String ) -> TreeItem:
	var root:TreeItem = _tests_tree.get_root()
	if root == null:
		return null
	for item:TreeItem in _tests_tree.files_under( root ):
		if _tests_tree.row_path( item ) == script_path:
			return item
	return null


func _report_row( script_path:String ) -> TR_Result:
	var found:TR_Result = null
	for row:TR_Result in CaseSession.load_report():
		if row.path == script_path:
			found = row
	return found


func _play_failure( row:TR_Result ) -> String:
	if row == null:
		return "no result"
	var text:String = row.line()
	if row.output.is_empty():
		return text
	return text + "\n" + "\n".join( row.output )


func _play_kind_name( kind_id:int ) -> String:
	match kind_id:
		CaseSession.Launch.EDITORSCRIPT:
			return "EditorScript"
		CaseSession.Launch.PLAY_EDITOR:
			return "Play Editor"
		CaseSession.Launch.PLAY_DEBUG:
			return "template_debug"
		CaseSession.Launch.PLAY_RELEASE:
			return "template_release"
		CaseSession.Launch.HEADLESS:
			return "headless"
		_:
			return str( kind_id )


# Play and headless stop on the menu flag. Run sets that flag.
func _case_halt() -> bool:
	return CaseMenu.halt_set


## True when Cancel stopped this kind. Every id starts in [method Service.launch].
func _launch_kind( kind_id:CaseSession.Launch, files:Array[TreeItem] ) -> bool:
	if not is_instance_valid( _service ):
		push_error( "main_panel._launch_kind: TestRunnerService is missing" )
		return false

	if kind_id == CaseSession.Launch.EDITORSCRIPT:
		_pending_rows = files
		return await _service.launch( kind_id, PackedStringArray(), Callable(), _run_rows_as_editor, _case_halt )

	var paths:PackedStringArray = _tests_tree.paths_for_kind( kind_id, files )
	if paths.is_empty():
		return false

	_walks += 1
	_apply_run_button()
	for path:String in paths:
		_tests_tree.remember( path, kind_id, TestTree.Mark.RUN )
		_tests_tree.repaint_path( path )

	var stopped:bool = await _service.launch( kind_id, paths, _apply_report, Callable(), _case_halt )
	_walks = maxi( _walks - 1, 0 )
	if _walks == 0:
		_halt_walk = false
		if CaseMenu.set_count == 0:
			CaseMenu.halt_set = false

	_apply_run_button()
	return stopped


func _apply_report( kind_id:int, paths:PackedStringArray ) -> void:
	var rows:Array[TR_Result] = []
	var seen:Dictionary = {}
	for row:TR_Result in CaseSession.load_report():
		if row.path == "":
			continue

		rows.append( row )
		row.show()
		await _card_for_case( kind_id, row )
		seen[row.path] = true

	for path:String in paths:
		if seen.has( path ):
			continue

		var missing := TR_Result.new()
		missing.path = path
		missing.status = Status.FAIL
		missing.runcode = CaseSession.TEST_FAILED
		missing.reason = "No result."
		missing.output.append( missing.reason )
		rows.append( missing )
		missing.show()
		await _card_for_case( kind_id, missing )
	if _break_on_fail:
		_watch_column( kind_id, paths, rows )


## One card for a play or headless case. A failure log is the reason. A pass log follows the editor level rule.
func _card_for_case( kind_id:int, row:TR_Result ) -> void:
	var path:String = row.path
	var passed:bool = row.status == Status.PASS
	var mark:TestTree.Mark = TestTree.Mark.OK if passed else TestTree.Mark.FAIL
	_tests_tree.remember( path, kind_id, mark )
	_tests_tree.repaint_path( path )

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

	var item:TreeItem = null
	var root:TreeItem = _tests_tree.get_root()
	if root != null:
		for file_item:TreeItem in _tests_tree.files_under( root ):
			if _tests_tree.row_path( file_item ) == path:
				item = file_item
				break

	var header:String = "%s  %s" % [ kind_name, _card_name( path, case_title ) ]
	var info_box:InfoBox = await create_info( header )
	info_box.set_script_path( path )
	info_box.set_description( case_description )
	var word:String = "OK" if passed else "FAILED"
	var info_text:String = ""
	if not passed:
		info_text = _failure_text( row )
	elif Log.allows( _test_lvl, Log.Level.INFO ):
		info_text = "\n".join( PackedStringArray( row.output ) )
	info_box.set_content( word, info_text )
	_reveal_card( info_box )

	if item == null:
		return

	var test_def:TestDef = item.get_metadata( 0 )
	var result:TestResult = test_def.results.get_or_add( item, TestResult.new() )
	result.latest = info_box
	result.retcode = row.runcode
	result.status = row.status
	result.output = []
	if info_text != "":
		result.output.append( info_text )


## [method TR_Case._title] when it is set. Otherwise the script path without [code]res://[/code] or the extension.
func _card_name( script_path:String, title:String ) -> String:
	if title != "":
		return title

	var base:String = script_path.get_basename()
	if base.begins_with( "res://" ):
		return base.substr( "res://".length() )

	return base


## A case instance for the card. Null when the path is not a case.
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


## Log lines, otherwise the refused reason, otherwise the status label.
func _failure_text( row:TR_Result ) -> String:
	if not row.output.is_empty():
		return "\n".join( PackedStringArray( row.output ) )

	if row.reason != "":
		return row.reason

	return TR_Result.word( row.status )


func _finish_editor(
			item:TreeItem,
			path:String,
			result:TestResult,
			info_box:InfoBox,
			info_text:String ) -> void:
	var mark := TestTree.Mark.FAIL
	var status := TestTree.Status.FAILED
	if result.retcode != CaseSession.TEST_FAILED:
		if "warn" in info_text.to_lower():
			mark = TestTree.Mark.WARN
			status = TestTree.Status.WARNING
		else:
			mark = TestTree.Mark.OK
			status = TestTree.Status.OK

	var label := _tests_tree.status_text( status )
	if result.status == Status.TIMEOUT:
		label = TR_Result.word( result.status )

	_tests_tree.remember( path, CaseSession.Launch.EDITORSCRIPT, mark )
	_tests_tree.paint_kind( item, CaseSession.Launch.EDITORSCRIPT )
	_tests_tree.set_status( item, status )
	if info_box != null:
		info_box.set_content( label, info_text )
		_reveal_card( info_box )
