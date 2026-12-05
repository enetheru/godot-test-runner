@tool
extends PanelContainer

# Host name, such as EditorScript or Play Editor. Empty for a bare status line.
var _heading:String = ""

# Status word from the latest [method set_content].
var _status:String = ""

# Status line. Assigned when the card is ready.
@onready var _label:RichTextLabel = $Elements/Label

# Log well under the status line.
@onready var _rtl:RichTextLabel = $Elements/Log/RichTextLabel

# Hook controls, under the log. Hidden until a hook adds one.
@onready var _hooks:VBoxContainer = $Elements/Hooks


func _ready() -> void:
	# fit_content with wrapping off reports the whole line as a minimum width.
	_allow_shrink( _label )
	_allow_shrink( _rtl )
	if not resized.is_connected( _refit_text ):
		@warning_ignore( "return_value_discarded" )
		resized.connect( _refit_text )
	if not _rtl.meta_clicked.is_connected( _on_log_meta ):
		@warning_ignore( "return_value_discarded" )
		_rtl.meta_clicked.connect( _on_log_meta )


## Box a hook fills from [method TR_Hook._card].
func hook_slot() -> Control:
	return _hooks


## Host name drawn beside the status word.
func set_heading( heading:String ) -> void:
	_heading = heading.strip_edges()
	_paint_header()
	_queue_refit()


## The status word changed. The case card uses this for the run's tab title.
signal status_changed( status:String )


## Status word on this run, log in the well under it.
func set_content( status:String, text:String ) -> void:
	_status = status
	_paint_header()
	_write_log( text )
	_queue_refit()
	status_changed.emit( _status )


## The progress colour while this run is the one in progress.
func set_running( running:bool ) -> void:
	theme_type_variation = &"RunCardRunning" if running else &"RunCard"


func _paint_header() -> void:
	_label.clear()
	if _heading != "":
		_label.add_text( _heading )
	if _status == "":
		return
	if _heading != "":
		_label.add_text( "  " )
	_label.push_color( _status_color( _status ) )
	_label.add_text( _status )
	_label.pop()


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

	var box:StyleBox = label.get_theme_stylebox( &"normal" )
	if box != null:
		height += box.get_minimum_size().y

	if not is_equal_approx( label.custom_minimum_size.y, height ) \
	or label.custom_minimum_size.x != 0.0:
		label.custom_minimum_size = Vector2( 0, height )

	label.scroll_to_line( 0 )


func _write_log( text:String ) -> void:
	_rtl.clear()
	if text.is_empty():
		return
	_rtl.append_text( _tint_level_labels( text ) )


# Level labels from the log. A line that already has a color tag is left as written.
func _tint_level_labels( text:String ) -> String:
	var error_bb:String = _bb_color( _rtl.get_theme_color( &"error" ) )
	var warning_bb:String = _bb_color( _rtl.get_theme_color( &"warning" ) )
	var lines:PackedStringArray = text.split( "\n" )
	var out:Array[String] = []
	for line:String in lines:
		out.append( _tint_level_line( line, error_bb, warning_bb ) )
	return "\n".join( PackedStringArray( out ) )


func _tint_level_line( line:String, error_bb:String, warning_bb:String ) -> String:
	if line.contains( "[color" ) or line.contains( "[url" ):
		return line
	var body:String = line.lstrip( " \t" )
	var pad:String = line.substr( 0, line.length() - body.length() )
	var error_line:String = _as_error_line( body, error_bb )
	if error_line != "":
		return pad + error_line
	if body.begins_with( "ERROR:" ):
		return "%s[color=%s]%s[/color]" % [ pad, error_bb, body ]
	if body.begins_with( "WARNING:" ):
		return "%s[color=%s]WARNING[/color]%s" % [ pad, warning_bb, body.substr( 7 ) ]
	return line


# Godot's output line: file:line - message, in the error color, location clickable.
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


# [param meta] is res://path or res://path:line.
func _on_log_meta( meta:Variant ) -> void:
	var link:String = str( meta )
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
	var item:StringName = &"default_color"
	match status:
		"OK":
			item = &"ok"
		"WARNING":
			item = &"warning"
		"FAILED":
			item = &"failed"
	return _label.get_theme_color( item )
