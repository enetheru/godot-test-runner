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

# Timed log lines from the result. The inspector orders these with the phases and the hook blocks.
var lines:Array = []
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
func keep_log( rows:Array ) -> void:
	if output_text != "" or rows.is_empty():
		return
	output_text = "\n".join( TR_Result.plain( rows ) )


# The cell shows the final word. The report keeps the log and gains the phases.
func seal( word:String ) -> void:
	status = word
	if refresh.is_valid():
		refresh.call()
	if report == null:
		return
	var fallback:String = ""
	if lines.is_empty():
		fallback = output_text
	report.fill( word, lines, phases, sections, hook_scripts, fallback )


# One record from the run. A finished run ignores it. [method seal] already has the full set.
func apply( piece:Dictionary ) -> void:
	var kind:String = str( piece.get( &"kind", "" ) )
	if kind == "phase":
		if running:
			show_phase( str( piece.get( &"name", "" ) ) )
		return

	if not running or report == null:
		return

	if kind == "section":
		sections.append( piece.duplicate( true ) )
		report.add_piece( piece )
		return

	var text:String = TR_Result.line_text( piece )
	if text == "":
		return

	lines.append( piece.duplicate( true ) )
	if output_text == "":
		output_text = text
	else:
		output_text += "\n" + text
	report.add_piece( piece )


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
	lines = row.output.duplicate( true )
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
