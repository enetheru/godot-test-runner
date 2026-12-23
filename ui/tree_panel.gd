@tool
extends VBoxContainer

##[codeblock lang=text]
##│ _____              ___               _
##│|_   _| _ ___ ___  | _ \__ _ _ _  ___| |
##│  | || '_/ -_) -_) |  _/ _` | ' \/ -_) |
##│  |_||_| \___\___| |_| \__,_|_||_\___|_|
##╰──────────────────────────────────────────
##[/codeblock]Tree Panel
##
## Description.
##[br][br]
## More detail…
#[br][color=goldenrod]TODO[/color]:

const PlayVariant = preload("uid://cyi5moua4b0el")
const CaseInspector = preload("uid://co3xwim5wmd2w")
const TestTree = preload("uid://dvvnrjmjouxec")
const FilterRow = preload("uid://cntv0il6dxlmv")
const CaseSession = preload( "uid://blrcpfnrs606p" )
const CaseMenu = preload( "uid://bmxtuig6f1i7d" )
const TestRows = preload( "uid://dk7mtestrows1" )
const Service = preload( "uid://dmaf85hvsuhon" )
const Log = preload( "uid://br7jtx5cntuan" )
const HookCatalog = preload( "../runner/hook_catalog.gd" )

## Row built from one discovered folder.
const TestDef = TestRows.TestDef

## Status values on a report row.
const Status = CaseSession.Status

# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# Text row above the tree.
@onready var _filter:FilterRow = $FilterRow

# Case tree. Marks, filter, and fold live on it.
@onready var _tree:TestTree = $Tree

# Play, Cancel, or Cancelling. The icon is put back when the walk is idle.
@onready var _run_btn:Button = $Tools/Run

# Checked hosts for the next Play. Hidden outside the editor.
@onready var _run_kind:MenuButton = $Tools/RunKind

# Checked hooks for the next run. Hidden outside the editor.
@onready var _hook_menu:MenuButton = $Tools/Hooks

# True while the hook menu writes a hook's enabled flag, so that write does not rebuild the menu.
var _hooks_writing:bool = false

# Log ceiling. The selected row is the options resource.
@onready var _log_level:OptionButton = $Tools/LogLevel

# Icon swapped off the Play button while a walk can be cancelled.
var _play_icon:Texture2D

# Last play-row signature the launch menu was built from.
var _variant_sig:String = ""

# The dock assigns this in [method bind_service]. Empty falls back to the editor service.
var _service:Service = null

# Case folders last seen on the options resource. A change reloads the service.
var _case_paths:PackedStringArray = PackedStringArray()

# Halt check from the last [method launch].
var _should_halt:Callable = Callable()

# True while this panel is already launching.
var _busy:bool = false

# True while this panel is holding its marks for an open run.
var _marks_locked:bool = false

# TESTS_RUN play stops the next host after the first miss.
var _break_on_fail:bool = false

# Host whose column TESTS_RUN play is recording.
var _column_kind_id:int = -1

# First miss in that column. Empty while the column is still passing.
var _column_fail:String = ""

# Pass lines for the column, in row order.
var _column_lines:PackedStringArray = PackedStringArray()

# Rows from the last discovery.
var _test_list:Array[TestDef]

# Same Run As menu as the FileSystem dock. Built on the first right-click.
var _run_menu:CaseMenu

# Popup from the last right-click. Replaced on the next one.
var _case_popup:PopupMenu

# File rows captured when Run As opened. EditorScript walks this list.
var _pending_rows:Array[TreeItem] = []

# File paths marked when the run started. Clicks during the run restore these.
var _locked_paths:PackedStringArray = PackedStringArray()

# True while this panel is putting the locked marks back.
var _restoring:bool = false

# File chosen by the click that is still being settled.
var _pending_choice:String = ""

# True after the click signals have queued one settle.
var _choice_queued:bool = false


#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

## File paths the results list paints. Empty means no card is selected.
signal marks_changed( paths:PackedStringArray )

## The user moved onto this file. The results list makes its newest card active.
signal row_chosen( path:String )

## True while a run is holding the marks. Card clicks must not change them.
signal marks_held( held:bool )

## A finished run cell. The results list opens that run.
signal run_inspect( path:String, kind_id:int )


#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

#region Row events - A click, a fold, or the filter changes which rows the dock is showing.
#MARK: Row events
func                        __Row_events_____________              ()->void:pass
# │ ___                              _
# │| _ \_____ __ __  _____ _____ _ _| |_ ___
# │|   / _ \ V  V / / -_) V / -_) ' \  _(_-<
# │|_|_\___/\_/\_/  \___|\_/\___|_||_\__/__/
# ╰──────────────────────────────────────────

# Inspect the script in place. Opening it in the script editor would take the main screen.
func _on_file_picked( item:TreeItem ) -> void:
	var metadata:Variant = item.get_metadata( 0 )
	if not metadata:
		return

	var file_path:String = _tree.row_path( item )
	if Engine.is_editor_hint():
		EditorInterface.get_file_system_dock().navigate_to_path( file_path )
		var loaded:Resource = load( file_path )
		if loaded is GDScript:
			var viewer := CaseInspector.new()
			if viewer.can_show( loaded ):
				# Keeps the script editor from taking the main screen.
				EditorInterface.inspect_object( loaded, "", true )


# edit_script opens the tab and leaves TestRunner up. The Script screen is selected after that.
func _on_script_requested( path:String ) -> void:
	if not Engine.is_editor_hint():
		return

	var loaded:Resource = load( path )
	if not loaded is Script:
		return

	var scr:Script = loaded
	EditorInterface.edit_script( scr, -1, 0, true )
	EditorInterface.set_main_screen_editor( "Script" )


