@tool
extends PanelContainer

# Card title. [method set_title] stores it and [method set_content] prints it.
var _title:String

# Status word from the latest [method set_content].
var _status:String = ""

# Text from TR_Case._description.
var _description_body:String = ""

# res:// path of the case. Shown with the description.
var _script_path:String = ""

# True while the path and description are open under the header.
var _description_open:bool = false

# Status line. Assigned when the card is ready.
@onready var _label:RichTextLabel = $Elements/Label

# Script path under the header. Hidden until the header is opened.
@onready var _path_label:RichTextLabel = $Elements/Path

# Description under the path. Hidden until the header is opened.
@onready var _description:RichTextLabel = $Elements/Description

# Hook controls, under the log. Hidden until a hook adds one.
@onready var _hooks:VBoxContainer = $Elements/Hooks

# Log well under the status line.
@onready var _rtl:RichTextLabel = $Elements/Log/RichTextLabel


## The header was clicked. Shift sets [param additive] so the tree adds this case.
signal chosen( additive:bool )


func _ready() -> void:
	# fit_content with wrapping off reports the whole line as the minimum
	# width. The split then cannot leave the test tree enough room.
	_allow_shrink( _label )
	_allow_shrink( _path_label )
	_allow_shrink( _description )
	_allow_shrink( _rtl )
	if not resized.is_connected( _refit_text ):
		@warning_ignore("return_value_discarded")
		resized.connect( _refit_text )
	if not _rtl.meta_clicked.is_connected( _on_log_meta ):
		@warning_ignore( "return_value_discarded" )
		_rtl.meta_clicked.connect( _on_log_meta )
	if not _label.gui_input.is_connected( _on_header_input ):
		@warning_ignore( "return_value_discarded" )
		_label.gui_input.connect( _on_header_input )
	if not _path_label.meta_clicked.is_connected( _on_log_meta ):
		@warning_ignore( "return_value_discarded" )
		_path_label.meta_clicked.connect( _on_log_meta )


## Box a hook fills from [method TR_Hook._card].
func hook_slot() -> Control:
	return _hooks


func set_title( new_title:String ) -> void:
	_title = new_title
	_paint_header()
	_queue_refit()


## Status word on the card, log in the well under it.
func set_content( status:String, text:String ) -> void:
	_status = status
	set_meta( &"run_status", status )
	_paint_header()
	_write_log( text )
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


## Blue, orange, and the running colour are three independent paints.
func set_view( selected:bool, active:bool, running:bool ) -> void:
	var kind:StringName = &"ResultCard"
	if running and active:
		kind = &"ResultCardRunningActive"
	elif running:
		kind = &"ResultCardRunning"
	elif selected and active:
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
	if _status != "":
		_label.push_color( _status_color( _status ) )
		_label.add_text( _status )
		_label.pop()
	if _title != "":
		if _status != "":
			_label.add_text( "  " )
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
	_fit_block( _rtl )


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


func _write_log( text:String ) -> void:
	_rtl.clear()
	if text.is_empty():
		return
	_rtl.append_text( _tint_level_labels( text ) )


## Level labels from the log. A line that already has a color tag is left as written.
func _tint_level_labels( text:String ) -> String:
	var error_bb := _bb_color( _rtl.get_theme_color( &"error" ) )
	var warning_bb := _bb_color( _rtl.get_theme_color( &"warning" ) )
	var lines:PackedStringArray = text.split( "\n" )
	var out:Array[String] = []
	for line:String in lines:
		out.append( _tint_level_line( line, error_bb, warning_bb ) )
	return "\n".join( PackedStringArray( out ) )


func _tint_level_line( line:String, error_bb:String, warning_bb:String ) -> String:
	if line.contains( "[color" ) or line.contains( "[url" ):
		return line
	var body := line.lstrip( " \t" )
	var pad := line.substr( 0, line.length() - body.length() )
	var error_line:String = _as_error_line( body, error_bb )
	if error_line != "":
		return pad + error_line
	if body.begins_with( "ERROR:" ):
		return "%s[color=%s]%s[/color]" % [ pad, error_bb, body ]
	if body.begins_with( "WARNING:" ):
		return "%s[color=%s]WARNING[/color]%s" % [ pad, warning_bb, body.substr( 7 ) ]
	return line


## Godot's output line: [code]file:line - message[/code], in the error color, location clickable.
func _as_error_line( body:String, error_bb:String ) -> String:
	if not body.begins_with( "res://" ):
		return ""

	var dash:int = body.find( " - " )
	if dash < 1:
		return ""

	var place:String = body.substr( 0, dash )
	var colon:int = place.rfind( ":" )
	if colon < 1 or not place.substr( colon + 1 ).is_valid_int():
		return ""

	var message:String = body.substr( dash + 3 )
	return "[color=%s][url=\"%s\"]%s[/url] - %s[/color]" % [ error_bb, place, place, message ]


func _bb_color( color:Color ) -> String:
	return "#" + color.to_html( false )


## [param meta] is [code]res://path[/code] or [code]res://path:line[/code].
func _on_log_meta( meta:Variant ) -> void:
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


func _status_color( status:String ) -> Color:
	var item := &"default_color"
	match status:
		"OK":
			item = &"ok"
		"WARNING":
			item = &"warning"
		"FAILED":
			item = &"failed"
	return _label.get_theme_color( item )
