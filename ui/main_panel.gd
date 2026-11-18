@tool
extends VBoxContainer

# Test Runner
# TODO - make the script names clickable to load them up in the editor.



# Scripts
const InfoBox = preload( "uid://gli414sa5hot" )
const TestScan = preload( "uid://dk7mscanwalk1" )
const TestRows = preload( "uid://dk7mtestrows1" )
const Log = preload( "uid://br7jtx5cntuan" )
const CaseMenu = preload( "uid://bmxtuig6f1i7d" )
const TestTree = preload( "uid://dvvnrjmjouxec" )
const CaseInspector = preload( "case_inspector.gd" )

# Classes
const TestDef = TestRows.TestDef
const TestResult = TestRows.TestResult
const Status = TR_CaseSession.Status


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

# Top row, right. Clear and Help are connected in the scene.
@onready var _stats_counter: RichTextLabel = $Buttons/Right/StatsCounter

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

# Junction and symlink cycle guard. Not a UI depth limit.
var _max_scan_depth:int = TestScan.DEFAULT_MAX_SCAN_DEPTH

# Inclusive log ceiling for the next run.
var _test_lvl:int = Log.Level.DEFAULT

# bind_service assigns this after _ready.
var _service:Node = null

# Built on demand after the dock is ready.

# Same Run TR_Case With menu as the FileSystem dock. Built on the first right-click.
var _run_menu: CaseMenu

# Popup from the last right-click. Replaced on the next one.
var _case_popup: PopupMenu

# Rows from the last discovery.
var _test_list:Array[TestDef]

# True while the tree is being rebuilt.
var _already_updating:bool = false

# A dock walk.

# File rows captured when Run As opened. EditorScript walks this list.
var _pending_rows:Array[TreeItem] = []

# Walks inside process_selection. The menu counter can hit zero early.
var _walks: int = 0

# Cancel for a dock walk. The case menu keeps its own halt flag.
var _halt_walk: bool = false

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
		if CaseMenu.set_count > 0:
			CaseMenu.halt_set = true
		_apply_run_button()
		return

	# Outside the editor the run menu is hidden, so the rows run here.
	if not Engine.is_editor_hint():
		await process_selection()
		return

	var files := _selection_files()
	if files.is_empty():
		return

	var kinds:Array[int] = _checked_run_ids()
	if kinds.is_empty():
		return

	_pending_rows = files
	for kind_id:int in kinds:
		if _halt_walk or CaseMenu.halt_set:
			break
		if await _launch_kind( kind_id, files ):
			break


func _on_set_changed( _active: bool ) -> void:
	_apply_run_button()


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


func _on_reload_pressed() -> void:
	if is_instance_valid( _service ) and _service.has_method( &"reload" ):
		_service.call( &"reload" )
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

	if is_instance_valid( _service ) and _service.has_method( &"reload" ):
		_service.call( &"reload" )
	regenerate_tree()


func _on_clear_results_pressed() -> void:
	clear_results_ui()


func _on_run_requested( item:TreeItem, kind_id:int ) -> void:
	await _run_kind_on_row( item, kind_id )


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


func _popup_case_menu( item:TreeItem, at:Vector2 ) -> void:
	if not Engine.is_editor_hint():
		return

	if not is_instance_valid( item ):
		return

	var files := _tests_tree.files_under( item )
	if files.is_empty():
		return

	_pending_rows = files
	# EditorScript runs these rows. Play and Headless still use the case paths.
	if not _show_run_menu( _tests_tree.case_paths_of( files ), at, true ):
		return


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


func _on_case_popup_hide() -> void:
	if is_instance_valid( _case_popup ):
		_case_popup.queue_free()
	_case_popup = null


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
	if not _tests_tree.context_menu_requested.is_connected( _popup_case_menu ):
		@warning_ignore( "return_value_discarded" )
		_tests_tree.context_menu_requested.connect( _popup_case_menu )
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
	_on_reload_pressed()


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

func bind_service( svc:Node ) -> void:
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