# The filter row owns the text. The tree decides who is still visible.
func _on_filter_changed( pattern:String ) -> void:
	_tree.set_filter( TestTree.FILTER_TEXT, pattern )


# The tree reports the collapsed rows. This panel keeps that list on the options resource.
func _on_tree_folded( paths:PackedStringArray ) -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return

	opts.tree_folded = paths


# The tree signal does not carry the names the dock shows.
func _on_multi_selected( item:TreeItem, _column:int, selected:bool ) -> void:
	if selected:
		_note_choice( item )
	_queue_selection()


# A single cell uses the same names as a multi-select.
func _on_cell_selected() -> void:
	_note_choice( _tree.get_selected() )
	_queue_selection()


# One file, one run kind. EditorScript walks the row. The other kinds launch.
func _on_run_requested( item:TreeItem, kind_id:int ) -> void:
	if _busy or _run_active():
		return

	if not _tree.is_file_item( item ):
		return

	var files:Array[TreeItem] = [item]
	launch_kind.call_deferred( kind_id, files, _should_halt )

#endregion Row events

#region Menu events - Right-click builds a Run As menu for the rows under the pointer.
#MARK: Menu events
func                        __Menu_events____________              ()->void:pass
# │ __  __                                _
# │|  \/  |___ _ _ _  _   _____ _____ _ _| |_ ___
# │| |\/| / -_) ' \ || | / -_) V / -_) ' \  _(_-<
# │|_|  |_\___|_||_\_,_| \___|\_/\___|_||_\__/__/
# ╰───────────────────────────────────────────────

# Run As needs the file rows under the pointer. An empty branch has nothing to run.
func _on_context_menu_requested( item:TreeItem, at:Vector2 ) -> void:
	if not Engine.is_editor_hint():
		return

	if not is_instance_valid( item ):
		return

	var files:Array[TreeItem] = _tree.files_under( item )
	if files.is_empty():
		return

	_on_run_menu_requested( _tree.case_paths_of( files ), at, files )


# Right-click Run As. EditorScript walks these rows. Play and Headless use the case paths.
func _on_run_menu_requested( paths:PackedStringArray, at:Vector2, files:Array ) -> void:
	_pending_rows.clear()
	for item_v:Variant in files:
		if not item_v is TreeItem:
			continue
		var row:TreeItem = item_v
		if is_instance_valid( row ):
			_pending_rows.append( row )

	var _shown:bool = _show_run_menu( paths, at, true )


# The popup is built for one click. Leaving it would stack menus.
func _on_case_popup_hide() -> void:
	if is_instance_valid( _case_popup ):
		_case_popup.queue_free()
	_case_popup = null

#endregion Menu events

#region Tool events - Play, the launch checks, the hook checks, reload, and the log ceiling.
#MARK: Tool events
func                        __Tool_events____________              ()->void:pass
# │ _____         _                   _
# │|_   _|__  ___| |  _____ _____ _ _| |_ ___
# │  | |/ _ \/ _ \ | / -_) V / -_) ' \  _(_-<
# │  |_|\___/\___/_| \___|\_/\___|_||_\__/__/
# ╰───────────────────────────────────────────

# Play starts the checked hosts. A second press cancels the open walk.
func _on_run_pressed() -> void:
	if _run_active():
		cancel()
		return

	await launch( _checked_run_ids() )


# Discovery lives on the service. The tree follows tests_reloaded.
func _on_reload_pressed() -> void:
	if _run_active():
		return

	if is_instance_valid( _service ):
		_service.reload()


# A checked host changes which rows can run, and the title of this menu.
func _on_run_kind_index_pressed( index:int ) -> void:
	var popup:PopupMenu = _run_kind.get_popup()
	popup.toggle_item_checked( index )
	_keep_run_kinds()
	_refresh_run_kind_title()
	_tree.set_filter( TestTree.FILTER_KINDS, _checked_run_ids() )
	_apply_run_button()


# A checked hook is on the next run. The menu stays open.
func _on_hooks_index_pressed( index:int ) -> void:
	var popup:PopupMenu = _hook_menu.get_popup()
	popup.toggle_item_checked( index )
	_keep_hooks()
	_refresh_hooks_title()


# The options resource is the ceiling the service copies.
func _on_log_level_selected( index:int ) -> void:
	if index < 0 or index >= Log.CEILINGS.size():
		return

	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return

	opts.logging_level = Log.CEILINGS[ index ]

#endregion Tool events

#region Service events - The service reports a walk, a row, or a new case list.
#MARK: Service events
func                        __Service_events_________              ()->void:pass
# │ ___              _                          _
# │/ __| ___ _ ___ _(_)__ ___   _____ _____ _ _| |_ ___
# │\__ \/ -_) '_\ V / / _/ -_) / -_) V / -_) ' \  _(_-<
# │|___/\___|_|  \_/|_\__\___| \___|\_/\___|_||_\__/__/
# ╰─────────────────────────────────────────────────────

# Reload only when the folder list moved. Other option edits are not a new scan.
func _on_case_folders_changed() -> void:
	_sync_log_level()
	# The menu checks follow the saved launch rows. The popup is left in place.
	if _run_kind != null:
		var run_opts:TR_Opts = TR_Opts.shared()
		if run_opts != null:
			var run_popup:PopupMenu = _run_kind.get_popup()
			for run_index:int in run_popup.item_count:
				var run_id:int = run_popup.get_item_id( run_index )
				run_popup.set_item_checked( run_index, run_opts.has_run_kind( run_id ) )
			_refresh_run_kind_title()
			if _tree != null:
				_tree.set_filter( TestTree.FILTER_KINDS, _checked_run_ids() )
			_apply_run_button()
	var paths:PackedStringArray = TR_Opts.cases_roots()
	if paths == _case_paths:
		return

	_case_paths = paths
	if is_instance_valid( _service ):
		_service.reload()


