@tool
extends Tree

##[codeblock lang=text]
##│ _____       _     _____
##│|_   _|__ __| |_  |_   _| _ ___ ___
##│  | |/ -_|_-<  _|   | || '_/ -_) -_)
##│  |_|\___/__/\__|   |_||_| \___\___|
##╰──────────────────────────────────────
##[/codeblock]The test list. The panel rebuilds it and starts runs.
##
## Clicks come back as signals.

const CaseSession = preload("uid://blrcpfnrs606p")
const StrategySession = preload("uid://yfn2jm4gvf36")
const TestRows = preload( "test_rows.gd" )
const Icons = preload( "../res/icons.tres" )

const TestDef = TestRows.TestDef
const Status = CaseSession.Status
const RunHost = CaseSession.RunHost

const RUN_ICON_SIZE:Vector2i = Vector2i( 24, 24 )

## Name of the text filter in [member _filters].
const FILTER_TEXT:StringName = &"text"

## Name of the checked-run filter in [member _filters].
const FILTER_KINDS:StringName = &"kinds"

## FIXME Missing docstrings
enum Column { TEST, STATUS }

## FIXME Missing docstrings
enum RunKind { EDITORSCRIPT, PLAY, DEBUG, RELEASE, HEADLESS }

## Column order. Each value is a [enum CaseSession.Launch] id.
const RUN:Array[int] = [
	CaseSession.Launch.EDITORSCRIPT,
	CaseSession.Launch.PLAY_EDITOR,
	CaseSession.Launch.PLAY_DEBUG,
	CaseSession.Launch.PLAY_RELEASE,
	CaseSession.Launch.HEADLESS,
]


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# text is the filter-row pattern. kinds is the checked run ids.
var _filters:Dictionary = {}

# path -> TR_Case.Flags. Dropped on rebuild and when a case saves a new features mask.
var _row_flags:Dictionary[String, int] = {}

# path -> launch id -> Status. The run icon and the status column both read this.
var _kind_status:Dictionary = {}

# path -> launch id -> column text. A phase failure is the phase plus the status.
var _kind_text:Dictionary = {}

# Launch ids of the columns on screen, in [constant RUN] order.
var _shown_launches:Array[int] = []

# Header icons. Laid out once the tree has a size.
var _kind_headers:Array[TextureRect] = []

# Named textures this tree draws. Filled in _static_init.
static var _icons:Dictionary[StringName, Texture2D] = {}

# Launch id to the sized column texture. Filled in _static_init.
static var _launch_icons:Dictionary[int, Texture2D] = {}

# Deferred layout attempts while the header band has no width yet.
var _header_layout_waits:int = 0

# Extra layouts after the first successful one, so a late resize settles.
var _header_settle:int = 0

# Unfold and fold, in that order. Laid out on the Test header.
var _fold_buttons:Array[TextureButton] = []

# True while every branch is being opened or closed. The stripe runs once at the end.
var _folding:bool = false

# True while a filter opens rows. That does not count as a fold change.
var _hold_fold:bool = false


#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

## A run cell that has not run. [param kind_id] is the launch to start.
signal run_requested( item:TreeItem, kind_id:int )

## The clicked run is still going. The panel cancels it.
signal cancel_requested

## A finished run cell. [param path] and [param kind_id] name that run.
signal inspect_requested( path:String, kind_id:int )

## FIXME Missing docstring
signal context_menu_requested( item:TreeItem, at:Vector2 )

## FIXME Missing docstring
signal file_picked( item:TreeItem )

## Double-click on a case or a strategy. The panel opens that script.
signal script_requested( path:String )

## Collapsed row paths, after a fold the user made.
signal fold_changed( paths:PackedStringArray )


#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

# FIXME Missing docstring
func _on_gui_input( event:InputEvent ) -> void:
	if not event is InputEventMouseButton:
		return

	var click:InputEventMouseButton = event
	if not click.pressed:
		return

	var item:TreeItem = get_item_at_position( click.position )
	if item == null:
		return

	match click.button_index:
		# Raise the right click menu
		MOUSE_BUTTON_RIGHT:
			context_menu_requested.emit( item, click.global_position )
			accept_event()

		# A run cell runs, opens, or cancels. The name column selects the file.
		# A second click on a case or a strategy opens that script.
		MOUSE_BUTTON_LEFT when is_file_item( item ):
			var column:int = get_column_at_position( click.position )
			if column < Column.size():
				if click.double_click:
					var path:String = row_path( item )
					var scr:Script = _script_at( path )
					if CaseSession.is_case_script( scr ) \
					or StrategySession.is_strategy_script( scr ):
						script_requested.emit( path )
						accept_event()
					else:
						file_picked.emit( item )
				else:
					file_picked.emit( item )
			else:
				var slot:int = column - Column.size()
				if slot >= 0 and slot < _shown_launches.size():
					var launch_id:int = _shown_launches[ slot ]
					if kind_allows( launch_id, item ):
						_press_kind( item, launch_id )
						accept_event()


# FIXME Missing docstring
func _on_collapsed( _item:TreeItem ) -> void:
	if _folding \
	or _hold_fold:
		return
	_stripe_tree()
	fold_changed.emit( folded_paths() )


# FIXME Missing docstring
func _on_unfold() -> void:
	_fold_all( false )


