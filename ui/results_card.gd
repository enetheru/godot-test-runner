@tool
extends PanelContainer

##[codeblock lang=text]
##│ ___             _ _         ___             _
##│| _ \___ ____  _| | |_ ___  / __|__ _ _ _ __| |
##│|   / -_|_-< || | |  _(_-< | (__/ _` | '_/ _` |
##│|_|_\___/__/\_,_|_|\__/__/  \___\__,_|_| \__,_|
##╰─────────────────────────────────────────────────
##[/codeblock]Results Card
##
## Description.
##[br][br]
## More detail…
#[br][color=goldenrod]TODO[/color]:

const PlayVariant = preload("uid://cyi5moua4b0el")
const CaseSession = preload( "uid://blrcpfnrs606p" )
const Icons = preload( "res://addons/enetheru.test-runner/res/icons.tres" )
const LaunchReport = preload( "res://addons/enetheru.test-runner/ui/launch_report.gd" )
const Run = preload( "results_run.gd" )

const ICON_SIZE:Vector2i = Vector2i( 24, 24 )
const SHEET_GAP:float = 4.0

# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# Card title. [method set_title] stores it.
var _title:String

# Text from TR_Case._description.
var _description_body:String = ""

# res:// path of the case. Shown with the description.
var _script_path:String = ""

# True while the path and description are open under the header.
var _description_open:bool = false

# True while a text block is being measured, so the resize it causes does not measure again.
var _fitting:bool = false

# Launch id to the sized row texture. Filled in _static_init.
static var _launch_icons:Dictionary[StringName, Texture2D] = {}

# CLOSE and DEBUG_RERUN at row size. Filled in _static_init.
static var _icons:Dictionary[StringName, Texture2D] = {}

# Status line. Assigned when the card is ready.
@onready var _label:RichTextLabel = %Label

# Script path under the header. Hidden until the header is opened.
@onready var _path_label:RichTextLabel = $Elements/Path

# Description under the path. Hidden until the header is opened.
@onready var _description:RichTextLabel = $Elements/Description

# Launch names stay put. Child buttons scroll beside the status.
@onready var _sheet:Control = $Elements/Sheet
@onready var _launch:Control = $Elements/Sheet/Launch
@onready var _run_view:Control = $Elements/Sheet/RunView
@onready var _origin:Control = $Elements/Sheet/RunView/Origin
@onready var _hbar:HScrollBar = $Elements/Sheet/HScroll

# Placed from one set of row heights, so the two sides stay level.
# Set once a sheet has been built. [method _layout_sheet] waits for it.
var _sheet_built:bool = false
var _launch_rows:Array[Control] = []
var _cell_rows:Array = []
# Empty cell above the launch names, level with the child headings.
var _corner:Control = null
# One heading per child column. A strategy uses the child name.
var _headings:Array[Label] = []
var _laying_out:bool = false

# Launch ids in the order their first run arrived.
var _kind_order:Array[int] = []

# kind id -> the current run of that launch.
var _kind_runs:Dictionary = {}

# The run most recently added. Hooks and the finish fill this one.
var _last_run:Run = null


#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

## The header was clicked. Shift sets [param additive] so the tree adds this case.
signal chosen( additive:bool )

## The run button on a launch type. [param kind_id] is the launch to repeat for this case.
signal kind_run( path:String, kind_id:int )

## The run button while that launch is still going. The open job stops.
signal run_cancel

## Remove was pressed. The list drops this card.
signal removed


#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

func _on_header_input( event:InputEvent ) -> void:
	if not event is InputEventMouseButton:
		return
	var click:InputEventMouseButton = event
	if not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	var additive:bool = click.shift_pressed
	chosen.emit( additive )
	if additive or not _has_extra():
		accept_event()
		return
	_description_open = not _description_open
	_path_label.visible = _description_open and _script_path != ""
	_description.visible = _description_open and _description_body != ""
	_paint_header()
	_queue_refit()
	accept_event()