# The last run closed. Release the marks and show Play.
func _on_selection_finished( _stopped:bool ) -> void:
	_sync_run()


# EditorScript has no host batch. The row has to show running when the service starts it.
func _on_test_started( path:String, _title:String, _description:String, _hooks:Dictionary ) -> void:
	_tree.remember( path, CaseSession.launch_id_for_host( PlayVariant.HostMode.EDITOR ), TestTree.Status.INPROGRESS )
	var item:TreeItem = _file_for_path( path )
	if item == null:
		return

	_tree.paint_kind( item, CaseSession.launch_id_for_host( PlayVariant.HostMode.EDITOR ) )
	_tree.set_status( item, TestTree.Status.INPROGRESS )


# EditorScript finishes one row. The status uses the same path as a host batch.
func _on_test_finished( path:String, row:TR_Result, info_text:String ) -> void:
	_store_status( path, CaseSession.launch_id_for_host( PlayVariant.HostMode.EDITOR ), row, info_text )


# One case in the open host finished. Paint that cell before the process exits.
func _on_host_row( kind_id:int, row:TR_Result ) -> void:
	var path:String = ""
	var text:String = ""
	if row != null:
		path = row.path
		text = "\n".join( TR_Result.plain( row.output ) )
	_store_status( path, kind_id, row, text )


# Paint the batch, then record the column when TESTS_RUN asked to stop on a miss.
func _on_host_batch( kind_id:int, paths:PackedStringArray ) -> void:
	var by_path:Dictionary = {}
	for row:TR_Result in CaseSession.load_report():
		if row.path != "":
			by_path[row.path] = row
	for path:String in paths:
		var row:TR_Result = null
		if by_path.has( path ):
			row = by_path[path]
		var text:String = ""
		if row != null:
			text = "\n".join( TR_Result.plain( row.output ) )
		_store_status( path, kind_id, row, text )
	if _break_on_fail:
		_watch_column( kind_id, paths, _batch_rows( paths ) )

#endregion Service events

#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

## Connect the tree and the tools before the first scan arrives.
func _ready() -> void:
	_listen_case_folders()
	_should_halt = _run_halting
	_play_icon = _run_btn.icon
	_bind_tools()
	_build_run_kinds()
	_listen_play_variants()
	_build_hooks()
	_build_log_level()
	if not is_instance_valid( _service ):
		_bind_editor_service.call_deferred()
	_connect( _filter.filter_changed, _on_filter_changed, "filter_changed" )
	_connect( _tree.run_requested, _on_run_requested, "run_requested" )
	_connect( _tree.cancel_requested, cancel, "cancel_requested" )
	_connect( _tree.inspect_requested, run_inspect.emit, "inspect_requested" )
	_connect( _tree.context_menu_requested, _on_context_menu_requested, "context_menu_requested" )
	_connect( _tree.file_picked, _on_file_picked, "file_picked" )
	_connect( _tree.script_requested, _on_script_requested, "script_requested" )
	_connect( _tree.fold_changed, _on_tree_folded, "fold_changed" )
	_connect( _tree.multi_selected, _on_multi_selected, "multi_selected" )
	_connect( _tree.cell_selected, _on_cell_selected, "cell_selected" )
	_connect( _tree.nothing_selected, _queue_selection, "nothing_selected" )


## The options resource and the menus still hold this panel's callbacks.
func _exit_tree() -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts != null:
		_disconnect( opts.changed, _on_case_folders_changed )

	if is_instance_valid( _run_kind ):
		_disconnect( _run_kind.get_popup().index_pressed, _on_run_kind_index_pressed )

	if is_instance_valid( _hook_menu ):
		_disconnect( _hook_menu.get_popup().index_pressed, _on_hooks_index_pressed )

	if is_instance_valid( _log_level ):
		_disconnect( _log_level.item_selected, _on_log_level_selected )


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
	if not is_instance_valid( svc ):
		var found:Node = Service.editor_service()
		if found is Service:
			svc = found as Service
	if is_instance_valid( _service ):
		_disconnect( _service.test_started, _on_test_started )
		_disconnect( _service.test_finished, _on_test_finished )
		_disconnect( _service.host_row, _on_host_row )
		_disconnect( _service.host_batch, _on_host_batch )
		_disconnect( _service.selection_started, _sync_run )
		_disconnect( _service.selection_halted, _sync_run )
		_disconnect( _service.selection_finished, _on_selection_finished )
		_disconnect( _service.results_cleared, clear_run_status )
		_disconnect( _service.tests_reloaded, regenerate_tree )

	_service = svc
	if not is_instance_valid( svc ):
		return

	_connect( svc.test_started, _on_test_started, "test_started" )
	_connect( svc.test_finished, _on_test_finished, "test_finished" )
	_connect( svc.host_row, _on_host_row, "host_row" )
	_connect( svc.host_batch, _on_host_batch, "host_batch" )
	_connect( svc.selection_started, _sync_run, "selection_started" )
	_connect( svc.selection_halted, _sync_run, "selection_halted" )
	_connect( svc.selection_finished, _on_selection_finished, "selection_finished" )
	_connect( svc.results_cleared, clear_run_status, "results_cleared" )
	_connect( svc.tests_reloaded, regenerate_tree, "tests_reloaded" )

	if is_node_ready():
		regenerate_tree()
	_sync_run()