# FIXME Missing docstring
func _on_fold() -> void:
	_fold_all( true )


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

# Textures are sized once when the script loads. Later reads are lookups.
static func _static_init() -> void:
	var sized:Array[StringName] = [
		&"UNFOLD_MORE",
		&"UNFOLD_LESS",
		&"FOLDER_OPEN",
		&"MINUS",
		&"CHECK",
		&"CLOSE",
	]
	for icon_name:StringName in sized:
		_icons[icon_name] = Icons.at_size( Icons.get_tex( icon_name ), RUN_ICON_SIZE )

	_icons[&"FILE_CODE"] = Icons.get_tex( &"FILE_CODE" )
	_icons[&"CHECKLIST"] = Icons.get_tex( &"CHECKLIST" )

	var launch_names:Dictionary[int, StringName] = {
		CaseSession.Launch.EDITORSCRIPT: &"SCRIPT_TEXT_PLAY",
		CaseSession.Launch.PLAY_EDITOR: &"PLAY_BOX_EDIT_OUTLINE",
		CaseSession.Launch.PLAY_DEBUG: &"BUG_PLAY",
		CaseSession.Launch.PLAY_RELEASE: &"MOVIE_PLAY",
		CaseSession.Launch.HEADLESS: &"COG_PLAY",
	}
	for launch:int in launch_names:
		_launch_icons[launch] = Icons.at_size( Icons.get_tex( launch_names[launch] ), RUN_ICON_SIZE )


# FIXME Missing docstring
func _ready() -> void:
	_listen( gui_input, _on_gui_input )
	_listen( resized, _layout_kind_headers )
	_listen( item_collapsed, _on_collapsed )
	_sync_shown_launches()
	_ensure_kind_headers()
	_ensure_fold_buttons()
	if is_part_of_edited_scene():
		_show_edit_samples()


# FIXME Missing docstring
func _notification( what:int ) -> void:
	if what != NOTIFICATION_THEME_CHANGED \
	or not is_node_ready():
		return

	_fit_result_columns()
	_layout_kind_headers()
	_stripe_tree()


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## Store one filter and show the rows that pass the whole set.
## [param key] is [constant FILTER_TEXT] or [constant FILTER_KINDS].
func set_filter( key:StringName, value:Variant ) -> void:
	_filters[key] = value
	apply_filters()
	if key != FILTER_KINDS:
		return

	_configure_run_columns()
	var root:TreeItem = get_root()
	if root != null:
		_relock_items( root )
		_repaint_files( root )
	_header_settle = 0
	_layout_kind_headers.call_deferred()


## Show the rows that pass the stored filters.
## An empty kind list hides runnable rows in the editor.
func apply_filters() -> void:
	var root:TreeItem = get_root()
	if root == null:
		return

	_hold_fold = true
	var _shown:bool = _filter_item( root, _list_glob( str( _filters.get( FILTER_TEXT, "" ) ) ) )
	_hold_fold = false
	_stripe_tree()


## Drop cached host marks so a saved [method TR_Case._features] mask is read again.
func drop_kind_cache() -> void:
	_row_flags.clear()


## Collapsed row paths. The root uses its title. Other rows use [method row_path].
func folded_paths() -> PackedStringArray:
	var found:Array[String] = []
	var root:TreeItem = get_root()
	if root != null:
		_collect_folded( root, found )

	return PackedStringArray( found )


## Close the rows named in [param paths]. Every other row opens.
func apply_folded( paths:PackedStringArray ) -> void:
	var want:Dictionary = {}
	for path:String in paths:
		want[ path ] = true

	_folding = true
	var root:TreeItem = get_root()
	if root != null:
		_apply_folded_item( root, want )
	_folding = false
	_stripe_tree()


#region List - Replace the tree and read which files are picked.
#MARK: List
func                        __List___________________              ()->void:pass
# │ _    _    _
# │| |  (_)__| |_
# │| |__| (_-<  _|
# │|____|_/__/\__|
# ╰────────────────

## Replace the rows with [param defs]. Marks already stored stay.
func rebuild( defs:Array ) -> void:
	drop_kind_cache()
	clear()

	_configure_run_columns()
	_header_settle = 0
	_layout_kind_headers.call_deferred()

	var top:TreeItem = create_item()
	top.set_text( 0, "Tests" )
	_lock_result_columns( top )
	var root_item:TreeItem = get_root()
	for def:Variant in defs:
		if def is TestDef:
			var branch:TestDef = def
			_add_folder_branch( branch, root_item )


## FIXME Missing docstring
func is_file_item( item:TreeItem ) -> bool:
	var meta:Variant = item.get_metadata( 0 )
	return meta is TestDef and str( item.get_text( 0 ) ).ends_with( ".gd" )


## FIXME Missing docstring
func row_path( item:TreeItem ) -> String:
	var meta:Variant = item.get_metadata( 0 )
	if not meta is TestDef:
		return ""

	var test_def:TestDef = meta
	if is_file_item( item ):
		return test_def.folder_path.path_join( item.get_text( 0 ) )

	return test_def.folder_path


## FIXME Missing docstring
func files_under( item:TreeItem ) -> Array[TreeItem]:
	var out:Array[TreeItem] = []
	if not item.visible:
		return out

	if is_file_item( item ):
		out.append( item )

	for child:TreeItem in item.get_children():
		out.append_array( files_under( child ) )

	return out


