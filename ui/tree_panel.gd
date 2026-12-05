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

const CaseInspector = preload("uid://co3xwim5wmd2w")
const TestTree = preload("uid://dvvnrjmjouxec")
const FilterRow = preload("uid://cntv0il6dxlmv")
const CaseSession = preload( "uid://blrcpfnrs606p" )
const CaseMenu = preload( "uid://bmxtuig6f1i7d" )
const TestRows = preload( "uid://dk7mtestrows1" )
const Service = preload( "uid://dmaf85hvsuhon" )

const TestDef = TestRows.TestDef
const Status = CaseSession.Status

# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

@onready var _filter:FilterRow = $FilterRow

@onready var _tree:TestTree = $Tree

@onready var _run_btn:Button = $Tools/Run

@onready var _run_kind:MenuButton = $Tools/RunKind

# Icon swapped off the Play button while a walk can be cancelled.
var _play_icon:Texture2D

# The dock assigns this in [method bind_service]. Empty falls back to the editor service.
var _service:Service = null

# Case folders last seen on the options resource. A change reloads the service.
var _case_paths:PackedStringArray = PackedStringArray()

# Halt check from the last [method launch].
var _should_halt:Callable = Callable()

# True while this panel is already launching.
var _busy:bool = false

# Walks inside process_selection. The menu counter can hit zero early.
var _walks:int = 0

# Cancel for this panel's walk. The case menu keeps its own halt flag.
var _halt_walk:bool = false

# TESTS_RUN play stops the next host after the first miss.
var _break_on_fail:bool = false
var _column_kind_id:int = -1
var _column_fail:String = ""
var _column_lines:PackedStringArray = PackedStringArray()

# Rows from the last discovery.
var _test_list:Array[TestDef]

# Same Run As menu as the FileSystem dock. Built on the first right-click.
var _run_menu:CaseMenu

# Popup from the last right-click. Replaced on the next one.
var _case_popup:PopupMenu

# File rows captured when Run As opened. EditorScript walks this list.
var _pending_rows:Array[TreeItem] = []


#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

## Selected row names. Empty means every row still on screen.
signal selection_changed( names:PackedStringArray )


#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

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

	_show_run_menu( paths, at, true )


func _on_case_popup_hide() -> void:
	if is_instance_valid( _case_popup ):
		_case_popup.queue_free()
	_case_popup = null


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
		push_error( "tree_panel._show_run_menu: hide connect failed (%s)" % error_string( err ) )
	return true


# The menu calls this for EditorScript. The rows are the ones from the click.
func _run_rows_as_editor( _paths:PackedStringArray ) -> bool:
	if _busy:
		return true

	_busy = true
	var stopped:bool = await launch_kind( CaseSession.Launch.EDITORSCRIPT, _pending_rows, _menu_halt )
	_busy = false
	return stopped


# Case folders live on the options resource. A change reloads the service, which rebuilds this list.
func _listen_case_folders() -> void:
	_case_paths = TR_Opts.cases_roots()
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null or opts.changed.is_connected( _on_case_folders_changed ):
		return

	var err:int = opts.changed.connect( _on_case_folders_changed )
	if err != OK:
		push_error( "tree_panel: opts connect failed (%s)" % error_string( err ) )


func _on_case_folders_changed() -> void:
	var paths:PackedStringArray = TR_Opts.cases_roots()
	if paths == _case_paths:
		return

	_case_paths = paths
	if is_instance_valid( _service ):
		_service.reload()


# The tree reports the collapsed rows. This panel keeps that list on the options resource.
func _on_tree_folded( paths:PackedStringArray ) -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return

	opts.tree_folded = paths


func _on_multi_selected( _item:TreeItem, _column:int, _selected:bool ) -> void:
	_emit_selection()


func _on_cell_selected() -> void:
	_emit_selection()


func _on_nothing_selected() -> void:
	_emit_selection()


func _emit_selection() -> void:
	selection_changed.emit( _selection_names() )


func _selection_names() -> PackedStringArray:
	var root:TreeItem = _tree.get_root()
	var picked:Array[TreeItem] = _tree.marked_rows()
	if root == null or picked.is_empty() or root in picked:
		return PackedStringArray()

	var names:PackedStringArray = PackedStringArray()
	for item:TreeItem in picked:
		var _added:bool = names.append( item.get_text( 0 ) )

	return names


