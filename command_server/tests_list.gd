@tool
extends CommandServerTool

const Common = preload( "uid://byjo8kv2agqny" )


func get_command_name() -> String:
	return "TESTS_LIST"


func get_description() -> String:
	return "List TestRunner groups and scripts under the configured tests and cases folders."


func get_usage() -> String:
	return "TESTS_LIST [--json]"


func get_input_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"json": {
				"type": "boolean",
				"description": "If true, reply with JSON instead of text.",
			},
		},
		"additionalProperties": false,
	}


func arguments_from_line( line:String, _tail:String ) -> Dictionary:
	var raw:String = line.strip_edges()
	if raw.is_empty():
		return { &"json": false }
	var low:String = raw.to_lower()
	if low == "--json" or low == "json":
		return { &"json": true }
	return {
		&"error": "ERROR: TESTS_LIST unknown args (use --json or none). Usage: "
				+ get_usage(),
	}


func execute( arguments:Dictionary, _context:Dictionary ) -> Dictionary:
	var err:String = Common.dict_error( arguments )
	if not err.is_empty():
		return result_from_text( err )
	var extra:String = line_from_arguments( arguments ).strip_edges()
	var want_json:bool = Common.bool_arg( arguments, &"json", false )
	if not extra.is_empty():
		var low:String = extra.to_lower()
		if low == "--json" or low == "json":
			want_json = true
		else:
			return result_from_text(
					"ERROR: TESTS_LIST unknown args (use --json or none). Usage: "
					+ get_usage()
			)
	var svc := Common.get_service()
	if svc == null:
		return result_from_text( Common.SERVICE_MISSING )
	if want_json:
		return result_from_text( "OK: TESTS_LIST\n" + JSON.stringify( svc.list_tests() ) )
	return result_from_text( svc.format_list_text() )