## Rows whose cells are selected. Empty when nothing is marked.
func marked_rows() -> Array[TreeItem]:
	var picked:Array[TreeItem] = []
	var marked:TreeItem = get_next_selected( null )
	while marked != null:
		picked.append( marked )
		marked = get_next_selected( marked )

	return picked


## FIXME Missing docstring
func selected_files() -> Array[TreeItem]:
	var files:Array[TreeItem] = []
	var root:TreeItem = get_root()
	if root == null:
		return files

	var picked:Array[TreeItem] = marked_rows()
	if picked.is_empty() \
	or root in picked:
		picked = root.get_children()

	for item:TreeItem in picked:
		if not is_instance_valid( item ):
			continue

		files.append_array( files_under( item ) )

	return files

#endregion List


#region Launch - Which files a run kind may start.
#MARK: Launch
func                        __Launch_________________              ()->void:pass
# │ _                      _
# │| |   __ _ _  _ _ _  __| |_
# │| |__/ _` | || | ' \/ _| ' \
# │|____\__,_|\_,_|_||_\__|_||_|
# ╰──────────────────────────────

## EditorScript runs a script the editor can construct. Other hosts use [method CaseSession.launch_allows].
func kind_allows( kind_id:int, item:TreeItem ) -> bool:
	var path:String = row_path( item )
	if path.is_empty():
		return false

	var scr:Script = _script_at( path )
	var flags:int = 0
	if CaseSession.is_case_script( scr ) \
	or StrategySession.is_strategy_script( scr ):
		flags = _flags_of( path, scr )

	if CaseSession.launch_defs[ kind_id ].host == RunHost.EDITOR:
		if not ResourceLoader.exists( path ):
			return true

		if scr == null \
		or not scr.is_tool() \
		or not scr.can_instantiate():
			return false

		# Play-only cases stand a region on the played panel.
		if (flags & TR_Case.Flags.PLAY_ONLY) != 0:
			return false

		# The dock tree is not the game. Main-scene cases run on a play of that scene.
		if (flags & TR_Case.Flags.NEEDS_MAIN_SCENE) != 0 \
		and not CaseSession.scene_is_main( get_tree() ):
			return false

		return true

	return CaseSession.launch_allows( kind_id, scr, flags )


## FIXME Missing docstring
func paths_for_kind( kind_id:int, files:Array[TreeItem] ) -> PackedStringArray:
	var paths:Array[String] = []
	for file_item:TreeItem in files:
		if not is_instance_valid( file_item ):
			continue

		if not kind_allows( kind_id, file_item ):
			continue

		var path:String = row_path( file_item )
		if path.is_empty():
			continue

		paths.append( path )

	return PackedStringArray( paths )


## FIXME Missing docstring
func case_paths_of( files:Array[TreeItem] ) -> PackedStringArray:
	var paths:Array[String] = []
	for file_item:TreeItem in files:
		if not is_instance_valid( file_item ):
			continue

		var path:String = row_path( file_item )
		if not CaseSession.is_case_path( path ):
			continue

		paths.append( path )

	return PackedStringArray( paths )

#endregion Launch


#region Status - Store a status and paint the row.
#MARK: Status
func                        __Status_________________              ()->void:pass
# │ ___ _        _
# │/ __| |_ __ _| |_ _  _ ___
# │\__ \  _/ _` |  _| || (_-<
# │|___/\__\__,_|\__|\_,_/__/
# ╰───────────────────────────

## Drop every stored status and repaint the rows.
func clear_status() -> void:
	_kind_status.clear()
	_kind_text.clear()
	var root:TreeItem = get_root()
	if root == null:
		return
	_repaint_files( root )


## Drop the stored status for one script and repaint that row.
func forget( path:String ) -> void:
	if path == "":
		return

	var _dropped_status:bool = _kind_status.erase( path )
	var _dropped_text:bool = _kind_text.erase( path )

	repaint_path( path )


## Store one launch's status. [param text] is the column word once that launch has finished.
func remember(
		path:String,
		host_id:int,
		status:Status = Status.PENDING,
		text:String = "" ) -> void:
	if path == "":
		return

	var words:Dictionary = {}
	if _kind_status.has( path ):
		words = _kind_status[path]
	words[ host_id ] = status
	_kind_status[path] = words
	if status == Status.PENDING or status == Status.INPROGRESS:
		return

	var labels:Dictionary = {}
	if _kind_text.has( path ):
		labels = _kind_text[path]
	if text == "":
		text = status_text( status )
	labels[ host_id ] = text
	_kind_text[path] = labels


## FIXME Missing docstring
func paint_kind( item:TreeItem, host_id:int ) -> void:
	if item == null or _column_for_launch( host_id ) < 0:
		return

	_set_run_button( item, host_id, _stored_status( row_path( item ), host_id ) )


## FIXME Missing docstring
func repaint_path( path:String ) -> void:
	var item:TreeItem = _file_by_path( path )
	if item == null:
		return

	_paint_run_cells( item )