func _on_filter_changed( pattern:String ) -> void:
	_tree.set_filter( TestTree.FILTER_TEXT, pattern )


func _exit_tree() -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts != null and opts.changed.is_connected( _on_case_folders_changed ):
		opts.changed.disconnect( _on_case_folders_changed )

	if CaseMenu.set_changed == _on_set_changed:
		CaseMenu.set_changed = Callable()

	if is_instance_valid( _run_kind ) \
	and _run_kind.get_popup().index_pressed.is_connected( _on_run_kind_index_pressed ):
		_run_kind.get_popup().index_pressed.disconnect( _on_run_kind_index_pressed )


func _bind_tools() -> void:
	if not _run_btn.pressed.is_connected( _on_run_pressed ):
		var run_err:int = _run_btn.pressed.connect( _on_run_pressed )
		if run_err != OK:
			push_error( "tree_panel: Run connect failed (%s)" % error_string( run_err ) )

	var reload_btn:Button = $Tools/Reload
	if not reload_btn.pressed.is_connected( _on_reload_pressed ):
		var reload_err:int = reload_btn.pressed.connect( _on_reload_pressed )
		if reload_err != OK:
			push_error( "tree_panel: Reload connect failed (%s)" % error_string( reload_err ) )

	var options_btn:Button = $Tools/Options
	if not options_btn.pressed.is_connected( _on_options_pressed ):
		var options_err:int = options_btn.pressed.connect( _on_options_pressed )
		if options_err != OK:
			push_error( "tree_panel: Options connect failed (%s)" % error_string( options_err ) )


func _on_run_pressed() -> void:
	var active:bool = walking()
	if active or CaseMenu.set_count > 0:
		var stopping:bool = cancelling() or CaseMenu.halt_set
		if stopping:
			return
		if active:
			request_halt()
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

	await launch( _checked_run_ids() )


func _on_set_changed( _active:bool ) -> void:
	_apply_run_button()


func _on_reload_pressed() -> void:
	if is_instance_valid( _service ):
		_service.reload()


func _on_options_pressed() -> void:
	if not Engine.is_editor_hint():
		return

	EditorInterface.inspect_object( TR_Opts.shared() )


func _on_run_kind_index_pressed( index:int ) -> void:
	var popup:PopupMenu = _run_kind.get_popup()
	popup.toggle_item_checked( index )
	_refresh_run_kind_title()
	set_run_kinds( _checked_run_ids() )
	_apply_run_button()


func _build_run_kinds() -> void:
	if _run_kind == null:
		return

	if not Engine.is_editor_hint():
		_run_kind.visible = false
		return

	var popup:PopupMenu = _run_kind.get_popup()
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
			push_error( "tree_panel._build_run_kinds: connect failed (%s)" % error_string( err ) )

	_refresh_run_kind_title()
	set_run_kinds( _checked_run_ids() )
	_apply_run_button()


func _add_run_kind( popup:PopupMenu, label:String, id:int, on:bool ) -> void:
	popup.add_item( label, id )
	var index:int = popup.get_item_index( id )
	popup.set_item_as_checkable( index, true )
	popup.set_item_checked( index, on )


func _refresh_run_kind_title() -> void:
	if _run_kind == null:
		return

	var labels:Array[String] = []
	var popup:PopupMenu = _run_kind.get_popup()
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

	var popup:PopupMenu = _run_kind.get_popup()
	for index:int in popup.item_count:
		if popup.is_item_checked( index ):
			ids.append( popup.get_item_id( index ) )

	return ids


# The command callback is not a coroutine. This is the hand-back.
func _release_run() -> void:
	if is_instance_valid( _service ):
		_service.is_running = false


func _apply_run_button() -> void:
	if not is_node_ready():
		return

	var active:bool = walking() or CaseMenu.set_count > 0
	var halting:bool = active and ( cancelling() or CaseMenu.halt_set )

	if _run_kind != null:
		_run_kind.disabled = active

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