func update_stats() -> void:
	if _already_updating: return
	_already_updating = true
	_stats_counter.clear()
	var groups:int = 0
	var results:int = 0
	var failures:int = 0
	var successes:int = 0
	var stack:Array = _test_list.duplicate()
	while not stack.is_empty():
		var test_def:TestDef = stack.pop_back()
		groups += 1
		for child_v:Variant in test_def.children:
			if child_v is TestDef:
				var child_def:TestDef = child_v
				stack.append( child_def )

	if _info_items:
		for child:Node in _info_items.get_children():
			results += 1
			var word:String = str( child.get_meta( &"run_status", "" ) )
			if word == "OK":
				successes += 1
			elif word == "FAILED":
				failures += 1

	var plain := _stats_counter.get_theme_color( &"plain" )
	var bad := _stats_counter.get_theme_color( &"failure" )
	var good := _stats_counter.get_theme_color( &"pass" )
	_add_count( groups, "folder", "folders", plain, false )
	_add_count( results, "result", "results", plain, true )
	_add_count( failures, "failure", "failures", bad, true )
	_add_count( successes, "pass", "passes", good, true )
	_already_updating = false


## One count, in [param tint]. A separator stays in the label's own font color.
func _add_count( count:int, one:String, many:String, tint:Color, separator:bool ) -> void:
	if separator:
		_stats_counter.add_text( ", " )
	var word := one if count == 1 else many
	_stats_counter.push_color( tint )
	_stats_counter.add_text( "%d %s" % [count, word] )
	_stats_counter.pop()


func create_info( title:String ) -> InfoBox:
	var info_box:InfoBox = INFO_BOX.instantiate()
	_info_items.add_child(info_box)
	info_box.show()
	if not info_box.is_node_ready(): await info_box.ready

	info_box.set_title( title )
	return info_box


## EditorScript starter for [method CaseMenu.launch]. The rows were stored on the panel.
func _run_rows_as_editor( _paths:PackedStringArray ) -> bool:
	var rows:Array[TreeItem] = []
	rows.assign( _pending_rows )
	return await _walk_rows( rows )


func process_selection() -> void:
	await _walk_rows( _selection_files() )


## True when Cancel stopped this walk. Later checked runs stay unstarted.
func _walk_rows( rows:Array[TreeItem] ) -> bool:
	_walks += 1
	CaseMenu.begin_set()
	_apply_run_button()
	# One frame so Cancel paints before the first script, and a click can land.
	var scene_tree:SceneTree = get_tree()
	if scene_tree != null:
		await scene_tree.process_frame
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
	_add_run_kind( popup, "EditorScript", TR_CaseSession.Launch.EDITORSCRIPT, true )
	_add_run_kind( popup, "Play Editor", TR_CaseSession.Launch.PLAY_EDITOR, false )
	_add_run_kind( popup, "Play template_debug", TR_CaseSession.Launch.PLAY_DEBUG, false )
	_add_run_kind( popup, "Play template_release", TR_CaseSession.Launch.PLAY_RELEASE, false )
	_add_run_kind( popup, "Headless -s", TR_CaseSession.Launch.HEADLESS, false )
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

	var labels := PackedStringArray()
	var popup := _run_kind.get_popup()
	for index:int in popup.item_count:
		if not popup.is_item_checked( index ):
			continue

		if labels.append( popup.get_item_text( index ) ):
			push_error( "main_panel._refresh_run_kind_title: append failed" )
			break

	if labels.is_empty():
		_run_kind.text = "No run"
		return

	if labels.size() == 1:
		_run_kind.text = labels[0]
		return

	_run_kind.text = "%d runs" % labels.size()


func _checked_run_ids() -> Array[int]:
	var ids:Array[int] = []
	if _run_kind == null or not _run_kind.visible:
		return ids

	var popup := _run_kind.get_popup()
	for index:int in popup.item_count:
		if popup.is_item_checked( index ):
			ids.append( popup.get_item_id( index ) )

	return ids