## FIXME Missing docstring
func set_status( item:TreeItem, status:Status = Status.PENDING, text:String = "" ) -> void:
	if item == null:
		return

	if text == "":
		text = status_text( status )
	item.set_text( Column.STATUS, text )
	item.set_tooltip_text( Column.STATUS, text )
	item.clear_custom_color( 0 )
	if status == Status.PENDING:
		item.clear_custom_color( Column.STATUS )
		return

	item.set_custom_color( Column.STATUS, _status_color( status ) )


## FIXME Missing docstring
func status_text( status:Status ) -> String:
	return TR_Result.word( status )


#endregion Status

#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

# The stored status for this cell chooses run, cancel, or the inspector.
func _press_kind( item:TreeItem, launch_id:int ) -> void:
	var path:String = row_path( item )
	var status:Status = _stored_status( path, launch_id )
	if status == Status.INPROGRESS:
		cancel_requested.emit()
		return

	if status == Status.PENDING:
		run_requested.emit( item, launch_id )
		return

	inspect_requested.emit( path, launch_id )


# FIXME Missing docstring
func _listen( sig:Signal, method:Callable ) -> void:
	if sig.is_connected( method ):
		return

	var err:int = sig.connect( method )
	if err != OK:
		push_error( "test_tree: connect failed (%s)" % error_string( err ) )


# Checked runs, in [constant RUN] order. Before the menu chooses, every run is shown.
func _sync_shown_launches() -> void:
	var shown:Array[int] = []
	if not Engine.is_editor_hint() or not _filters.has( FILTER_KINDS ):
		for launch:int in RUN:
			shown.append( launch )
		_shown_launches = shown
		return

	var checked:Array = _filter_kinds()
	for launch:int in RUN:
		var on:bool = false
		for id:Variant in checked:
			if id == launch:
				on = true
				break
		if on:
			shown.append( launch )
	_shown_launches = shown


# The tree column for [param launch_id]. Negative when that run is not on screen.
func _column_for_launch( launch_id:int ) -> int:
	for slot:int in _shown_launches.size():
		if _shown_launches[ slot ] == launch_id:
			return Column.size() + slot

	return -1


# Build the run columns from [member _shown_launches]. Marks stay keyed by launch id.
func _configure_run_columns() -> void:
	_sync_shown_launches()
	columns = Column.size() + _shown_launches.size()
	scroll_horizontal_enabled = true
	set_column_title( Column.TEST, "Test" )
	set_column_expand( Column.TEST, true )
	set_column_title( Column.STATUS, "Status" )
	set_column_expand( Column.STATUS, false )
	set_column_clip_content( Column.STATUS, true )
	for slot:int in _shown_launches.size():
		var column:int = Column.size() + slot
		var launch_id:int = _shown_launches[ slot ]
		set_column_title( column, "" )
		set_column_title_tooltip_text( column, CaseSession.launch_defs[ launch_id ].name )
		set_column_expand( column, false )
		set_column_clip_content( column, false )
	_fit_result_columns()
	_ensure_kind_headers()


#region Headers - Kind icons and fold buttons on the title band.
#MARK: Headers
func                        __Headers________________              ()->void:pass
# │ _  _             _
# │| || |___ __ _ __| |___ _ _ ___
# │| __ / -_) _` / _` / -_) '_(_-<
# │|_||_\___\__,_\__,_\___|_| /__/
# ╰────────────────────────────────

# FIXME Missing docstring
func _ensure_kind_headers() -> void:
	var same:bool = _kind_headers.size() == _shown_launches.size()
	if same:
		for slot:int in _shown_launches.size():
			var current:TextureRect = _kind_headers[ slot ]
			if current.get_meta( &"launch", -1 ) != _shown_launches[ slot ]:
				same = false
				break
	if same:
		return

	for old:TextureRect in _kind_headers:
		if is_instance_valid( old ):
			old.free()
	_kind_headers.clear()
	for slot:int in _shown_launches.size():
		var launch_id:int = _shown_launches[ slot ]
		var rect := TextureRect.new()
		rect.name = "KindHeader%d" % launch_id
		rect.set_meta( &"launch", launch_id )
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rect.texture = _launch_icons[ launch_id ]
		add_child( rect )
		_kind_headers.append( rect )


# FIXME Missing docstring
func _layout_kind_headers() -> void:
	if _kind_headers.size() != _shown_launches.size():
		return

	if get_column_width( Column.TEST ) <= 1:
		if _header_layout_waits < 8:
			_header_layout_waits += 1
			_layout_kind_headers.call_deferred()
		return

	_header_layout_waits = 0
	var panel:StyleBox = get_theme_stylebox( &"panel" )
	var top:float = 0.0
	var left:float = 0.0
	if panel != null:
		top = panel.get_margin( SIDE_TOP )
		left = panel.get_margin( SIDE_LEFT )
	var scroll:Vector2 = get_scroll()
	var band_h:float = 24.0
	var root:TreeItem = get_root()
	if root != null:
		var row:Rect2 = get_item_area_rect( root, 0 )
		if row.position.y > top + RUN_ICON_SIZE.y:
			band_h = row.position.y - top
	var x:float = left - scroll.x
	for column:int in Column.size():
		x += get_column_width( column )
	for slot:int in _shown_launches.size():
		var rect:TextureRect = _kind_headers[ slot ]
		var width:int = get_column_width( Column.size() + slot )
		rect.visible = true
		var gap:float = get_theme_constant( &"h_separation" )
		var pad_left:float = get_theme_constant( &"inner_item_margin_left" )
		var pad_right:float = get_theme_constant( &"inner_item_margin_right" )
		var box_x:float = x + gap + pad_left
		var box_w:float = width - gap - pad_left - pad_right
		rect.position = Vector2(
				box_x + ( box_w - RUN_ICON_SIZE.x ) * 0.5,
				top + ( band_h - RUN_ICON_SIZE.y ) * 0.5
		)
		rect.size = Vector2( RUN_ICON_SIZE )
		x += width
	_layout_fold_buttons( top, left, scroll, band_h )
	if _header_settle < 2:
		_header_settle += 1
		_layout_kind_headers.call_deferred()