# The main scene has no plugin service. Use the editor service once it exists.
func _bind_editor_service() -> void:
	if is_instance_valid( _service ):
		return
	var found:Node = Service.editor_service()
	if found is Service:
		bind_service( found as Service )


## Mark this case in the tree. [param additive] keeps the rows already marked.
func select_case( path:String, additive:bool ) -> void:
	if _run_active():
		return

	var item:TreeItem = _file_for_path( path )
	if item == null:
		return

	_restoring = true
	if not additive:
		var picked:Array[TreeItem] = _tree.marked_rows()
		for marked:TreeItem in picked:
			marked.deselect( 0 )
	item.select( 0 )
	_restoring = false
	marks_changed.emit( _marked_file_paths() )


## Run one case as [param kind_id]. Ignored while a walk is already going.
func launch_case( path:String, kind_id:int ) -> void:
	if _busy or _run_active():
		return

	var item:TreeItem = _file_for_path( path )
	if item == null:
		return

	var files:Array[TreeItem] = [item]
	launch_kind.call_deferred( kind_id, files, _should_halt )


#region Walk - Whether a selection is still running, and how Cancel stops it.
#MARK: Walk
func                        __Walk___________________              ()->void:pass
# │__      __    _ _
# │\ \    / /_ _| | |__
# │ \ \/\/ / _` | | / /
# │  \_/\_/\__,_|_|_\_\
# ╰─────────────────────

# The service owns the run. This panel reads it.
func _run_active() -> bool:
	return is_instance_valid( _service ) and _service.selection_active()


func _run_halting() -> bool:
	return is_instance_valid( _service ) and _service.is_halting()


## Stop the open run. The current script finishes, and later scripts are dropped.
func cancel() -> void:
	if not _run_active() \
	or _service.is_halting():
		return

	_service.halt()
	# The command flag is cleared here. The walk may still be leaving.
	_service.is_running = false

#endregion Walk


#region Launch - Start the checked hosts for the rows on screen.
#MARK: Launch
func                        __Launch_________________              ()->void:pass
# │ _                      _
# │| |   __ _ _  _ _ _  __| |_
# │| |__/ _` | || | ' \/ _| ' \
# │|____\__,_|\_,_|_||_\__|_||_|
# ╰──────────────────────────────

## Launch the checked runs for the rows on screen.
## Outside the editor there is no run menu, so the selection runs as EditorScript.
func launch( kinds:Array, should_halt:Callable = Callable() ) -> void:
	if _busy:
		return
	_busy = true
	if not should_halt.is_valid():
		should_halt = _run_halting
	_should_halt = should_halt
	if not Engine.is_editor_hint():
		if is_instance_valid( _service ):
			await _service.process_selection( editor_paths() )
		_busy = false
		return

	var files:Array[TreeItem] = _tree.selected_files()
	if files.is_empty() or kinds.is_empty():
		_busy = false
		return

	var stopped:bool = false
	if is_instance_valid( _service ):
		_service.begin_selection()
	for kind_v:Variant in kinds:
		var kind_id:int = kind_v
		if _halted( should_halt ):
			stopped = true
			break
		if await launch_kind( kind_id, files, should_halt ):
			stopped = true
			break
	if is_instance_valid( _service ):
		_service.end_selection( stopped )
	_busy = false


## True when Cancel stopped this kind.
func launch_kind( kind_id:int, files:Array, should_halt:Callable ) -> bool:
	if not is_instance_valid( _service ):
		push_error( "tree_panel.launch_kind: TestRunnerService is missing" )
		return false

	if CaseSession.launch_def( kind_id ).host == CaseSession.RunHost.EDITOR:
		_service.begin_selection()
		var editor_stopped:bool = await _walk_editor( files, should_halt )
		_service.end_selection( editor_stopped )
		return editor_stopped

	var paths:PackedStringArray = _tree.paths_for_kind( kind_id, files )
	if paths.is_empty():
		return false

	for path:String in paths:
		_tree.remember( path, kind_id, TestTree.Status.INPROGRESS )
		_tree.repaint_path( path )

	return await _service.launch( kind_id, paths, Callable(), Callable(), should_halt )


## Paths in the selection that can run as EditorScript.
func editor_paths() -> PackedStringArray:
	var paths:PackedStringArray = PackedStringArray()
	for item:TreeItem in _tree.selected_files():
		if not _tree.is_file_item( item ):
			continue
		if not _tree.kind_allows( CaseSession.launch_id_for_host( PlayVariant.HostMode.EDITOR ), item ):
			continue
		var _added:bool = paths.append( _tree.row_path( item ) )

	return paths


# One row per turn. A frame lets the dock paint the running mark before the script starts.
func _walk_editor( files:Array, should_halt:Callable ) -> bool:
	var scene_tree:SceneTree = get_tree()
	if scene_tree != null:
		await scene_tree.process_frame

	for item_v:Variant in files:
		if _halted( should_halt ):
			return true
		if not item_v is TreeItem:
			continue
		var item:TreeItem = item_v
		if not is_instance_valid( item ):
			continue
		if not _tree.kind_allows( CaseSession.launch_id_for_host( PlayVariant.HostMode.EDITOR ), item ):
			continue
		var _row:TR_Result = await _service.process_test( _tree.row_path( item ) )
		var path:String = _tree.row_path( item )
		if _break_on_fail \
		and _column_record( _column_kind_id, path, _report_row( path ) ):
			return true

	return false


# The halt callback is optional. A missing one means the walk runs to the end.
func _halted( should_halt:Callable ) -> bool:
	if not should_halt.is_valid():
		return false
	var stopped:Variant = should_halt.call()
	return stopped if stopped is bool else false

#endregion Launch