func process_test( file_item:TreeItem ) -> void:
	if not _tests_tree.is_file_item( file_item ):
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
	elif opened is TR_StrategyScript:
		var plan:TR_StrategyScript = opened
		case_title = plan._title().strip_edges()
		case_description = plan._description().strip_edges()

	var info_box:InfoBox = await create_info( _card_name( script_path, case_title ) )
	info_box.set_script_path( script_path )
	info_box.set_description( case_description )
	var info_text := ""

	# We're only keeping around one rest result per test.
	var result:TestResult = test_def.results.get_or_add( file_item, TestResult.new() )
	result.latest = info_box
	result.retcode = TR_CaseSession.TEST_FAILED
	result.output = ["Only Just Created"]
	_tests_tree.remember( script_path, TR_CaseSession.Launch.EDITORSCRIPT, TestTree.Mark.RUN )
	_tests_tree.paint_kind( file_item, TR_CaseSession.Launch.EDITORSCRIPT )
	_tests_tree.set_status( file_item, TestTree.Status.INPROGRESS )

	var script:GDScript = load( script_path )
	if script == null or not script.can_instantiate():
		result.output = ["Cannot instantiate '%s'" % script_path ]
	elif TR_CaseSession.is_case_path( script_path ):
		await run_case( script, result, info_box )
	elif TR_StrategySession.is_strategy_path( script_path ):
		await run_strategy( script, result )
		info_text = "Empty" if result.output.is_empty() else _join_lines( result.output )
	else:
		result.output = ["Not a case: %s" % script_path ]

	if Log.allows( _test_lvl, Log.Level.INFO ) \
	or result.retcode == TR_CaseSession.TEST_FAILED:
		info_text = "Empty" if result.output.is_empty() \
			else _join_lines( result.output )

	_finish_editor( file_item, script_path, result, info_box, info_text )


func _join_lines( rows:Array ) -> String:
	var parts:PackedStringArray = PackedStringArray()
	for row:Variant in rows:
		if parts.append( str( row ) ):
			push_error( "main_panel._join_lines: append failed" )
			break

	return "\n".join( parts )


## Editor host while this dock is in the editor. Play host while a game is running.
func run_case( script:GDScript, result:TestResult, info_box:InfoBox ) -> void:
	_apply_opts()
	var host:TR_CaseSession.Host = TR_CaseSession.Host.EDITOR if Engine.is_editor_hint() else TR_CaseSession.Host.PLAY
	var ran:Dictionary = await TR_CaseSession.run_editor( script, get_tree(), host, "", info_box.hook_slot() )
	_store_editor_run( script.resource_path, ran )
	result.retcode = ran.get( &"retcode", TR_CaseSession.TEST_FAILED )
	result.status = ran.get( &"status", Status.FAIL )

	var lines:PackedStringArray = PackedStringArray()
	var raw:Variant = ran.get( &"output", [] )
	if raw is Array:
		var rows:Array = raw
		for row:Variant in rows:
			if lines.append( str( row ) ):
				push_error( "main_panel.run_case: append failed" )
				break

	result.output = []
	if result.retcode == TR_CaseSession.TEST_OK:
		for row:String in lines:
			result.output.append( row )
	else:
		result.output.append( _failure_reason( lines ) )


func run_strategy( script:GDScript, result:TestResult ) -> void:
	_apply_opts()
	var host:TR_CaseSession.Host = TR_CaseSession.Host.EDITOR if Engine.is_editor_hint() else TR_CaseSession.Host.PLAY
	var ran:Dictionary = await TR_StrategySession.run_editor( script, get_tree(), host, script.resource_path )
	_store_editor_run( script.resource_path, ran )
	var code_v:Variant = ran.get( &"retcode", TR_CaseSession.TEST_FAILED )
	result.retcode = code_v if code_v is int else TR_CaseSession.TEST_FAILED
	result.status = ran.get( &"status", Status.FAIL )
	var lines:Array[String] = []
	var raw:Variant = ran.get( &"output", [] )
	if raw is Array:
		var rows:Array = raw
		for row:Variant in rows:
			lines.append( str( row ) )

	result.output = lines