## One file, one run kind. EditorScript walks the row. The other kinds launch.
func _on_run_requested( item:TreeItem, kind_id:int ) -> void:
	if _busy or CaseMenu.set_count > 0:
		return

	if not _tree.is_file_item( item ):
		return

	var files:Array[TreeItem] = [item]
	launch_kind.call_deferred( kind_id, files, _should_halt )


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _ready() -> void:
	_listen_case_folders()
	_should_halt = _halt_requested
	_play_icon = _run_btn.icon
	_bind_tools()
	_build_run_kinds()
	CaseMenu.set_changed = _on_set_changed
	_on_set_changed( CaseMenu.set_count > 0 )
	if not _filter.filter_changed.is_connected( _on_filter_changed ):
		var err:int = _filter.filter_changed.connect( _on_filter_changed )
		if err != OK:
			push_error( "tree_panel: filter_changed connect failed (%s)" % error_string( err ) )

	if not _tree.run_requested.is_connected( _on_run_requested ):
		@warning_ignore( "return_value_discarded" )
		_tree.run_requested.connect( _on_run_requested )
	if not _tree.context_menu_requested.is_connected( _on_context_menu_requested ):
		@warning_ignore( "return_value_discarded" )
		_tree.context_menu_requested.connect( _on_context_menu_requested )
	if not _tree.file_picked.is_connected( _on_file_picked ):
		@warning_ignore( "return_value_discarded" )
		_tree.file_picked.connect( _on_file_picked )
	if not _tree.fold_changed.is_connected( _on_tree_folded ):
		@warning_ignore( "return_value_discarded" )
		_tree.fold_changed.connect( _on_tree_folded )
	if not _tree.multi_selected.is_connected( _on_multi_selected ):
		var multi_err:int = _tree.multi_selected.connect( _on_multi_selected )
		if multi_err != OK:
			push_error( "tree_panel: multi_selected connect failed (%s)" % error_string( multi_err ) )
	if not _tree.cell_selected.is_connected( _on_cell_selected ):
		var cell_err:int = _tree.cell_selected.connect( _on_cell_selected )
		if cell_err != OK:
			push_error( "tree_panel: cell_selected connect failed (%s)" % error_string( cell_err ) )
	if not _tree.nothing_selected.is_connected( _on_nothing_selected ):
		var none_err:int = _tree.nothing_selected.connect( _on_nothing_selected )
		if none_err != OK:
			push_error( "tree_panel: nothing_selected connect failed (%s)" % error_string( none_err ) )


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

		if _service.selection_started.is_connected( _on_selection_started ):
			_service.selection_started.disconnect( _on_selection_started )

		if _service.selection_finished.is_connected( _on_selection_finished ):
			_service.selection_finished.disconnect( _on_selection_finished )

		if _service.results_cleared.is_connected( clear_run_marks ):
			_service.results_cleared.disconnect( clear_run_marks )

		if _service.tests_reloaded.is_connected( regenerate_tree ):
			_service.tests_reloaded.disconnect( regenerate_tree )

	_service = svc
	if not is_instance_valid( svc ):
		return

	var err:int = svc.test_started.connect( _on_test_started )
	if err != OK:
		push_error( "tree_panel: test_started connect failed (%s)" % error_string( err ) )
	var finished:int = svc.test_finished.connect( _on_test_finished )
	if finished != OK:
		push_error( "tree_panel: test_finished connect failed (%s)" % error_string( finished ) )
	var batched:int = svc.host_batch.connect( _on_host_batch )
	if batched != OK:
		push_error( "tree_panel: host_batch connect failed (%s)" % error_string( batched ) )
	var started:int = svc.selection_started.connect( _on_selection_started )
	if started != OK:
		push_error( "tree_panel: selection_started connect failed (%s)" % error_string( started ) )
	var ended:int = svc.selection_finished.connect( _on_selection_finished )
	if ended != OK:
		push_error( "tree_panel: selection_finished connect failed (%s)" % error_string( ended ) )
	var cleared:int = svc.results_cleared.connect( clear_run_marks )
	if cleared != OK:
		push_error( "tree_panel: results_cleared connect failed (%s)" % error_string( cleared ) )
	var reloaded:int = svc.tests_reloaded.connect( regenerate_tree )
	if reloaded != OK:
		push_error( "tree_panel: tests_reloaded connect failed (%s)" % error_string( reloaded ) )

	if is_node_ready():
		regenerate_tree()


