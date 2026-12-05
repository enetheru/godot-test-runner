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

# Card title. [method set_title] stores it.
var _title:String

# Text from TR_Case._description.
var _description_body:String = ""

# res:// path of the case. Shown with the description.
var _script_path:String = ""

# True while the path and description are open under the header.
var _description_open:bool = false

const RunCard = preload( "res://addons/enetheru.test-runner/ui/run_card.gd" )
const RUN_CARD = preload( "res://addons/enetheru.test-runner/ui/RunCard.tscn" )

# Status line. Assigned when the card is ready.
@onready var _label:RichTextLabel = $Elements/Label

# Script path under the header. Hidden until the header is opened.
@onready var _path_label:RichTextLabel = $Elements/Path

# Description under the path. Hidden until the header is opened.
@onready var _description:RichTextLabel = $Elements/Description

# One tab panel per launch type. The runs of that type are the tabs.
@onready var _runs:VBoxContainer = $Elements/Runs

# The run most recently added. Hooks and the finish fill this one.
var _last_run:RunCard = null


## The header was clicked. Shift sets [param additive] so the tree adds this case.
signal chosen( additive:bool )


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


## Box a hook fills from [method TR_Hook._card]. The latest run owns it.
func hook_slot() -> Control:
	var run:RunCard = _latest_run()
	if run == null:
		return null
	return run.hook_slot()


## One execution of [param kind]. The type has its own tab panel, and this run is a tab on it.
func add_run( kind:String ) -> RunCard:
	var tabs:TabContainer = _tabs( kind )
	var run:RunCard = RUN_CARD.instantiate() as RunCard
	var number:int = tabs.get_child_count() + 1
	run.name = str( number )
	tabs.add_child( run )
	run.show()
	var err:int = run.status_changed.connect( _on_run_status.bind( run ) )
	if err != OK:
		push_error( "results_card: status connect failed (%s)" % error_string( err ) )
	tabs.current_tab = run.get_index()
	_runs.visible = true
	_last_run = run
	return run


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


# Wrapping is on and fit_content is off, so a long line is not a minimum width.
# The height is measured from the width the card was actually given.
# The block itself does not scroll. The result list scrolls the whole card.
func _allow_shrink( label:RichTextLabel ) -> void:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.fit_content = false
	label.scroll_active = false
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	label.custom_minimum_size = Vector2.ZERO


func _queue_refit() -> void:
	if not is_node_ready():
		return
	_refit_text.call_deferred()


func _refit_text() -> void:
	_fit_block( _label )
	if _path_label.visible:
		_fit_block( _path_label )
	if _description.visible:
		_fit_block( _description )


func _fit_block( label:RichTextLabel ) -> void:
	var host:Control = label.get_parent() as Control
	var width:float = host.size.x if host != null else size.x
	if width <= 1.0:
		return
	var height:float = label.get_content_height()
	if height <= 1.0 and label.get_paragraph_count() > 0:
		var font:Font = label.get_theme_font( &"normal_font" )
		var font_size:int = label.get_theme_font_size( &"normal_font_size" )
		if font != null:
			height = font.get_height( font_size ) * float( label.get_paragraph_count() )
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


func _bb_color( color:Color ) -> String:
	return "#" + color.to_html( false )


func _latest_run() -> RunCard:
	return _last_run


# The status word changed, so the run's tab title changes with it.
func _on_run_status( status:String, run:RunCard ) -> void:
	var tabs:TabContainer = run.get_parent() as TabContainer
	if tabs == null:
		return

	var number:int = run.get_index() + 1
	var title:String = str( number )
	if status != "":
		title = "%s %s" % [ number, status ]
	tabs.set_tab_title( run.get_index(), title )


# The tab panel for this launch type. The first run of a type creates it.
func _tabs( kind:String ) -> TabContainer:
	var title:String = kind if kind != "" else "Run"
	for child:Node in _runs.get_children():
		if child is VBoxContainer and str( child.name ) == title:
			return child.get_node( ^"Tabs" ) as TabContainer

	var block:VBoxContainer = VBoxContainer.new()
	block.name = title
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var caption:Label = Label.new()
	caption.text = title
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tabs:TabContainer = TabContainer.new()
	tabs.name = "Tabs"
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	block.add_child( caption )
	block.add_child( tabs )
	_runs.add_child( block )
	return tabs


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