# FIXME Missing docstring
func _ensure_fold_buttons() -> void:
	if _fold_buttons.size() == 2:
		return
	for old:TextureButton in _fold_buttons:
		if is_instance_valid( old ):
			old.queue_free()

	_fold_buttons.clear()
	_fold_buttons.append( _fold_button( "Unfold", _icons[&"UNFOLD_MORE"], "Unfold all", _on_unfold ) )
	_fold_buttons.append( _fold_button( "Fold", _icons[&"UNFOLD_LESS"], "Fold all", _on_fold ) )


# FIXME Missing docstring
func _fold_button( node_name:String, texture:Texture2D, tip:String, method:Callable ) -> TextureButton:
	var button := TextureButton.new()
	button.name = node_name
	button.texture_normal = texture
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	button.tooltip_text = tip
	button.custom_minimum_size = Vector2( RUN_ICON_SIZE )
	button.focus_mode = Control.FOCUS_NONE
	var err:int = button.pressed.connect( method )
	if err != OK:
		push_error( "test_tree._fold_button: connect failed (%s)" % error_string( err ) )
	add_child( button )
	return button


# FIXME Missing docstring
func _layout_fold_buttons( top:float, left:float, scroll:Vector2, band_h:float ) -> void:
	if _fold_buttons.size() != 2:
		return

	var gap:float = 2.0
	var edge:float = 4.0
	var width:float = get_column_width( Column.TEST )
	var fold_x:float = left - scroll.x + width - edge - RUN_ICON_SIZE.x
	var unfold_x:float = fold_x - gap - RUN_ICON_SIZE.x
	var y:float = top + ( band_h - RUN_ICON_SIZE.y ) * 0.5
	_fold_buttons[0].position = Vector2( unfold_x, y )
	_fold_buttons[1].position = Vector2( fold_x, y )
	for button:TextureButton in _fold_buttons:
		button.size = Vector2( RUN_ICON_SIZE )

#endregion Headers


#region Columns - Minimum widths for Test, Status, and the run columns.
#MARK: Columns
func                        __Columns________________              ()->void:pass
# │  ___     _
# │ / __|___| |_  _ _ __  _ _  ___
# │| (__/ _ \ | || | '  \| ' \(_-<
# │ \___\___/_|\_,_|_|_|_|_||_/__/
# ╰────────────────────────────────

# FIXME Missing docstring
func _text_px( text:String, font:Font, font_size:int ) -> int:
	if font == null:
		return text.length() * 8

	return ceili( font.get_string_size( text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size ).x )


# FIXME Missing docstring
func _column_pad( icon_width:int ) -> int:
	var outline:int = get_theme_constant( &"outline_size" )
	var inner:int = get_theme_constant( &"inner_item_margin_left" ) \
			+ get_theme_constant( &"inner_item_margin_right" )
	var separation:int = get_theme_constant( &"h_separation" )
	var extra:int = outline * 2 + inner + separation
	if icon_width <= 0:
		return extra

	return extra + icon_width + get_theme_constant( &"button_margin" )


# FIXME Missing docstring
func _widest_px( words:Array[String] ) -> int:
	var body_font:Font = get_theme_font( &"font" )
	var body_size:int = get_theme_font_size( &"font_size" )
	var title_font:Font = get_theme_font( &"title_button_font" )
	var title_size:int = get_theme_font_size( &"title_button_font_size" )
	var widest:int = 0
	for word:String in words:
		widest = maxi( widest, _text_px( word, body_font, body_size ) )
		widest = maxi( widest, _text_px( word, title_font, title_size ) )

	return widest


# FIXME Missing docstring
func _fit_result_columns() -> void:
	var title_words:Array[String] = [ "Test" ]
	var fold_room:int = RUN_ICON_SIZE.x * 2 + 6
	set_column_custom_minimum_width( Column.TEST, _widest_px( title_words ) + fold_room + _column_pad( 0 ) )
	# Phase labels are longer than these words. The column clips them.
	var body_font:Font = get_theme_font( &"font" )
	var body_size:int = get_theme_font_size( &"font_size" )
	var status_px:int = _text_px(
			"Status",
			get_theme_font( &"title_button_font" ),
			get_theme_font_size( &"title_button_font_size" ) )
	for key:String in Status.keys():
		var named:int = Status[ key ]
		status_px = maxi(
				status_px,
				_text_px( TR_Result.word( named as Status ), body_font, body_size ) )
	status_px = maxi( status_px, _text_px( "WARNING", body_font, body_size ) )
	set_column_custom_minimum_width( Column.STATUS, status_px + _column_pad( 0 ) )
	var run_width:int = get_theme_constant( &"h_separation" ) \
			+ get_theme_constant( &"inner_item_margin_left" ) \
			+ get_theme_constant( &"inner_item_margin_right" ) \
			+ RUN_ICON_SIZE.x

	for slot:int in _shown_launches.size():
		set_column_custom_minimum_width( Column.size() + slot, run_width )