# Remove drops this card from the results list.
func _on_remove_pressed() -> void:
	removed.emit()


## [param meta] is [code]res://path[/code] or [code]res://path:line[/code].
func _on_path_meta( meta:Variant ) -> void:
	var link := str( meta )
	var path:String = link
	var line:int = 1
	var parts:PackedStringArray = link.rsplit( ":", true, 1 )
	if parts.size() == 2 and parts[0].begins_with( "res://" ) and parts[1].is_valid_int():
		path = parts[0]
		line = parts[1].to_int()
	elif not link.begins_with( "res://" ):
		return
	if not Engine.is_editor_hint():
		return
	var opened:Resource = load( path )
	if opened is Script:
		var scr:Script = opened
		EditorInterface.edit_script( scr, line, 0, true )


func _on_sheet_scroll( value:float ) -> void:
	_origin.position.x = -value


func _on_run_wheel( event:InputEvent ) -> void:
	if not _hbar.visible or not event is InputEventMouseButton:
		return
	var click:InputEventMouseButton = event
	if click.button_index == MOUSE_BUTTON_WHEEL_UP:
		_hbar.value -= 48.0
	elif click.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_hbar.value += 48.0


# A running launch cancels the open job. An idle one asks to run again.
func _on_kind_run( kind_id:int ) -> void:
	if _kind_running( kind_id ):
		run_cancel.emit()
		return

	kind_run.emit( _script_path, kind_id )


func _on_launch_input( event:InputEvent, kind_id:int ) -> void:
	if not event is InputEventMouseButton:
		return
	var click:InputEventMouseButton = event
	if not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	_open_launch( kind_id )


# A run cell opens that run in the inspector.
func _on_run_chosen( _kind_id:int, run:Run ) -> void:
	if not Engine.is_editor_hint():
		return

	_inspect_run( run )


# A child button opens that child's report.
func _on_child_chosen( child:TR_Result ) -> void:
	if not Engine.is_editor_hint():
		return

	var run:Run = Run.new()
	run.take( child )
	var logged:String = "\n".join( TR_Result.plain( child.output ) )
	run.output_text = logged
	run.status = TR_Result.label( child.status, child.runcode, logged, child.phase_name() )
	var title:String = child.title if child.title != "" else child.path.get_file()
	run.report = RunReport.from_run( child.path, title, run )
	EditorInterface.inspect_object( run.report, "", true )


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

# Textures are sized once when the script loads. Later reads are lookups.
static func _static_init() -> void:
	var launch_names:Array[StringName] = [
		&"SCRIPT_TEXT_PLAY",
		&"PLAY_BOX_EDIT_OUTLINE",
		&"BUG_PLAY",
		&"MOVIE_PLAY",
		&"COG_PLAY",
	]
	for icon_name:StringName in launch_names:
		_launch_icons[ icon_name ] = Icons.at_size( Icons.get_tex( icon_name ), ICON_SIZE )

	var sized:Array[StringName] = [ &"CLOSE", &"DEBUG_RERUN" ]
	for icon_name:StringName in sized:
		_icons[icon_name] = Icons.at_size( Icons.get_tex( icon_name ), ICON_SIZE )


