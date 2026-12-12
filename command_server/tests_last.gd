@tool
extends CommandServerTool

const Common = preload( "uid://byjo8kv2agqny" )


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func get_command_name() -> String:
	return "TESTS_LAST"


func get_description() -> String:
	return "Return last TestRunner batch results (memory or user://test_runner_last.json)."


func get_usage() -> String:
	return "TESTS_LAST"


func get_input_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {},
		"additionalProperties": false,
	}


func _execute_line( _args:String, _context:Dictionary ) -> String:
	var svc := Common.get_service()
	if svc == null:
		return Common.SERVICE_MISSING
	var results:Dictionary = svc.get_last_results()
	if results.is_empty():
		return "ERROR: no last results (run TESTS_RUN first)"
	return svc.format_results_reply( results, "TESTS_LAST" )
