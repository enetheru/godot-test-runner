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
	return "TESTS_RELOAD"


func get_description() -> String:
	return "Rescan the configured tests and cases folders and refresh TestRunner discovery."


func get_usage() -> String:
	return "TESTS_RELOAD"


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
	svc.reload()
	var list:Array = svc.list_tests()
	var n_groups:int = list.size()
	var n_scripts:int = 0
	for g:Variant in list:
		if g is Dictionary:
			var gd:Dictionary = g
			var scripts:Array = gd.get( "scripts", [] )
			n_scripts += scripts.size()
	return "OK: reloaded groups=%d scripts=%d" % [n_groups, n_scripts]