func _ready() -> void:
	# fit_content with wrapping off reports the whole line as the minimum
	# width. The split then cannot leave the test tree enough room.
	_allow_shrink( _label )
	_allow_shrink( _path_label )
	_allow_shrink( _description )
	if not resized.is_connected( _refit_text ):
		@warning_ignore("return_value_discarded")
		resized.connect( _refit_text )
	if not _label.gui_input.is_connected( _on_header_input ):
		@warning_ignore( "return_value_discarded" )
		_label.gui_input.connect( _on_header_input )
	if not _path_label.meta_clicked.is_connected( _on_path_meta ):
		@warning_ignore( "return_value_discarded" )
		_path_label.meta_clicked.connect( _on_path_meta )
	if not _sheet.resized.is_connected( _layout_sheet ):
		@warning_ignore( "return_value_discarded" )
		_sheet.resized.connect( _layout_sheet )
	if not _hbar.value_changed.is_connected( _on_sheet_scroll ):
		@warning_ignore( "return_value_discarded" )
		_hbar.value_changed.connect( _on_sheet_scroll )
	if not _run_view.gui_input.is_connected( _on_run_wheel ):
		@warning_ignore( "return_value_discarded" )
		_run_view.gui_input.connect( _on_run_wheel )

	var remove_btn:Button = $Elements/HBoxContainer/Remove
	remove_btn.tooltip_text = "Remove this result."
	_fit_remove_icon()
	if not remove_btn.pressed.is_connected( _on_remove_pressed ):
		@warning_ignore( "return_value_discarded" )
		remove_btn.pressed.connect( _on_remove_pressed )

	# The 2D view has no run yet. A stand-in shows the path, the description, and a tab panel.
	# A card the dock builds is not the scene being edited, so this stays off in real use.
	if is_part_of_edited_scene():
		_show_editor_sample()



func _notification( what:int ) -> void:
	if what != NOTIFICATION_THEME_CHANGED \
	or not is_node_ready():
		return

	_fit_remove_icon()


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## Box a hook fills from [method TR_Hook._card]. The latest run owns it.
func hook_slot() -> Control:
	var run:Run = _latest_run()
	if run == null:
		return null
	return run.hook_slot()


## The current execution of [param kind_id]. The previous one of that launch is dropped.
func add_run( kind_id:int ) -> Run:
	var run:Run = Run.new()
	run.kind_id = kind_id
	run.hooks = VBoxContainer.new()
	run.hooks.visible = false
	add_child( run.hooks )
	# Words and the rerun icon update in place. A new row still builds the grid.
	run.refresh = _paint_sheet
	if not _kind_order.has( kind_id ):
		_kind_order.append( kind_id )
	for old:Run in _runs_for( kind_id ):
		if old.hooks != null:
			old.hooks.queue_free()
			old.hooks = null
	var list:Array[Run] = []
	list.append( run )
	_kind_runs[ kind_id ] = list
	_last_run = run
	_sheet.visible = true
	_rebuild()
	return run


## Open the newest run of [param kind_id] in the inspector.
func open_latest( kind_id:int ) -> void:
	if not Engine.is_editor_hint():
		return

	var runs:Array[Run] = _runs_for( kind_id )
	if runs.is_empty():
		return

	_inspect_run( runs[ runs.size() - 1 ] )


## The report for [param run], created on the first request.
func open_report( run:Run ) -> RunReport:
	if run.report == null:
		run.report = RunReport.new()
		var launch_name:String = CaseSession.launch_def( run.kind_id ).name
		run.report.begin( _script_path, launch_name )
	return run.report


func set_title( new_title:String ) -> void:
	_title = new_title
	_paint_header()
	_queue_refit()


## Store [param text] and keep the extra block closed. The header opens it.
func set_description( text:String ) -> void:
	_description_body = text.strip_edges()
	_close_extra()
	_description.clear()
	if _description_body != "":
		_description.append_text( _description_body )
	_paint_header()
	_queue_refit()


## Case path stored for the tree mark. Empty until [method set_script_path].
func script_path() -> String:
	return _script_path


## Blue for a marked case. Orange for the case that was clicked last.
func set_view( selected:bool, active:bool ) -> void:
	var kind:StringName = &"ResultCard"
	if selected and active:
		kind = &"ResultCardSelectedActive"
	elif active:
		kind = &"ResultCardActive"
	elif selected:
		kind = &"ResultCardSelected"
	theme_type_variation = kind


## Store the case [param path] with the description. The header opens it.
func set_script_path( path:String ) -> void:
	_script_path = path.strip_edges()
	_close_extra()
	_path_label.clear()
	if _script_path != "":
		var tint:String = _bb_color( _path_label.get_theme_color( &"default_color" ) )
		_path_label.append_text( "[url=\"%s\"][color=%s]%s[/color][/url]" % [ _script_path, tint, _script_path ] )
	_paint_header()
	_queue_refit()


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _close_extra() -> void:
	_description_open = false
	_path_label.visible = false
	_description.visible = false