#region Play column - TESTS_RUN runs one host to the end, then the next, and stops on a miss.
#MARK: Play column
func                        __Play_column____________              ()->void:pass
# │ ___ _                    _
# │| _ \ |__ _ _  _   __ ___| |_  _ _ __  _ _
# │|  _/ / _` | || | / _/ _ \ | || | '  \| ' \
# │|_| |_\__,_|\_, | \__\___/_|\_,_|_|_|_|_||_|
# ╰────────────|__/─────────────────────────────

## Run every case on one host, then the next host.
## Cases that can share a process stay in one launch. [code]OWN_PROCESS[/code] stays alone.
## Stops when a result is not a pass. [param on_done] receives the text.
func run_play_set( paths:PackedStringArray, kind_ids:Array, on_done:Callable ) -> void:
	var lines:Array = []
	if _busy or _run_active():
		_finish_play( on_done, "ERROR: test runner is already running" )
		return

	_busy = true
	_tree.drop_kind_cache()
	var items:Array[TreeItem] = []
	for path:String in paths:
		var item:TreeItem = _file_for_path( path )
		if item == null:
			_busy = false
			lines.append( "ERROR: no tree row for %s" % path )
			_finish_play( on_done, "\n".join( lines ) )
			return
		items.append( item )

	var hold:bool = is_instance_valid( _service )
	if hold:
		_service.begin_selection()
	_break_on_fail = true
	for kind_v:Variant in kind_ids:
		var kind_id:int = kind_v
		var files:Array[TreeItem] = []
		for item:TreeItem in items:
			if _tree.kind_allows( kind_id, item ):
				files.append( item )
		if files.is_empty():
			continue

		_column_kind_id = kind_id
		_column_fail = ""
		_column_lines = PackedStringArray()
		var stopped:bool = await launch_kind( kind_id, files, _run_halting )
		for line:String in _column_lines:
			lines.append( line )
		if not _column_fail.is_empty():
			_break_on_fail = false
			_busy = false
			if hold:
				_service.end_selection( true )
			_finish_play( on_done, "ERROR: TESTS_RUN play stopped\n" + "\n".join( lines ) )
			return
		if stopped:
			_break_on_fail = false
			_busy = false
			if hold:
				_service.end_selection( true )
			_finish_play( on_done, "ERROR: TESTS_RUN play cancelled" )
			return

	_break_on_fail = false
	_busy = false
	var done:String = "OK: TESTS_RUN play complete"
	if lines.size() > 0:
		done = "OK: TESTS_RUN play complete\n" + "\n".join( lines )
	if hold:
		_service.end_selection( false )
	_finish_play( on_done, done )


# TESTS_RUN is waiting on this text. The service flag drops here because that command is not a coroutine.
func _finish_play( on_done:Callable, text:String ) -> void:
	if is_instance_valid( _service ):
		_service.is_running = false
	if on_done.is_valid():
		on_done.call( text )


# TESTS_RUN named every path. A path missing from the report is a miss.
func _batch_rows( paths:PackedStringArray ) -> Array[TR_Result]:
	var rows:Array[TR_Result] = []
	var seen:Dictionary = {}
	for row:TR_Result in CaseSession.load_report():
		if row.path == "":
			continue
		rows.append( row )
		seen[row.path] = true
	for path:String in paths:
		if seen.has( path ):
			continue
		var missing:TR_Result = TR_Result.new()
		missing.path = path
		missing.status = Status.FAIL
		missing.runcode = FAILED
		missing.reason = "No result."
		rows.append( missing )
	return rows


# The last report row for this path. A later row replaces an earlier one.
func _report_row( script_path:String ) -> TR_Result:
	var found:TR_Result = null
	for row:TR_Result in CaseSession.load_report():
		if row.path == script_path:
			found = row
	return found


# The column line is the result line plus the log that row already kept.
func _play_failure( row:TR_Result ) -> String:
	if row == null:
		return "no result"
	var text:String = row.line()
	if row.output.is_empty():
		return text
	return text + "\n" + "\n".join( TR_Result.plain( row.output ) )


# The walk may have finished and still missed a row. Stop the next host when it did.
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
			if is_instance_valid( _service ):
				_service.halt()
			return


# A pass is status and runcode together. The first miss is the text TESTS_RUN returns.
func _column_record( kind_id:int, path:String, row:TR_Result ) -> bool:
	var kind_name:String = CaseSession.launch_def( kind_id ).name
	var passed:bool = row != null \
			and row.status == Status.PASS \
			and row.runcode == OK
	if not passed:
		_column_fail = "FAIL %s %s" % [ kind_name, _play_failure( row ) ]
		return true
	var _added:bool = _column_lines.append( "PASS %s %s" % [ kind_name, path ] )
	return false

#endregion Play column

#region List - Rebuild the tree from the last discovery.
#MARK: List
func                        __List___________________              ()->void:pass
# │ _    _    _
# │| |  (_)__| |_
# │| |__| (_-<  _|
# │|____|_/__/\__|
# ╰────────────────

## Rebuild from the last discovery and put the folded rows back.
func regenerate_tree() -> void:
	_test_list = collect_tests()
	_tree.rebuild( _test_list )
	var opts:TR_Opts = TR_Opts.shared()
	var folded:PackedStringArray = PackedStringArray()
	if opts != null:
		folded = opts.tree_folded
	_tree.apply_folded( folded )
	_tree.apply_filters()
	marks_changed.emit( _marked_file_paths() )
	_build_hooks()


## One branch for every discovered case. An empty scan leaves the tree empty.
func collect_tests() -> Array[TestDef]:
	var tests:Array[TestDef] = []
	var cases_branch:TestDef = _cases_branch()
	if cases_branch != null:
		tests.append( cases_branch )
	return tests


