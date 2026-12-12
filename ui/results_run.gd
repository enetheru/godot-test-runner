extends RefCounted

##[codeblock lang=text]
##│ ___
##│| _ \_  _ _ _
##│|   / || | ' \
##│|_|_\\_,_|_||_|
##╰─────────────────
##[/codeblock]One execution of a launch type. The grid paints it. The log stays here for the inspector.


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

var kind_id:int = -1
var status:String = ""
var output_text:String = ""
var running:bool = false
var sections:Array = []
var phases:Array = []
var hook_scripts:PackedStringArray = PackedStringArray()
var hooks:VBoxContainer
var refresh:Callable = Callable()

# Strategy or folder children, in walk order. A case leaves this empty.
var children:Array[TR_Result] = []

# Inspector timeline for this run. Lines land here, not on the card.
var report:RunReport


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

func set_content( next_status:String, text:String ) -> void:
	status = next_status
	output_text = text
	if refresh.is_valid():
		refresh.call()


# One more line on the open run. The sheet stays as it is.
func append_line( text:String ) -> void:
	if output_text == "":
		output_text = text
	else:
		output_text += "\n" + text
	_note_report()


# Host output already carries its own breaks. The sheet stays as it is.
func append_output( text:String ) -> void:
	output_text += text
	_note_report()


# Keep the streamed log. A finish with an empty filtered log must not wipe it.
func keep_log( lines:Array ) -> void:
	if output_text != "" or lines.is_empty():
		return
	var parts:PackedStringArray = PackedStringArray()
	for line:Variant in lines:
		var _added:bool = parts.append( str( line ) )
	output_text = "\n".join( parts )


# The cell shows the final word. The report keeps the log and gains the phases.
func seal( word:String ) -> void:
	status = word
	if refresh.is_valid():
		refresh.call()
	if report == null:
		return
	report.fill( word, output_text, phases, sections, hook_scripts )


# The cell shows the phase while that phase is still running.
func show_phase( phase_name:String ) -> void:
	status = phase_name
	if refresh.is_valid():
		refresh.call()
	if report != null:
		report.set_word( phase_name )

func set_sections( rows:Array ) -> void:
	sections = rows.duplicate( true )

func take( row:TR_Result ) -> void:
	set_sections( row.sections )
	phases = row.phases.duplicate( true )
	hook_scripts = row.hooks.duplicate()
	children.clear()
	for child:TR_Result in row.children:
		children.append( child )

func set_running( on:bool ) -> void:
	running = on
	if refresh.is_valid():
		refresh.call()

func status_word() -> String:
	return status

func log_text() -> String:
	return output_text

func hook_slot() -> Control:
	return hooks

func cell_text() -> String:
	if status != "":
		return status
	if running:
		return "Running"
	return "·"


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _note_report() -> void:
	if report != null:
		report.set_log( output_text )