func _has_extra() -> bool:
	return _script_path != "" or _description_body != ""


func _paint_header() -> void:
	_label.clear()
	if _has_extra():
		_label.add_text( "▾ " if _description_open else "▸ " )
	if _title != "":
		_label.add_text( _title )
	if _has_extra():
		_label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	else:
		_label.mouse_default_cursor_shape = Control.CURSOR_ARROW


# The header cross matches the title font. The run icons stay at 24.
func _fit_remove_icon() -> void:
	var remove_btn:Button = $Elements/HBoxContainer/Remove
	var title_px:int = _label.get_theme_font_size( &"normal_font_size" )
	if title_px <= 0:
		title_px = 16

	remove_btn.icon = Icons.at_size( Icons.get_tex( &"CLOSE" ), Vector2i( title_px, title_px ) )


# Wrapping is on and fit_content is off, so a long line is not a minimum width.
# The height is measured from the width the card was actually given.
# The block itself does not scroll. The result list scrolls the whole card.
func _allow_shrink( label:RichTextLabel ) -> void:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.fit_content = false
	label.scroll_active = false
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	# Width must stay free. The scene's line height stays until a real measure replaces it.
	label.custom_minimum_size.x = 0


func _queue_refit() -> void:
	if not is_node_ready():
		return
	_refit_text.call_deferred()


func _refit_text() -> void:
	if _fitting:
		return

	_fitting = true
	_fit_block( _label )
	if _path_label.visible:
		_fit_block( _path_label )
	if _description.visible:
		_fit_block( _description )
	_fitting = false


func _fit_block( label:RichTextLabel ) -> void:
	var host:Control = label.get_parent() as Control
	var width:float = host.size.x if host != null else size.x
	if host is HBoxContainer:
		var row_box:HBoxContainer = host
		var gap:float = row_box.get_theme_constant( &"separation" )
		for child:Node in row_box.get_children():
			if child == label or not child is Control:
				continue
			var sibling:Control = child
			width -= sibling.get_combined_minimum_size().x + gap
	if width <= 1.0:
		return

	# get_content_height uses the label's own width. Give it the card width, and
	# keep a line of height so an empty rect does not report a zero title.
	var measured:Vector2 = label.size
	var probe_h:float = measured.y
	if probe_h < 1.0:
		probe_h = label.custom_minimum_size.y
	if probe_h < 1.0:
		probe_h = 23.0
	label.size = Vector2( width, probe_h )
	var height:float = label.get_content_height()
	label.size = measured
	if height <= 1.0:
		var font:Font = label.get_theme_font( &"normal_font" )
		var font_size:int = label.get_theme_font_size( &"normal_font_size" )
		var lines:int = maxi( label.get_paragraph_count(), 1 )
		if font != null and font_size > 0:
			height = font.get_height( font_size ) * float( lines )
	if height <= 1.0:
		return

	# Glyph height leaves out the normal style. A one-line title is clipped
	# once the card is wide enough that the line no longer wraps.
	var box:StyleBox = label.get_theme_stylebox( &"normal" )
	if box != null:
		height += box.get_minimum_size().y

	if not is_equal_approx( label.custom_minimum_size.y, height ) \
	or label.custom_minimum_size.x != 0.0:
		label.custom_minimum_size = Vector2( 0, height )

	# A leftover scroll offset draws the block above its rect and cuts off the tail.
	label.scroll_to_line( 0 )