## Clear InfoBoxes and tree status. The rows, the filter, and which folders are open stay.
func clear_results_ui() -> void:
	if is_instance_valid( _service ) and _service.has_method( &"clear_results" ):
		_service.call( &"clear_results" )
	_clear_stored_results( _test_list )
	_tests_tree.clear_marks()

	if _info_items:
		for child in _info_items.get_children():
			_info_items.remove_child( child )
			child.queue_free()
	update_stats()


func regenerate_tree() -> void:
	_test_list = collect_tests()
	_pending_rows.clear()
	_tests_tree.rebuild( _test_list )
	if opts != null:
		_tests_tree.apply_folded( opts.tree_folded )
	update_stats()
	_apply_list_filter()


func _apply_list_filter() -> void:
	var pattern := ""
	if _list_filter != null:
		pattern = _list_filter.text
	_tests_tree.apply_filter( pattern, _checked_run_ids() )


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _clear_stored_results( defs:Array ) -> void:
	for def_v:Variant in defs:
		if not def_v is TestDef:
			continue

		var test_def:TestDef = def_v
		test_def.results.clear()
		_clear_stored_results( test_def.children )


func _store_editor_run( script_path:String, ran:Dictionary ) -> void:
	if not is_instance_valid( _service ) \
	or not _service.has_method( &"store_editor_run" ):
		return

	_service.call( &"store_editor_run", script_path, ran )


## Copy [member opts] onto the service.
func _apply_opts() -> void:
	_case_paths = TR_Opts.cases_roots()
	if opts != null:
		_test_lvl = opts.lvl

	if is_instance_valid( _service ) \
	and _service.has_method( &"set_lvl" ):
		_service.call( &"set_lvl", _test_lvl )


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


func _on_tree_folded( paths:PackedStringArray ) -> void:
	_store_flag( &"tree_folded", paths )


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


func _cases_branch() -> TestDef:
	var roots:PackedStringArray = _case_paths
	if roots.is_empty():
		roots = TR_Opts.cases_roots()
		_case_paths = roots

	var branch:TestDef = TestDef.new()
	branch.name = "Cases"
	if roots.size() == 1:
		_fill_case_root( branch, roots[0] )
	else:
		for root:String in roots:
			var child:TestDef = TestDef.new()
			child.name = TR_Opts.case_leaf( root, roots )
			_fill_case_root( child, root )

			if child.test_scripts.is_empty() and child.children.is_empty():
				continue

			branch.children.append( child )

	if branch.test_scripts.is_empty() and branch.children.is_empty():
		return null
	return branch


func _fill_case_root( def:TestDef, root:String ) -> void:
	def.folder_path = root
	def.test_scripts = TR_StrategySession.row_files( root )
	var tree:Array[Dictionary] = TestScan.collect_test_tree(
			root, _max_scan_depth, _gd_file_filter )

	for node:Dictionary in tree:
		var child:TestDef = _prune_case_def( _test_def_from_node( node ) )
		if child != null:
			def.children.append( child )


func _prune_case_def( def:TestDef ) -> TestDef:
	def.test_scripts = TR_StrategySession.row_files( def.folder_path )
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


func _gd_file_filter( filename:String ) -> bool:
	return filename.ends_with( ".gd" )


func _test_def_from_node( node:Dictionary ) -> TestDef:
	var def:TestDef = TestDef.new()
	def.name = str( node.get( "name", "" ) )
	def.folder_path = str( node.get( "folder_path", "" ) )
	def.test_scripts = node.get( "test_scripts", [] )
	for child_v:Variant in node.get( "children", [] ):
		if child_v is Dictionary:
			var child:Dictionary = child_v
			def.children.append( _test_def_from_node( child ) )

	return def


## One file, one run kind. EditorScript walks the row. The other kinds launch.
func _run_kind_on_row( item:TreeItem, kind_id:int ) -> void:
	if not _tests_tree.is_file_item( item ):
		return

	if _walks > 0 or CaseMenu.set_count > 0:
		return

	var files:Array[TreeItem] = [item]
	await _launch_kind( kind_id, files )