#endregion Columns


#region Rows - Build folder and file rows, then find one.
#MARK: Rows
func                        __Rows___________________              ()->void:pass
# │ ___
# │| _ \_____ __ _____
# │|   / _ \ V  V (_-<
# │|_|_\___/\_/\_//__/
# ╰────────────────────

## Rows while this node is the scene open in the editor.
func _show_edit_samples() -> void:
	var folder := TestDef.new()
	folder.name = "Examples"
	folder.folder_path = "res://examples"
	#folder.test_scripts = [ "one.gd", "two.gd" ]
	rebuild( [ folder ] )

	var root:TreeItem = get_root()
	if root == null:
		return

	var files:Array[TreeItem] = files_under( root )
	if not files.is_empty():
		var first:TreeItem = files[0]
		remember( row_path( first ), CaseSession.Launch.EDITORSCRIPT, Status.OK )
		paint_kind( first, CaseSession.Launch.EDITORSCRIPT )
		set_status( first, Status.OK )

	if files.size() > 1:
		var second:TreeItem = files[1]
		remember( row_path( second ), CaseSession.Launch.EDITORSCRIPT, Status.FAIL )
		paint_kind( second, CaseSession.Launch.EDITORSCRIPT )
		set_status( second, Status.FAIL )

	_stripe_tree()


# FIXME Missing docstring
func _add_folder_branch( test_def:TestDef, parent_item:TreeItem ) -> void:
	var folder_item:TreeItem = parent_item.create_child()
	folder_item.set_text( 0, test_def.name )
	folder_item.set_metadata( 0, test_def )
	_lock_result_columns( folder_item )
	folder_item.set_icon( 0, _icons[&"FOLDER_OPEN"] )
	folder_item.set_icon_max_width( 0, RUN_ICON_SIZE.x )
	_add_folder_contents( test_def, folder_item )


# FIXME Missing docstring
func _add_folder_contents( test_def:TestDef, parent_item:TreeItem ) -> void:
	for child_v:Variant in test_def.children:
		if child_v is TestDef:
			var child_def:TestDef = child_v
			_add_folder_branch( child_def, parent_item )

	for file:String in test_def.test_scripts:
		_add_file_row( test_def, file, parent_item )


# FIXME Missing docstring
func _add_file_row( test_def:TestDef, filename:String, parent_item:TreeItem ) -> void:
	var item:TreeItem = parent_item.create_child()
	item.set_metadata( 0, test_def )
	item.set_text( 0, filename )
	var icon_name:StringName = &"FILE_CODE"
	if StrategySession.is_strategy_path( test_def.folder_path.path_join( filename ) ):
		icon_name = &"CHECKLIST"

	item.set_icon( 0, _icons[icon_name] )
	item.set_icon_max_width( 0, RUN_ICON_SIZE.x )
	_lock_result_columns( item )
	item.set_expand_right( Column.STATUS, false )
	item.set_text_overrun_behavior( Column.STATUS, TextServer.OVERRUN_TRIM_ELLIPSIS )
	_paint_run_cells( item )


# FIXME Missing docstring
# A rebuilt column list adds cells. Those cells do not select.
func _relock_items( item:TreeItem ) -> void:
	_lock_result_columns( item )
	for child:TreeItem in item.get_children():
		_relock_items( child )


func _lock_result_columns( item:TreeItem ) -> void:
	for column:int in range( Column.STATUS, columns ):
		item.set_selectable( column, false )
		item.set_text_alignment( column, HORIZONTAL_ALIGNMENT_CENTER )


# FIXME Missing docstring
func _file_by_path( path:String ) -> TreeItem:
	var root:TreeItem = get_root()
	if root == null:
		return null
	return _file_by_path_under( root, path )


# FIXME Missing docstring
func _file_by_path_under( item:TreeItem, path:String ) -> TreeItem:
	if is_file_item( item ) and row_path( item ) == path:
		return item

	for child:TreeItem in item.get_children():
		var found:TreeItem = _file_by_path_under( child, path )
		if found != null:
			return found

	return null


# The resource at [param path], when it is a script.
func _script_at( path:String ) -> Script:
	var loaded:Resource = load( path )
	if loaded is Script:
		return loaded

	return null


# _features() is static, so the mask is read without constructing the case.
func _flags_of( path:String, scr:Script ) -> int:
	if _row_flags.has( path ):
		return _row_flags[path]

	var flags:int = CaseSession.script_features( scr )
	_row_flags[path] = flags
	return flags

#endregion Rows


#region Filter - Show rows by name and by the checked run kinds.
#MARK: Filter
func                        __Filter_________________              ()->void:pass
# │ ___ _ _ _
# │| __(_) | |_ ___ _ _
# │| _|| | |  _/ -_) '_|
# │|_| |_|_|\__\___|_|
# ╰──────────────────────