func _show_editor_sample() -> void:
	if not _kind_order.is_empty():
		return

	set_title( "Case title" )
	set_description( "What this case checks." )
	set_script_path( "res://cases/example.gd" )
	_description_open = true
	_path_label.visible = true
	_description.visible = true
	_paint_header()
	var first:Run = add_run( CaseSession.launch_id_for_host( PlayVariant.HostMode.EDITOR ) )
	var failed:TR_Result = TR_Result.new()
	failed.title = "one.gd"
	failed.status = CaseSession.Status.FAIL
	failed.runcode = FAILED
	var passed:TR_Result = TR_Result.new()
	passed.title = "two.gd"
	passed.status = CaseSession.Status.PASS
	passed.runcode = OK
	first.children.append( failed )
	first.children.append( passed )
	first.set_content( "FAILED", "Sample log line." )
	var play:Run = add_run( CaseSession.launch_id_for_host( PlayVariant.HostMode.PLAY ) )
	play.set_content( "OK", "" )


func _bb_color( color:Color ) -> String:
	return "#" + color.to_html( false )


func _latest_run() -> Run:
	return _last_run


# Status text and the rerun icon already have controls. A new row or a new child builds the grid.
# One read of each launch fills the shape check and the buttons.
func _paint_sheet() -> void:
	var count:int = _kind_order.size()
	var shown:Array[Run] = []
	var running:Array[bool] = []
	@warning_ignore("return_value_discarded")
	shown.resize( count )
	@warning_ignore("return_value_discarded")
	running.resize( count )
	for row_index:int in count:
		var runs:Array[Run] = _runs_for( _kind_order[ row_index ] )
		var current:Run = null
		var open:bool = false
		for run:Run in runs:
			current = run
			if run.running:
				open = true
		shown[ row_index ] = current
		running[ row_index ] = open

	if not _same_shape( shown ):
		_rebuild()
		return

	for index:int in _headings.size():
		_headings[ index ].text = _column_heading( index )

	for row_index:int in count:
		var launch_row:Control = _launch_rows[ row_index ]
		var run:Run = shown[ row_index ]
		var status_button:Button = launch_row.get_node_or_null( "Status" ) as Button
		if status_button != null and run != null:
			status_button.text = run.cell_text()
		var rerun:Button = launch_row.get_node_or_null( "Rerun" ) as Button
		if rerun != null:
			_set_rerun( rerun, running[ row_index ] )

	_match_widths()
	_layout_sheet()


# The buttons on screen are the launch rows and the child cells for these runs.
func _same_shape( shown:Array[Run] ) -> bool:
	if not _sheet_built or _launch_rows.size() != shown.size() or _cell_rows.size() != shown.size():
		return false

	var width:int = 0
	for run:Run in shown:
		if run != null:
			width = maxi( width, run.children.size() )

	if _headings.size() != width:
		return false

	for row_index:int in shown.size():
		var cells:Array = _cell_rows[ row_index ]
		if cells.size() != width:
			return false
		var run:Run = shown[ row_index ]
		var expect:int = 0 if run == null else run.children.size()
		var buttons:int = 0
		for cell:Control in cells:
			if cell is Button:
				buttons += 1
		if buttons != expect:
			return false

	return true


func _column_count() -> int:
	var width:int = 0
	for kind_id:int in _kind_order:
		var current:Run = _current_run( kind_id )
		if current != null:
			width = maxi( width, current.children.size() )

	return width


# A strategy child names the column. A child with no name keeps the run number.
func _column_heading( index:int ) -> String:
	for kind_id:int in _kind_order:
		var run:Run = _current_run( kind_id )
		if run == null or index >= run.children.size():
			continue
		var child:TR_Result = run.children[ index ]
		if child.title != "":
			return child.title
		if child.path != "":
			return child.path.get_file()

	return str( index + 1 )


