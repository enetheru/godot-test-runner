extends Logger

## Engine errors and warnings while one case runs.
## The lines are copied onto the case. This logger does not print.


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

var lines:Array[String] = []

## A failed [code]assert[/code] aborts the function and returns [constant OK].
var asserted:bool = false


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _log_error(
		_function:String,
		file:String,
		line:int,
		code:String,
		rationale:String,
		_editor_notify:bool,
		error_type:int,
		_script_backtraces:Array
) -> void:
	var kind:String = "ERROR"
	if error_type == Logger.ERROR_TYPE_WARNING:
		kind = "WARNING"
	elif error_type == Logger.ERROR_TYPE_SCRIPT:
		kind = "SCRIPT ERROR"
	elif error_type == Logger.ERROR_TYPE_SHADER:
		kind = "SHADER ERROR"

	var where:String = file
	if line > 0:
		where += ":%d" % line

	var msg:String = rationale if not rationale.is_empty() else code
	if msg.begins_with( "Assertion failed" ):
		asserted = true
	lines.append( "%s: %s (%s)" % [ kind, msg, where ] )