# Checked run ids. Empty hides runnable rows in the editor.
func _filter_kinds() -> Array:
	var got:Variant = _filters.get( FILTER_KINDS, [] )
	if got is Array:
		return got

	var none:Array = []
	return none


# FIXME Missing docstring
func _list_glob( needle:String ) -> String:
	var text:String = needle.strip_edges()
	if text.is_empty():
		return ""

	if text.contains( "*" ) or text.contains( "?" ):
		return text

	return "*%s*" % text


# FIXME Missing docstring
func _filter_item( item:TreeItem, glob:String ) -> bool:
	if item == get_root():
		var any_child:bool = false
		for child:TreeItem in item.get_children():
			any_child = _filter_item( child, glob ) or any_child
		item.visible = true
		return any_child

	if is_file_item( item ):
		var named:bool = glob.is_empty() or item.get_text( 0 ).matchn( glob )
		var allowed:bool = named and _host_allows( item )
		item.visible = allowed
		return allowed

	if not glob.is_empty() and item.get_text( 0 ).matchn( glob ):
		var named_hit:bool = _filter_branch_hosts( item )
		item.visible = named_hit
		if named_hit:
			item.collapsed = false
		return named_hit

	var child_hit:bool = false
	for child:TreeItem in item.get_children():
		child_hit = _filter_item( child, glob ) or child_hit

	item.visible = child_hit
	if child_hit and not glob.is_empty():
		item.collapsed = false

	return child_hit


# FIXME Missing docstring
func _filter_branch_hosts( folder:TreeItem ) -> bool:
	var any_child:bool = false
	for child:TreeItem in folder.get_children():
		if is_file_item( child ):
			var allowed:bool = _host_allows( child )
			child.visible = allowed
			any_child = any_child or allowed
			continue

		var sub:bool = _filter_branch_hosts( child )
		child.visible = sub
		if sub:
			child.collapsed = false
		any_child = any_child or sub

	return any_child


# FIXME Missing docstring
func _host_allows( item:TreeItem ) -> bool:
	if not Engine.is_editor_hint():
		return true

	var editor_checked:bool = false
	for kind_id:int in _filter_kinds():
		if CaseSession.launch_defs[ kind_id ].host == RunHost.EDITOR:
			editor_checked = true
			continue

		if kind_allows( kind_id, item ):
			return true

	return editor_checked

#endregion Filter


#region Fold - Open or close every branch.
#MARK: Fold
func                        __Fold___________________              ()->void:pass
# │ ___    _    _
# │| __|__| |__| |
# │| _/ _ \ / _` |
# │|_|\___/_\__,_|
# ╰────────────────

# FIXME Missing docstring
func _fold_all( collapsed:bool ) -> void:
	var root:TreeItem = get_root()
	if root == null:
		return

	_folding = true
	root.collapsed = false
	for child:TreeItem in root.get_children():
		_fold_branch( child, collapsed )

	_folding = false
	_stripe_tree()
	fold_changed.emit( folded_paths() )


# FIXME Missing docstring
func _fold_branch( item:TreeItem, collapsed:bool ) -> void:
	item.collapsed = collapsed
	for child:TreeItem in item.get_children():
		_fold_branch( child, collapsed )


# FIXME Missing docstring
func _fold_key( item:TreeItem ) -> String:
	if item == get_root():
		return item.get_text( 0 )

	return row_path( item )


# FIXME Missing docstring
func _collect_folded( item:TreeItem, found:Array[String] ) -> void:
	var key:String = _fold_key( item )
	if item.collapsed and not key.is_empty():
		found.append( key )
	for child:TreeItem in item.get_children():
		_collect_folded( child, found )


# FIXME Missing docstring
func _apply_folded_item( item:TreeItem, want:Dictionary ) -> void:
	var key:String = _fold_key( item )
	if not key.is_empty():
		item.collapsed = want.has( key )
	for child:TreeItem in item.get_children():
		_apply_folded_item( child, want )

#endregion Fold


#region Stripe - Tint visible rows.
#MARK: Stripe
func                        __Stripe_________________              ()->void:pass
# │ ___ _       _
# │/ __| |_ _ _(_)_ __  ___
# │\__ \  _| '_| | '_ \/ -_)
# │|___/\__|_| |_| .__/\___|
# ╰──────────────|_|─────────

# FIXME Missing docstring
func _stripe_tree() -> void:
	var root:TreeItem = get_root()
	if root == null:
		return
	var tint:Color = get_theme_color( &"stripe" )
	var index:Array[int] = [0]
	_stripe_item( root, tint, index )


# FIXME Missing docstring
func _stripe_item( item:TreeItem, tint:Color, index:Array[int] ) -> void:
	if not item.visible:
		return
	var n:int = index[0]
	index[0] = n + 1
	if n % 2 == 1:
		for column:int in columns:
			item.set_custom_bg_color( column, tint )
	else:
		for column:int in columns:
			item.clear_custom_bg_color( column )
	if item.collapsed:
		return
	for child:TreeItem in item.get_children():
		_stripe_item( child, tint, index )

#endregion Stripe


#region Results - Paint the stored mark and the status word.
#MARK: Results
func                        __Results________________              ()->void:pass
# │ ___             _ _
# │| _ \___ ____  _| | |_ ___
# │|   / -_|_-< || | |  _(_-<
# │|_|_\___/__/\_,_|_|\__/__/
# ╰───────────────────────────