## Clear stored row results and the kind status. Open folders stay.
func clear_run_status() -> void:
	_clear_stored_results( _test_list )
	_tree.clear_status()


## Drop one script's row result. The other rows stay.
func clear_path_status( path:String ) -> void:
	_tree.forget( path )


## Paint one restored run. The word matches the results cell.
func show_stored( path:String, kind_id:int, row:TR_Result ) -> void:
	var logged:String = "\n".join( TR_Result.plain( row.output ) )
	_store_status( path, kind_id, row, logged )


# The tree marks are a copy. The defs still hold the last results.
func _clear_stored_results( defs:Array ) -> void:
	for def_v:Variant in defs:
		if not def_v is TestDef:
			continue

		var test_def:TestDef = def_v
		test_def.results.clear()
		_clear_stored_results( test_def.children )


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


# A folder with no cases and no case children is not a row.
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


# The scan node is a dictionary. The tree builds rows from TestDef.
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

#endregion List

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
		push_error( "tree_panel: %s connect failed (%s)" % [ what, error_string( err ) ] )


# A missing callback must not be disconnected. Godot reports that as an error.
func _disconnect( sig:Signal, method:Callable ) -> void:
	if sig.is_connected( method ):
		sig.disconnect( method )


# Remember the file from this click. The settle runs once the tree has finished the gesture.
func _note_choice( item:TreeItem ) -> void:
	if item != null and _tree.is_file_item( item ):
		_pending_choice = _tree.row_path( item )


# One gesture emits several selection signals. Settle them together.
func _queue_selection() -> void:
	if _restoring or _choice_queued:
		return

	_choice_queued = true
	_settle_selection.call_deferred()


# Publish the selection, or put the run's rows back and still report the file that was clicked.
func _settle_selection() -> void:
	_choice_queued = false
	if _restoring:
		_pending_choice = ""
		return

	var path:String = _pending_choice
	_pending_choice = ""
	if _run_active():
		_restore_locked()
		if path != "":
			row_chosen.emit( path )
		return

	marks_changed.emit( _marked_file_paths() )
	if path != "":
		row_chosen.emit( path )


# Marks stay put while a run is open. The button follows the service.
func _sync_run() -> void:
	var active:bool = _run_active()
	if active and not _marks_locked:
		_locked_paths = _marked_file_paths()
		_marks_locked = true
		marks_held.emit( true )
	elif not active and _marks_locked:
		_marks_locked = false
		marks_held.emit( false )
	_apply_run_button()


#region Tools - The scene buttons and the host menu are connected here.
#MARK: Tools
func                        __Tools__________________              ()->void:pass
# │ _____         _
# │|_   _|__  ___| |___
# │  | |/ _ \/ _ \ (_-<
# │  |_|\___/\___/_/__/
# ╰─────────────────────

# The scene does not connect these buttons. Connect them once.
func _bind_tools() -> void:
	_connect( _run_btn.pressed, _on_run_pressed, "Run" )

	var reload_btn:Button = $Tools/Reload
	_connect( reload_btn.pressed, _on_reload_pressed, "Reload" )


# The saved checks are restored. EditorScript is the default.
func _build_run_kinds() -> void:
	if _run_kind == null:
		return

	if not Engine.is_editor_hint():
		_run_kind.visible = false
		return

	var opts:TR_Opts = TR_Opts.shared()
	var popup:PopupMenu = _run_kind.get_popup()
	popup.clear()
	# The menu draws the mark. It does not change it.
	popup.hide_on_item_selection = false
	popup.hide_on_checkable_item_selection = false
	for id:int in CaseSession.launch_order():
		var launch_name:String = CaseSession.launch_def( id ).name
		var on:bool = id == CaseSession.launch_id_for_host( PlayVariant.HostMode.EDITOR )
		if opts != null:
			on = opts.has_run_kind( id )
		_add_run_kind( popup, launch_name, id, on )
	_connect( popup.index_pressed, _on_run_kind_index_pressed, "run_kind" )

	_refresh_run_kind_title()
	_tree.set_filter( TestTree.FILTER_KINDS, _checked_run_ids() )
	_apply_run_button()
	_variant_sig = _variant_signature()


# The launch menu follows the play rows. A check change does not rebuild it.
func _listen_play_variants() -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return

	_connect( opts.changed, _on_play_variants_changed, "play variants" )
	for variant:PlayVariant in opts.play_variants:
		if variant == null:
			continue
		_connect( variant.changed, _on_play_variants_changed, "play variant" )


func _on_play_variants_changed() -> void:
	_listen_play_variants()
	var sig:String = _variant_signature()
	if sig == _variant_sig:
		_sync_run_kind_checks()
		return

	_variant_sig = sig
	_build_run_kinds()


func _variant_signature() -> String:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return ""

	var parts:PackedStringArray = PackedStringArray()
	for variant:PlayVariant in opts.play_variants:
		if variant == null:
			var _gap:bool = parts.append( "-" )
			continue

		var _added:bool = parts.append( "%s|%s|%s|%s" % [
			variant.resource_name,
			variant.label,
			variant.launch_id,
			variant.exe,
		] )
	return "|".join( parts )


# Paint the saved checks onto the open menu without rebuilding its rows.
func _sync_run_kind_checks() -> void:
	if _run_kind == null or not _run_kind.visible:
		return

	var opts:TR_Opts = TR_Opts.shared()
	var popup:PopupMenu = _run_kind.get_popup()
	for index:int in popup.item_count:
		if not popup.is_item_checkable( index ):
			continue
		var id:int = popup.get_item_id( index )
		var on:bool = false
		if opts != null:
			on = opts.has_run_kind( id )
		popup.set_item_checked( index, on )
	_refresh_run_kind_title()
	_tree.set_filter( TestTree.FILTER_KINDS, _checked_run_ids() )
	_apply_run_button()