## True when Cancel stopped this kind. Every id starts in [method CaseMenu.launch].
func _launch_kind( kind_id:int, files:Array[TreeItem] ) -> bool:
	if _run_menu == null:
		_run_menu = CaseMenu.new()
	if kind_id == TR_CaseSession.Launch.EDITORSCRIPT:
		_pending_rows = files
		_run_menu.editor_runner = _run_rows_as_editor
		return await _run_menu.launch( kind_id, PackedStringArray() )

	var paths:PackedStringArray = _tests_tree.paths_for_kind( kind_id, files )
	if paths.is_empty():
		return false

	_walks += 1
	_apply_run_button()
	var play_each:bool = kind_id == TR_CaseSession.Launch.PLAY_EDITOR \
			or kind_id == TR_CaseSession.Launch.PLAY_DEBUG \
			or kind_id == TR_CaseSession.Launch.PLAY_RELEASE

	var stopped:bool = false
	if play_each:
		# One game at a time. The next case waits until this game has quit.
		for path:String in paths:
			if _halt_walk or CaseMenu.halt_set:
				stopped = true
				break

			var one:PackedStringArray = PackedStringArray()
			if one.append( path ):
				push_error( "main_panel._launch_kind: append failed" )
				break

			for file_item:TreeItem in files:
				if not is_instance_valid( file_item ):
					continue

				if _tests_tree.row_path( file_item ) != path:
					continue

				_tests_tree.remember( path, kind_id, TestTree.Mark.RUN )
				_tests_tree.paint_kind( file_item, kind_id )
			var launched:bool = await _run_menu.launch( kind_id, one )
			if launched:
				stopped = true

			if kind_id == TR_CaseSession.Launch.PLAY_EDITOR:
				await _wait_for_play()

			await _apply_report( kind_id, one )
	else:
		for file_item:TreeItem in files:
			if is_instance_valid( file_item ) and _tests_tree.kind_allows( kind_id, file_item ):
				_tests_tree.remember( _tests_tree.row_path( file_item ), kind_id, TestTree.Mark.RUN )
				_tests_tree.paint_kind( file_item, kind_id )
		var launched:bool = await _run_menu.launch( kind_id, paths )
		await _apply_report( kind_id, paths )
		stopped = launched or _halt_walk

	_walks = maxi( _walks - 1, 0 )
	if _walks == 0:
		_halt_walk = false

	_apply_run_button()
	return stopped


func _wait_for_play() -> void:
	var scene_tree:SceneTree = get_tree()
	if scene_tree == null:
		return

	var deadline:int = Time.get_ticks_msec() + 8000
	while not EditorInterface.is_playing_scene() and Time.get_ticks_msec() < deadline:
		await scene_tree.process_frame

	while EditorInterface.is_playing_scene():
		if _halt_walk:
			EditorInterface.stop_playing_scene()
		await scene_tree.process_frame


func _apply_report( kind_id:int, paths:PackedStringArray ) -> void:
	var seen:Dictionary = {}
	var text:String = FileAccess.get_file_as_string( TR_CaseSession.report_file() )
	var current_path:String = ""
	var current_status:Status = Status.UNKNOWN
	var current_lines:PackedStringArray = PackedStringArray()
	for raw:String in text.split( "\n" ):
		var line:String = raw.strip_edges()
		if line.begins_with( "case status=" ):
			if current_path != "":
				await _card_for_case( kind_id, current_path, current_status, current_lines )
				seen[current_path] = true

			current_status = Status.UNKNOWN
			current_path = ""
			current_lines = PackedStringArray()
			# status can be two words. path is the rest of the line, spaces included.
			var status_at:int = line.find( "status=" )
			var runcode_at:int = line.find( " runcode=" )
			if status_at >= 0 and runcode_at > status_at:
				var status_string:String = line.substr( status_at + 7, runcode_at - status_at - 7 )
				current_status = Status.get(status_string.to_upper())
			var path_at:int = line.find( " path=" )

			if path_at >= 0:
				current_path = line.substr( path_at + 6 )
			if current_lines.append( line ):
				push_error( "main_panel._apply_report: append failed" )
			continue

		if current_path == "" or line == "":
			continue

		if current_lines.append( line ):
			push_error( "main_panel._apply_report: append failed" )

	if current_path != "":
		await _card_for_case( kind_id, current_path, current_status, current_lines )
		seen[current_path] = true

	for path:String in paths:
		if seen.has( path ):
			continue

		var missing:PackedStringArray = PackedStringArray()
		if missing.append( "No case line." ):
			push_error( "main_panel._apply_report: append failed" )
		await _card_for_case( kind_id, path, Status.FAIL, missing )
	update_stats()