# FIXME Missing docstring
func _repaint_files( item:TreeItem ) -> void:
	if is_file_item( item ):
		_paint_run_cells( item )
	for child:TreeItem in item.get_children():
		_repaint_files( child )


# FIXME Missing docstring
func _paint_run_cells( item:TreeItem ) -> void:
	var path:String = row_path( item )
	var packed:Dictionary = _status_pack( path )
	var packed_status:Status = packed[&"status"]
	var packed_text:String = str( packed[&"text"] )
	set_status( item, packed_status, packed_text )
	for launch_id:int in _shown_launches:
		_set_run_button( item, launch_id, _stored_status( path, launch_id ) )


# Running wins. Otherwise the column shows the strongest finished word.
func _status_pack( path:String ) -> Dictionary:
	var any:bool = false
	var running:bool = false
	var shown:Status = Status.OK
	var shown_text:String = status_text( Status.OK )
	var shown_rank:int = _status_rank( Status.OK )
	if _kind_status.has( path ):
		var row:Dictionary = _kind_status[path]
		for kind:Variant in row.keys():
			var word:Status = _stored_status( path, kind )
			if word == Status.PENDING:
				continue

			any = true
			if word == Status.INPROGRESS:
				running = true
				continue

			var rank:int = _status_rank( word )
			if rank < shown_rank:
				shown = word
				shown_text = _stored_text( path, kind, word )
				shown_rank = rank

	if running:
		return {
			&"status": Status.INPROGRESS,
			&"text": status_text( Status.INPROGRESS ),
		}

	if not any:
		return {
			&"status": Status.PENDING,
			&"text": status_text( Status.PENDING ),
		}

	return { &"status": shown, &"text": shown_text }



# The status remembered for this kind. Missing means it has not run.
func _stored_status( path:String, kind:Variant ) -> Status:
	if _kind_status.has( path ):
		var words:Dictionary = _kind_status[path]
		if words.has( kind ):
			var stored:Variant = words[kind]
			if stored is int:
				var code:int = stored
				return code as Status

	return Status.PENDING



# Column text for this kind. A missing label falls back to the status name.
func _stored_text( path:String, kind:Variant, status:Status ) -> String:
	if _kind_text.has( path ):
		var labels:Dictionary = _kind_text[path]
		if labels.has( kind ):
			return str( labels[kind] )

	return status_text( status )



# Lower is the word the column keeps when several kinds have finished.
func _status_rank( status:Status ) -> int:
	match status:
		Status.CANCELLED:
			return 0
		Status.TIMEOUT:
			return 1
		Status.REFUSED:
			return 2
		Status.FAIL:
			return 3
		Status.PASS, Status.OK:
			return 4
		_:
			return 5



# FIXME Missing docstring
func _set_run_button( item:TreeItem, launch_id:int, status:Status ) -> void:
	var column:int = _column_for_launch( launch_id )
	if column < 0:
		return

	var tip:String = CaseSession.launch_defs[ launch_id ].name
	if not kind_allows( launch_id, item ):
		var minus:Texture2D = _icons[&"MINUS"]
		if minus == null:
			item.set_cell_mode( column, TreeItem.CELL_MODE_STRING )
			item.set_text( column, "-" )
			return
		var unavailable:String = "%s is not available for this test" % tip
		_put_icon( item, column, minus, unavailable, Color( 1, 1, 1, 0.5 ) )
		return

	var tex:Texture2D = _launch_icons[ launch_id ]
	var color:Color = Color( 1, 1, 1, 0.45 )
	var shown:String = _stored_text( row_path( item ), launch_id, status )
	var kind_name:String = tip
	tip = "Open %s" % kind_name
	match status:
		Status.OK, Status.PASS:
			tex = _icons[&"CHECK"]
			color = _status_color( status )
			if shown == "WARNING":
				color = get_theme_color( &"result_warning" )
		Status.INPROGRESS:
			color = _status_color( status )
			tip = "Cancel %s" % kind_name
		Status.PENDING:
			tip = "Run %s" % kind_name
		_:
			tex = _icons[&"CLOSE"]
			color = _status_color( status )
	if tex == null:
		return
	_put_icon( item, column, tex, tip, color )


# Cell icon, centered in the column the stripe already paints.
func _put_icon( item:TreeItem, column:int, tex:Texture2D, tip:String, color:Color ) -> void:
	while item.get_button_count( column ) > 0:
		item.erase_button( column, 0 )
	item.set_cell_mode( column, TreeItem.CELL_MODE_ICON )
	item.set_text( column, "" )
	item.set_icon( column, tex )
	item.set_icon_max_width( column, RUN_ICON_SIZE.x )
	item.set_icon_modulate( column, color )
	item.set_tooltip_text( column, tip )


# FIXME Missing docstring
func _status_color( status:Status ) -> Color:
	match status:
		Status.OK, Status.PASS:
			return get_theme_color( &"result_ok" )
		Status.INPROGRESS:
			return get_theme_color( &"result_progress" )
		Status.PENDING:
			return get_theme_color( &"font_color" )
	return get_theme_color( &"result_failed" )

#endregion Results