# Names share one width. Status words share another, measured from the text they show now.
func _match_widths() -> void:
	for launch_row:Control in _launch_rows:
		var name_button:Button = launch_row.get_node_or_null( "Name" ) as Button
		if name_button != null:
			name_button.custom_minimum_size = Vector2( 0.0, name_button.custom_minimum_size.y )
		var status_button:Button = launch_row.get_node_or_null( "Status" ) as Button
		if status_button != null:
			status_button.custom_minimum_size = Vector2( 0.0, status_button.custom_minimum_size.y )

	var name_w:float = 0.0
	var status_w:float = 0.0
	for launch_row:Control in _launch_rows:
		var name_button:Button = launch_row.get_node_or_null( "Name" ) as Button
		if name_button != null:
			name_w = maxf( name_w, name_button.get_combined_minimum_size().x )
		var status_button:Button = launch_row.get_node_or_null( "Status" ) as Button
		if status_button != null:
			status_w = maxf( status_w, status_button.get_combined_minimum_size().x )

	for launch_row:Control in _launch_rows:
		var wide_name:Button = launch_row.get_node_or_null( "Name" ) as Button
		if wide_name != null:
			wide_name.custom_minimum_size = Vector2( name_w, wide_name.custom_minimum_size.y )
		var wide_status:Button = launch_row.get_node_or_null( "Status" ) as Button
		if wide_status != null:
			wide_status.custom_minimum_size = Vector2( status_w, wide_status.custom_minimum_size.y )


# One set of row heights places the launch names and the child buttons.
func _rebuild() -> void:
	_clear( _launch )
	_clear( _origin )
	_sheet_built = true
	_launch_rows = []
	_cell_rows = []
	_headings = []
	_corner = null

	var width:int = _column_count()
	if width > 0:
		_corner = Control.new()
		_launch.add_child( _corner )
		for index:int in width:
			var heading:Label = Label.new()
			heading.text = _column_heading( index )
			heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_origin.add_child( heading )
			_headings.append( heading )

	for kind_id:int in _kind_order:
		var launch_row:Control = _launch_cell( kind_id )
		_launch.add_child( launch_row )
		_launch_rows.append( launch_row )
		var cells:Array[Control] = []
		var shown:Run = _current_run( kind_id )
		var count:int = 0
		if shown != null:
			count = shown.children.size()
			for child:TR_Result in shown.children:
				var cell:Control = _child_cell( child )
				_origin.add_child( cell )
				cells.append( cell )
		var pad:int = width - count
		for _i:int in pad:
			var blank:Control = Control.new()
			_origin.add_child( blank )
			cells.append( blank )
		_cell_rows.append( cells )

	_match_widths()
	_layout_sheet()