## True while a selection walk still has a script in progress.
func walking() -> bool:
	return _walks > 0


## True after Cancel, while the current script is still finishing.
func cancelling() -> bool:
	return _walks > 0 and _halt_walk


## Stop after the script that is already running.
func request_halt() -> void:
	if _walks <= 0:
		return

	_halt_walk = true
	CaseMenu.halt_set = true


func _on_selection_started() -> void:
	_walks += 1
	CaseMenu.begin_set()


func _on_selection_finished( _stopped:bool ) -> void:
	_walks = maxi( _walks - 1, 0 )
	if _walks == 0:
		_halt_walk = false
	CaseMenu.end_set()


# Play and headless stop on the menu flag. Run sets this panel's flag.
func _halt_requested() -> bool:
	return _halt_walk or CaseMenu.halt_set


## Clear stored row results and the kind marks. Open folders stay.
func clear_run_marks() -> void:
	_clear_stored_results( _test_list )
	_tree.clear_marks()


func _clear_stored_results( defs:Array ) -> void:
	for def_v:Variant in defs:
		if not def_v is TestDef:
			continue

		var test_def:TestDef = def_v
		test_def.results.clear()
		_clear_stored_results( test_def.children )


func _on_test_started( path:String, _title:String, _description:String, _hooks:Dictionary ) -> void:
	_tree.remember( path, CaseSession.Launch.EDITORSCRIPT, TestTree.Mark.RUN )
	var item:TreeItem = _file_for_path( path )
	if item == null:
		return

	_tree.paint_kind( item, CaseSession.Launch.EDITORSCRIPT )
	_tree.set_status( item, TestTree.Status.INPROGRESS )


## Paths in the selection that can run as EditorScript.
func editor_paths() -> PackedStringArray:
	var paths:PackedStringArray = PackedStringArray()
	for item:TreeItem in _selection_files():
		if not _tree.is_file_item( item ):
			continue
		if not _tree.kind_allows( CaseSession.Launch.EDITORSCRIPT, item ):
			continue
		var _added:bool = paths.append( _tree.row_path( item ) )

	return paths


func row_path( item:TreeItem ) -> String:
	return _tree.row_path( item )


## Run every case on one host, then the next host.
## Cases that can share a process stay in one launch. [code]OWN_PROCESS[/code] stays alone.
## Stops when a result is not a pass. [param on_done] receives the text.
func run_play_set( paths:PackedStringArray, kind_ids:Array, on_done:Callable ) -> void:
	var lines:Array = []
	if _busy or CaseMenu.set_count > 0:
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
		var stopped:bool = await launch_kind( kind_id, files, _menu_halt )
		for line:String in _column_lines:
			lines.append( line )
		if not _column_fail.is_empty():
			_break_on_fail = false
			_busy = false
			_finish_play( on_done, "ERROR: TESTS_RUN play stopped\n" + "\n".join( lines ) )
			return
		if stopped:
			_break_on_fail = false
			_busy = false
			_finish_play( on_done, "ERROR: TESTS_RUN play cancelled" )
			return

	_break_on_fail = false
	_busy = false
	var done:String = "OK: TESTS_RUN play complete"
	if lines.size() > 0:
		done = "OK: TESTS_RUN play complete\n" + "\n".join( lines )
	_finish_play( on_done, done )


func _finish_play( on_done:Callable, text:String ) -> void:
	if is_instance_valid( _service ):
		_service.is_running = false
	if on_done.is_valid():
		on_done.call( text )


func _menu_halt() -> bool:
	return CaseMenu.halt_set


func _on_test_finished( path:String, row:TR_Result, info_text:String ) -> void:
	_mark_result( path, CaseSession.Launch.EDITORSCRIPT, row, info_text )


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
			text = "\n".join( PackedStringArray( row.output ) )
		_mark_result( path, kind_id, row, text )
	if _break_on_fail:
		_watch_column( kind_id, paths, _batch_rows( paths ) )


