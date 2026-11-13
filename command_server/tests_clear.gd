@tool
extends CommandServerTool

const Common = preload( "uid://byjo8kv2agqny" )


func get_command_name() -> String:
	return "TESTS_CLEAR"


func get_description() -> String:
	return "Clear TestRunner last results (service + panel InfoBoxes)."


func get_usage() -> String:
	return "TESTS_CLEAR"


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
	var plugin := Common.find_test_runner_plugin()
	if plugin != null and plugin.main_panel_instance != null:
		plugin.main_panel_instance.clear_results_ui()
		return "OK: results cleared"
	svc.clear_results()
	return "OK: results cleared (service only)"