# The launch row and the child buttons share these heights. The bar sits under the buttons.
func _layout_sheet() -> void:
	if _laying_out or not _sheet_built:
		return
	_laying_out = true

	var launch_w:float = 0.0
	if _corner != null:
		launch_w = maxf( launch_w, _corner.get_combined_minimum_size().x )
	for row:Control in _launch_rows:
		launch_w = maxf( launch_w, row.get_combined_minimum_size().x )

	var col_count:int = 0
	if not _cell_rows.is_empty():
		var first:Array = _cell_rows[ 0 ]
		col_count = first.size()
	var col_w:PackedFloat32Array = PackedFloat32Array()
	var _col_resize:int = col_w.resize( col_count )
	for index:int in col_count:
		var column_w:float = 0.0
		if index < _headings.size():
			column_w = _headings[ index ].get_combined_minimum_size().x
		for row_index:int in _cell_rows.size():
			var cells:Array = _cell_rows[ row_index ]
			if index < cells.size():
				var cell:Control = cells[ index ]
				column_w = maxf( column_w, cell.get_combined_minimum_size().x )
		col_w[ index ] = column_w

	var row_h:PackedFloat32Array = PackedFloat32Array()
	var _row_resize:int = row_h.resize( _launch_rows.size() )
	for row_index:int in _launch_rows.size():
		var height:float = _launch_rows[ row_index ].get_combined_minimum_size().y
		var cells:Array = _cell_rows[ row_index ]
		for cell:Control in cells:
			height = maxf( height, cell.get_combined_minimum_size().y )
		row_h[ row_index ] = height

	var header_h:float = 0.0
	if not _headings.is_empty():
		if _corner != null:
			header_h = _corner.get_combined_minimum_size().y
		for heading:Label in _headings:
			header_h = maxf( header_h, heading.get_combined_minimum_size().y )

	var runs_w:float = 0.0
	for column_w:float in col_w:
		runs_w += column_w
	if col_count > 1:
		runs_w += SHEET_GAP * float( col_count - 1 )

	var body_h:float = header_h
	for height:float in row_h:
		body_h += height
	if _launch_rows.size() > 0:
		body_h += SHEET_GAP * float( _launch_rows.size() )
	if header_h > 0.0 and _launch_rows.size() > 0:
		body_h += SHEET_GAP

	var sheet_w:float = _sheet.size.x
	if sheet_w < launch_w:
		sheet_w = launch_w
	var view_w:float = maxf( sheet_w - launch_w - SHEET_GAP, 0.0 )
	var overflow:bool = runs_w > view_w + 0.5
	var bar_h:float = _hbar.get_combined_minimum_size().y if overflow else 0.0
	_sheet.custom_minimum_size = Vector2( launch_w, body_h + bar_h )

	var y:float = 0.0
	if header_h > 0.0 and _corner != null:
		_corner.position = Vector2( 0, 0 )
		_corner.size = Vector2( launch_w, header_h )
		y = header_h + SHEET_GAP
	for row_index:int in _launch_rows.size():
		var launch_row:Control = _launch_rows[ row_index ]
		launch_row.position = Vector2( 0, y )
		launch_row.size = Vector2( launch_w, row_h[ row_index ] )
		y += row_h[ row_index ] + SHEET_GAP

	_run_view.position = Vector2( launch_w + SHEET_GAP, 0 )
	_run_view.size = Vector2( view_w, body_h )
	_origin.position = Vector2( -_hbar.value, 0 )
	_origin.size = Vector2( runs_w, body_h )

	var x:float = 0.0
	for index:int in col_count:
		var cell_y:float = 0.0
		if header_h > 0.0 and index < _headings.size():
			_headings[ index ].position = Vector2( x, 0 )
			_headings[ index ].size = Vector2( col_w[ index ], header_h )
			cell_y = header_h + SHEET_GAP
		for row_index:int in _cell_rows.size():
			var cells:Array = _cell_rows[ row_index ]
			if index < cells.size():
				var cell:Control = cells[ index ]
				cell.position = Vector2( x, cell_y )
				cell.size = Vector2( col_w[ index ], row_h[ row_index ] )
			cell_y += row_h[ row_index ] + SHEET_GAP
		x += col_w[ index ] + SHEET_GAP

	_hbar.visible = overflow
	if overflow:
		_hbar.position = Vector2( launch_w + SHEET_GAP, body_h )
		_hbar.size = Vector2( view_w, bar_h )
		_hbar.max_value = runs_w
		_hbar.page = view_w
		var limit:float = maxf( runs_w - view_w, 0.0 )
		if _hbar.value > limit:
			_hbar.set_value_no_signal( limit )
			_origin.position.x = -limit
	else:
		_hbar.set_value_no_signal( 0.0 )
		_origin.position.x = 0.0

	_laying_out = false


func _clear( box:Node ) -> void:
	while box.get_child_count() > 0:
		var child:Node = box.get_child( 0 )
		box.remove_child( child )
		child.free()


# A running launch cancels. An idle one asks to run again.
func _set_rerun( rerun:Button, running:bool ) -> void:
	rerun.tooltip_text = "Cancel the run that is open." if running else "Run this type again."
	rerun.icon = _icons[&"CLOSE"] if running else _icons[&"DEBUG_RERUN"]