## One card for a play or headless case. A failure log is the reason. A pass log follows the editor level rule.
func _card_for_case(
			kind_id:int,
			path:String,
			status:Status,
			lines:PackedStringArray ) -> void:
	var passed:bool = status == Status.PASS
	var mark:TestTree.Mark = TestTree.Mark.OK if passed else TestTree.Mark.FAIL
	_tests_tree.remember( path, kind_id, mark )
	_tests_tree.repaint_path( path )

	var kind_name:String = "Run"
	match kind_id:
		TR_CaseSession.Launch.PLAY_EDITOR:
			kind_name = "Play Editor"
		TR_CaseSession.Launch.PLAY_DEBUG:
			kind_name = "Play template_debug"
		TR_CaseSession.Launch.PLAY_RELEASE:
			kind_name = "Play template_release"
		TR_CaseSession.Launch.HEADLESS:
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
		info_text = _failure_reason( lines )
	elif Log.allows( _test_lvl, Log.Level.INFO ):
		info_text = "\n".join( lines )
	info_box.set_content( word, info_text )

	if item == null:
		return

	var test_def:TestDef = item.get_metadata( 0 )
	var result:TestResult = test_def.results.get_or_add( item, TestResult.new() )
	result.latest = info_box
	result.retcode = TR_CaseSession.TEST_OK if passed else TR_CaseSession.TEST_FAILED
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
	if made is TR_Case or made is TR_StrategyScript:
		return made

	return null


## Notes under the case line, otherwise the refused reason, otherwise the status.
func _failure_reason( lines:PackedStringArray ) -> String:
	var header:String = ""
	var notes:PackedStringArray = PackedStringArray()
	for line:String in lines:
		if line.begins_with( "case status=" ):
			header = line
			continue

		if line == "":
			continue

		if notes.append( line ):
			push_error( "main_panel._failure_reason: append failed" )

	if not notes.is_empty():
		return "\n".join( notes )

	var reason:String = ""
	var reason_at:int = header.find( " reason=" )
	var path_at:int = header.find( " path=" )
	if reason_at >= 0:
		var end:int = path_at if path_at > reason_at else header.length()
		reason = header.substr( reason_at + 8, end - reason_at - 8 )

	var status:String = ""
	var status_at:int = header.find( "status=" )
	var runcode_at:int = header.find( " runcode=" )
	if status_at >= 0 and runcode_at > status_at:
		status = header.substr( status_at + 7, runcode_at - status_at - 7 )
	if reason != "" and status != "" and status != "fail":
		return "%s: %s" % [ status, reason ]

	if reason != "":
		return reason

	if status != "" and status != "fail":
		return status

	if status == "fail":
		return "body returned fail"

	if header != "":
		return header

	return "failed"


func _finish_editor(
			item:TreeItem,
			path:String,
			result:TestResult,
			info_box:InfoBox,
			info_text:String ) -> void:
	var mark := TestTree.Mark.FAIL
	var status := TestTree.Status.FAILED
	if result.retcode != TR_CaseSession.TEST_FAILED:
		if "warn" in info_text.to_lower():
			mark = TestTree.Mark.WARN
			status = TestTree.Status.WARNING
		else:
			mark = TestTree.Mark.OK
			status = TestTree.Status.OK

	var label := _tests_tree.status_text( status )
	if result.status == Status.TIMEOUT:
		label = "TIMEOUT"

	_tests_tree.remember( path, TR_CaseSession.Launch.EDITORSCRIPT, mark )
	_tests_tree.paint_kind( item, TR_CaseSession.Launch.EDITORSCRIPT )
	_tests_tree.set_status( item, status )
	if info_box != null:
		info_box.set_content( label, info_text )

	update_stats()