# The item id is the launch kind. The check is separate from that id.
func _add_run_kind( popup:PopupMenu, label:String, id:int, on:bool ) -> void:
	popup.add_item( label, id )
	var index:int = popup.get_item_index( id )
	popup.set_item_as_checkable( index, true )
	popup.set_item_checked( index, on )


# The title is the count. One checked row does not take over the button.
func _refresh_run_kind_title() -> void:
	if _run_kind == null:
		return

	var count:int = 0
	var popup:PopupMenu = _run_kind.get_popup()
	for index:int in popup.item_count:
		if popup.is_item_checked( index ):
			count += 1

	_run_kind.text = "%d runs" % count


# Only checked hosts. Outside the editor the menu is hidden, so nothing is checked.
func _checked_run_ids() -> Array[int]:
	var ids:Array[int] = []
	if _run_kind == null or not _run_kind.visible:
		return ids

	var popup:PopupMenu = _run_kind.get_popup()
	for index:int in popup.item_count:
		if popup.is_item_checked( index ):
			ids.append( popup.get_item_id( index ) )

	return ids


# Play, Cancel, and Cancelling are one button. The host menu locks while a walk is active.
func _apply_run_button() -> void:
	if not is_node_ready():
		return

	var active:bool = _run_active()
	var halting:bool = _run_halting()

	if _run_kind != null:
		_run_kind.disabled = active

	if _hook_menu != null:
		_hook_menu.disabled = active

	if halting:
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


# The host menu is the options resource. The next editor open reads it back.
func _keep_run_kinds() -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return

	var flags:Dictionary[String, bool] = {}
	var popup:PopupMenu = _run_kind.get_popup()
	for index:int in popup.item_count:
		var id:int = popup.get_item_id( index )
		var token:String = CaseSession.launch_def( id ).token
		if token == "":
			continue
		flags[ token ] = popup.is_item_checked( index )
	opts.enabled_runs = flags


# The saved bools are restored. A missing path stays on.
func _build_hooks() -> void:
	if _hook_menu == null:
		return

	if not Engine.is_editor_hint():
		_hook_menu.visible = false
		return

	var enabled:Dictionary[String, bool] = {}
	var opts:TR_Opts = TR_Opts.shared()
	if opts != null:
		enabled = opts.enabled_hooks
		if not opts.changed.is_connected( _on_hook_opts_changed ):
			var opts_err:int = opts.changed.connect( _on_hook_opts_changed )
			if opts_err != OK:
				push_error( "tree_panel: options connect failed (%s)" % error_string( opts_err ) )

	var popup:PopupMenu = _hook_menu.get_popup()
	popup.clear()
	# The menu draws the mark. It does not change it.
	popup.hide_on_item_selection = false
	popup.hide_on_checkable_item_selection = false
	var id:int = 0
	for path:String in HookCatalog.paths():
		var label:String = path.get_file().get_basename()
		var on:bool = true
		if enabled.has( path ):
			on = enabled[ path ]
		_add_hook( popup, label, path, id, on )
		id += 1
	_connect( popup.index_pressed, _on_hooks_index_pressed, "hooks" )

	_refresh_hooks_title()


# The item id is the row. The path is metadata, because a path is not an int.
func _add_hook( popup:PopupMenu, label:String, path:String, id:int, on:bool ) -> void:
	popup.add_item( label, id )
	var index:int = popup.get_item_index( id )
	popup.set_item_as_checkable( index, true )
	popup.set_item_checked( index, on )
	popup.set_item_metadata( index, path )
	popup.set_item_tooltip( index, path )


# The title is the count. One checked hook does not take over the button.
func _refresh_hooks_title() -> void:
	if _hook_menu == null:
		return

	var count:int = 0
	var popup:PopupMenu = _hook_menu.get_popup()
	for index:int in popup.item_count:
		if popup.is_item_checked( index ):
			count += 1

	_hook_menu.text = "%d hooks" % count


# The check writes one bool per hook path.
# A hook with an enabled flag is not in that dictionary.
func _keep_hooks() -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null or _hook_menu == null:
		return

	_hooks_writing = true
	var enabled:Dictionary[String, bool] = {}
	var popup:PopupMenu = _hook_menu.get_popup()
	for index:int in popup.item_count:
		var path_v:Variant = popup.get_item_metadata( index )
		if not path_v is String:
			continue

		var path:String = path_v
		if path.is_empty():
			continue

		enabled[ path ] = popup.is_item_checked( index )

	opts.enabled_hooks = enabled
	_hooks_writing = false


# The options dictionary changed. The menu checks follow. The popup stays.
func _on_hook_opts_changed() -> void:
	if _hooks_writing or _hook_menu == null:
		return

	var flags:Dictionary[String, bool] = {}
	var opts:TR_Opts = TR_Opts.shared()
	if opts != null:
		flags = opts.enabled_hooks

	var popup:PopupMenu = _hook_menu.get_popup()
	for index:int in popup.item_count:
		var path_v:Variant = popup.get_item_metadata( index )
		if not path_v is String:
			continue

		var path:String = path_v
		var on:bool = true
		if flags.has( path ):
			on = flags[ path ]
		popup.set_item_checked( index, on )

	_refresh_hooks_title()


