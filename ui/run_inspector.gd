@tool
extends EditorInspectorPlugin

const RunReport = preload( "res://addons/enetheru.test-runner/ui/run_report.gd" )


## Opens the trace for the inspected run. Shown only when that run captured one.
class OpenTrace extends Button:
	var _path:String = ""

	func _init( path:String ) -> void:
		_path = path
		text = "Open trace"
		var err:int = pressed.connect( _open )
		if err != OK:
			push_error( "run_inspector: Open trace connect failed (%s)" % error_string( err ) )

	func _open() -> void:
		var path:String = _path.replace( "/", "\\" ) if OS.get_name() == "Windows" else _path
		var opened:Error = OS.shell_open( path )
		if opened != OK:
			push_error( "run_inspector: could not open the trace (%s)" % error_string( opened ) )


func _can_handle( object:Object ) -> bool:
	if object == null or object.get_script() != RunReport:
		return false
	return str( object.get( &"trace_path" ) ) != ""


func _parse_property(object: Object, _type: Variant.Type, name: String, _hint_type: PropertyHint, _hint_string: String, _usage_flags: int, _wide: bool) -> bool:
	match name:
		&"trace_path":
			_add_open_trace_button( object as RunReport )
			return true
	return false


func _add_open_trace_button( report:RunReport ) -> void:
	if FileAccess.file_exists( report.trace_path ):
		add_custom_control( OpenTrace.new( report.trace_path ) )
		return

	var missing:Label = Label.new()
	missing.text = "Trace missing"
	add_custom_control( missing )