func _launch_cell( kind_id:int ) -> HBoxContainer:
	var row:HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override( &"separation", 4 )
	var icon:TextureRect = TextureRect.new()
	icon.custom_minimum_size = Vector2( ICON_SIZE )
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var icon_name:StringName = CaseSession.launch_icon( CaseSession.variant_by_id( kind_id ) )
	if _launch_icons.has( icon_name ):
		icon.texture = _launch_icons[ icon_name ]
	icon.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var icon_err:int = icon.gui_input.connect( _on_launch_input.bind( kind_id ) )
	if icon_err != OK:
		push_error( "results_card: icon connect failed (%s)" % error_string( icon_err ) )
	var name_button:Button = Button.new()
	name_button.name = "Name"
	name_button.text = CaseSession.launch_def( kind_id ).name
	name_button.flat = true
	name_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_button.focus_mode = Control.FOCUS_NONE
	name_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var name_err:int = name_button.pressed.connect( _open_launch.bind( kind_id ) )
	if name_err != OK:
		push_error( "results_card: launch connect failed (%s)" % error_string( name_err ) )
	var rerun:Button = Button.new()
	rerun.name = "Rerun"
	rerun.custom_minimum_size = Vector2( ICON_SIZE )
	rerun.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rerun.focus_mode = Control.FOCUS_NONE
	_set_rerun( rerun, _kind_running( kind_id ) )
	var rerun_err:int = rerun.pressed.connect( _on_kind_run.bind( kind_id ) )
	if rerun_err != OK:
		push_error( "results_card: rerun connect failed (%s)" % error_string( rerun_err ) )
	row.add_child( icon )
	row.add_child( name_button )
	row.add_child( rerun )
	var run:Run = _current_run( kind_id )
	if run != null:
		var status_button:Button = _run_cell( kind_id, run )
		status_button.name = "Status"
		row.add_child( status_button )
	return row


func _run_cell( kind_id:int, run:Run ) -> Button:
	var cell:Button = Button.new()
	cell.text = run.cell_text()
	cell.focus_mode = Control.FOCUS_NONE
	cell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var err:int = cell.pressed.connect( _on_run_chosen.bind( kind_id, run ) )
	if err != OK:
		push_error( "results_card: cell connect failed (%s)" % error_string( err ) )
	return cell


# One child of the strategy. The button is the status word, with no phase.
func _child_cell( child:TR_Result ) -> Button:
	var cell:Button = Button.new()
	var logged:String = "\n".join( TR_Result.plain( child.output ) )
	cell.text = TR_Result.label( child.status, child.runcode, logged )
	if child.path != "":
		cell.tooltip_text = child.path
	cell.focus_mode = Control.FOCUS_NONE
	cell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var err:int = cell.pressed.connect( _on_child_chosen.bind( child ) )
	if err != OK:
		push_error( "results_card: child connect failed (%s)" % error_string( err ) )
	return cell


func _inspect_run( run:Run ) -> void:
	if run.report == null:
		var launch_name:String = CaseSession.launch_def( run.kind_id ).name
		run.report = RunReport.from_run( _script_path, launch_name, run )
	EditorInterface.inspect_object( run.report, "", true )


# The launch name opens a count of the runs already on that row.
func _open_launch( kind_id:int ) -> void:
	if not Engine.is_editor_hint():
		return

	var report:LaunchReport = LaunchReport.new()
	report.case_path = _script_path
	report.launch = CaseSession.launch_def( kind_id ).name
	var rows:Array[Run] = _runs_for( kind_id )
	report.runs = rows.size()
	for run:Run in rows:
		match run.status_word():
			"OK":
				report.passed += 1
			"FAILED":
				report.failed += 1
			_:
				report.other += 1
	report.resource_name = report.launch
	EditorInterface.inspect_object( report, "", true )


# True while a run of this launch is still open. The button then shows close.
func _kind_running( kind_id:int ) -> bool:
	for run:Run in _runs_for( kind_id ):
		if run.running:
			return true

	return false


# The run on screen for this launch. A later run replaces it.
func _current_run( kind_id:int ) -> Run:
	var runs:Array[Run] = _runs_for( kind_id )
	if runs.is_empty():
		return null
	return runs[ runs.size() - 1 ]


func _runs_for( kind_id:int ) -> Array[Run]:
	var list:Array[Run] = []
	var stored:Variant = _kind_runs.get( kind_id, [] )
	if stored is Array:
		for item:Variant in stored:
			if item is Run:
				list.append( item )
	return list