# The saved ceiling is restored. The list is the same one the inspector draws.
func _build_log_level() -> void:
	if _log_level == null:
		return

	if not Engine.is_editor_hint():
		_log_level.visible = false
		return

	_log_level.clear()
	for mask:int in Log.CEILINGS:
		_log_level.add_item( Log.level_label( mask ) )
	_sync_log_level()
	_connect( _log_level.item_selected, _on_log_level_selected, "log_level" )


# The inspector and this menu share the options resource.
func _sync_log_level() -> void:
	if _log_level == null or _log_level.item_count == 0:
		return

	var opts:TR_Opts = TR_Opts.shared()
	var mask:int = Log.Level.DEFAULT
	if opts != null:
		mask = opts.logging_level

	var idx:int = Log.CEILINGS.find( mask )
	if idx < 0:
		idx = 0

	_log_level.set_block_signals( true )
	_log_level.select( idx )
	_log_level.set_block_signals( false )

#endregion Tools


#region Run menu - The popup is built for one click and freed when it hides.
#MARK: Run menu
func                        __Run_menu_______________              ()->void:pass
# │ ___
# │| _ \_  _ _ _    _ __  ___ _ _ _  _
# │|   / || | ' \  | '  \/ -_) ' \ || |
# │|_|_\\_,_|_||_| |_|_|_\___|_||_\_,_|
# ╰─────────────────────────────────────

# One Run As menu. A hide from the menu being replaced must not free the one just opened.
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
		_disconnect( previous.popup_hide, _on_case_popup_hide )
		previous.queue_free()
	_case_popup = popup
	add_child( popup )
	popup.popup( Rect2i( Vector2i( at ), Vector2i.ZERO ) )
	_connect( popup.popup_hide, _on_case_popup_hide, "hide", CONNECT_ONE_SHOT )
	return true


# The menu calls this for EditorScript. The rows are the ones from the click.
func _run_rows_as_editor( _paths:PackedStringArray ) -> bool:
	if _busy:
		return true
	_busy = true

	var stopped:bool = await launch_kind( CaseSession.launch_id_for_host( PlayVariant.HostMode.EDITOR ), _pending_rows, _run_halting )
	_busy = false
	return stopped

#endregion Run menu


#region Selection - Marked file paths for the results list. A running walk keeps the rows it started with.
#MARK: Selection
func                        __Selection______________              ()->void:pass
# │ ___      _        _   _
# │/ __| ___| |___ __| |_(_)___ _ _
# │\__ \/ -_) / -_) _|  _| / _ \ ' \
# │|___/\___|_\___\__|\__|_\___/_||_|
# ╰───────────────────────────────────

# File paths under the marked rows. An empty mark list stays empty, so Play-all does not paint every card.
func _marked_file_paths() -> PackedStringArray:
	var paths:PackedStringArray = PackedStringArray()
	var root:TreeItem = _tree.get_root()
	var picked:Array[TreeItem] = _tree.marked_rows()
	if root == null or picked.is_empty() or root in picked:
		return paths

	for item:TreeItem in picked:
		for file:TreeItem in _tree.files_under( item ):
			var path:String = _tree.row_path( file )
			if path != "" and path not in paths:
				var _added:bool = paths.append( path )

	return paths


# A click during a run must not change the rows the walk already took.
func _restore_locked() -> void:
	_restoring = true
	var picked:Array[TreeItem] = _tree.marked_rows()
	for marked:TreeItem in picked:
		marked.deselect( 0 )
	for path:String in _locked_paths:
		var item:TreeItem = _file_for_path( path )
		if item != null:
			item.select( 0 )
	_restoring = false

#endregion Selection


#region Status - Paint a row from a result the service already stored.
#MARK: Status
func                        __Status_________________              ()->void:pass
# │ ___ _        _
# │/ __| |_ __ _| |_ _  _ ___
# │\__ \  _/ _` |  _| || (_-<
# │|___/\__\__,_|\__|\_,_/__/
# ╰───────────────────────────

# The tree remembers the status even when the row has been filtered out.
func _store_status( path:String, kind_id:int, row:TR_Result, info_text:String ) -> void:
	var word:String = "FAILED"
	if row != null:
		word = TR_Result.label( row.status, row.runcode, info_text, row.phase_name() )
	var status:TestTree.Status = _tree_status( word )
	_tree.remember( path, kind_id, status, word )
	_tree.repaint_path( path )


# The color follows the status half. A phase failure is [code]SETUP FAILED[/code].
func _tree_status( word:String ) -> TestTree.Status:
	var token:String = word
	var space:int = word.rfind( " " )
	if space >= 0:
		token = word.substr( space + 1 )
	match token:
		"OK", "WARNING":
			return TestTree.Status.PASS
		"FAILED":
			return TestTree.Status.FAIL
		_:
			if TestTree.Status.keys().has( token ):
				var named:int = TestTree.Status[ token ]
				return named as TestTree.Status

	return TestTree.Status.FAIL


# A host result names a script path. The status needs the row that path built.
func _file_for_path( script_path:String ) -> TreeItem:
	var root:TreeItem = _tree.get_root()
	if root == null:
		return null
	for item:TreeItem in _tree.files_under( root ):
		if _tree.row_path( item ) == script_path:
			return item
	return null

#endregion Status

#region Folders - Case folders live on the options resource.
#MARK: Folders
func                        __Folders________________              ()->void:pass
# │ ___    _    _
# │| __|__| |__| |___ _ _ ___
# │| _/ _ \ / _` / -_) '_(_-<
# │|_|\___/_\__,_\___|_| /__/
# ╰───────────────────────────

# Case folders live on the options resource. A change reloads the service, which rebuilds this list.
func _listen_case_folders() -> void:
	_case_paths = TR_Opts.cases_roots()
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return

	_connect( opts.changed, _on_case_folders_changed, "opts" )

#endregion Folders