func _mark_result( path:String, kind_id:int, row:TR_Result, info_text:String ) -> void:
	var passed:bool = row != null and row.runcode != CaseSession.TEST_FAILED
	var mark:TestTree.Mark = TestTree.Mark.FAIL
	var status:TestTree.Status = TestTree.Status.FAILED
	if passed:
		mark = TestTree.Mark.OK
		status = TestTree.Status.OK
		if "warn" in info_text.to_lower():
			mark = TestTree.Mark.WARN
			status = TestTree.Status.WARNING
	_tree.remember( path, kind_id, mark )
	_tree.repaint_path( path )
	var item:TreeItem = _file_for_path( path )
	if item == null:
		return
	_tree.set_status( item, status )


func set_run_kinds( kind_ids:Array ) -> void:
	_tree.set_filter( TestTree.FILTER_KINDS, kind_ids )


## Launch the checked runs for the rows on screen.
## Outside the editor there is no run menu, so the selection runs as EditorScript.
func launch( kinds:Array, should_halt:Callable = Callable() ) -> void:
	if _busy:
		return
	_busy = true
	if not should_halt.is_valid():
		should_halt = _halt_requested
	_should_halt = should_halt
	if not Engine.is_editor_hint():
		if is_instance_valid( _service ):
			await _service.process_selection( editor_paths() )
		_busy = false
		return

	var files:Array[TreeItem] = _selection_files()
	if files.is_empty() or kinds.is_empty():
		_busy = false
		return

	for kind_v:Variant in kinds:
		var kind_id:int = kind_v
		if _halted( should_halt ):
			break
		if await launch_kind( kind_id, files, should_halt ):
			break
	_busy = false


## True when Cancel stopped this kind.
func launch_kind( kind_id:int, files:Array, should_halt:Callable ) -> bool:
	if not is_instance_valid( _service ):
		push_error( "tree_panel.launch_kind: TestRunnerService is missing" )
		return false

	if kind_id == CaseSession.Launch.EDITORSCRIPT:
		_on_selection_started()
		var editor_stopped:bool = await _walk_editor( files, should_halt )
		_on_selection_finished( editor_stopped )
		return editor_stopped

	var paths:PackedStringArray = _tree.paths_for_kind( kind_id, files )
	if paths.is_empty():
		return false

	_on_selection_started()
	for path:String in paths:
		_tree.remember( path, kind_id, TestTree.Mark.RUN )
		_tree.repaint_path( path )

	var stopped:bool = await _service.launch( kind_id, paths, Callable(), Callable(), should_halt )
	_on_selection_finished( stopped )
	return stopped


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
		await _service.process_test( _tree.row_path( item ) )
		if _break_on_fail and _column_missed( _tree.row_path( item ) ):
			return true

	return false


func _halted( should_halt:Callable ) -> bool:
	if not should_halt.is_valid():
		return false
	var stopped:Variant = should_halt.call()
	return stopped if stopped is bool else false


func regenerate_tree() -> void:
	_test_list = collect_tests()
	_tree.rebuild( _test_list )
	var opts:TR_Opts = TR_Opts.shared()
	var folded:PackedStringArray = PackedStringArray()
	if opts != null:
		folded = opts.tree_folded
	_tree.apply_folded( folded )
	_apply_list_filter()
	_emit_selection()


func collect_tests() -> Array[TestDef]:
	var tests:Array[TestDef] = []
	var cases_branch:TestDef = _cases_branch()
	if cases_branch != null:
		tests.append( cases_branch )
	return tests


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _apply_list_filter() -> void:
	_tree.apply_filters()


func _selection_files() -> Array[TreeItem]:
	return _tree.selected_files()


func _file_for_path( script_path:String ) -> TreeItem:
	var root:TreeItem = _tree.get_root()
	if root == null:
		return null
	for item:TreeItem in _tree.files_under( root ):
		if _tree.row_path( item ) == script_path:
			return item
	return null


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
		missing.runcode = CaseSession.TEST_FAILED
		missing.reason = "No result."
		rows.append( missing )
	return rows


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
			return


func _column_record( kind_id:int, path:String, row:TR_Result ) -> bool:
	var kind_name:String = _play_kind_name( kind_id )
	var passed:bool = row != null \
			and row.status == Status.PASS \
			and row.runcode == CaseSession.TEST_OK
	if not passed:
		_column_fail = "FAIL %s %s" % [ kind_name, _play_failure( row ) ]
		return true
	var _added:bool = _column_lines.append( "PASS %s %s" % [ kind_name, path ] )
	return false
