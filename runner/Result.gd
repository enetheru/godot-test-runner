@tool
class_name TR_Result
extends RefCounted

##[codeblock lang=text]
##│ _____ ___   ___             _ _
##│|_   _| _ \ | _ \___ ____  _| | |_
##│  | | |   / |   / -_|_-< || | |  _|
##│  |_| |_|_\ |_|_\___/__/\_,_|_|\__|
##╰─────────────────────────────────────
##[/codeblock]One finished run. Every host passes this record.
##
## Known fields are the members. [member extra] holds the rest. [member output] is the log text. [method line] is only for a person to read.

const CaseSession = preload("case_session.gd")

const Status = CaseSession.Status
const RunHost = CaseSession.RunHost
const Launch = CaseSession.Launch


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

## [enum CaseSession.Status] for this run.
var status:Status = Status.UNKNOWN

## [constant OK] passes. Any other code fails.
var runcode:int = FAILED

## Process that ran this record.
var host:RunHost = RunHost.EDITOR

## Menu row that started this run.
var launch:Launch = Launch.EDITORSCRIPT

## [method Engine.is_editor_hint] at prepare time.
var hint:bool = false

## Why a refused run did not start. Empty once a run has started.
var reason:String = ""

## Case, strategy, or folder path.
var path:String = ""

## Absolute path of the json and log, without the extension. Empty when the pattern was refused.
var output_path:String = ""

## [enum CaseSession.Phase] that produced [member status]. [constant CaseSession.Phase.RUN] is not written on the label.
var phase:CaseSession.Phase = CaseSession.Phase.RUN

## Hook failures. [code]hook_pre[/code] and [code]hook_post[/code].
var extra:Dictionary = {}

## Log lines in the order they were written. Each entry is [code]text[/code], [code]msec[/code], and [code]n[/code].
var output:Array = []

## Hook blocks. Each entry is [code]name[/code], [code]text[/code], [code]msec[/code], and [code]n[/code]. A hook may add its own fields.
var sections:Array = []

## Phases that started. [code]name[/code], [code]duration[/code], [code]code[/code], and [code]msec[/code] when the phase opened.
var phases:Array = []

# Tie-break for two records from the same millisecond.
static var _mark_n:int = 0

## Hook scripts that ran, in install order.
var hooks:PackedStringArray = PackedStringArray()

## Name a strategy gave this child. Empty on the strategy or case row itself.
var title:String = ""

## Direct children of a strategy or a folder, in walk order. Empty for a case.
var children:Array[TR_Result] = []


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## [constant Status.PASS] is OK. [constant Status.FAIL] is FAILED. The other names stay.
static func word( code:Status ) -> String:
	match code:
		Status.PASS:
			return "OK"

		Status.FAIL:
			return "FAILED"

		_:
			var key:Variant = Status.find_key( code )
			if key == null:
				return str( code )

			return str( key )


## The word a row and a card show. A pass is OK. A pass whose log mentions warn is WARNING.
## Fail is FAILED. A phase other than the run leads that word, such as SETUP FAILED.
static func label( code:Status, run_code:int, info_text:String, phase_word:String = "" ) -> String:
	var text:String = word( code )
	match code:
		Status.PASS, Status.OK, Status.UNKNOWN:
			if run_code == OK and "warn" in info_text.to_lower():
				text = "WARNING"
			elif run_code == OK:
				text = "OK"
			else:
				text = "FAILED"

	if phase_word != "" and phase_word != "RUN" \
	and text != "OK" and text != "WARNING":
		return "%s %s" % [ phase_word, text ]

	return text


## Name of [member phase]. Empty when the value is not a phase.
func phase_name() -> String:
	var key:Variant = CaseSession.Phase.find_key( phase )
	if key == null:
		return ""

	return str( key )


## Editor Output text. Nothing reads this back.
func line() -> String:
	var host_name:String = "editor"
	match host:
		RunHost.PLAY:
			host_name = "play"

		RunHost.SCRIPT:
			host_name = "script"

	var launch_name:String = str( launch )
	var launch_key:Variant = Launch.find_key( launch )
	if launch_key != null:
		launch_name = str( launch_key )

	var text:String = "case status=%s runcode=%d host=%s launch=%s hint=%s" % [
		Status.find_key( status ), runcode, host_name, launch_name, hint,
	]
	if reason != "":
		text += " reason=%s" % reason

	if path != "":
		text += " path=%s" % path

	for item:Variant in output:
		text += "\n" + line_text( item )

	return text


## Write [method line] to the editor Output. A pass is plain. Any other status is an error.
func show() -> void:
	var text:String = line()
	if status == Status.PASS:
		print( text )
		return
	printerr( text )


## Copy of one finished session, sorted by the time each line and hook block was recorded.
## [param reason] stays empty for a strategy walk.
static func from_run(
		run_status:Status,
		run_code:int,
		run_host:RunHost,
		run_launch:Launch,
		run_hint:bool,
		run_path:String,
		run_output:Array,
		run_sections:Array,
		run_extra:Dictionary,
		run_reason:String = "" ) -> TR_Result:
	var row := TR_Result.new()
	row.status = run_status
	row.runcode = run_code
	row.host = run_host
	row.launch = run_launch
	row.hint = run_hint
	row.reason = run_reason
	row.path = run_path
	row.output = run_output.duplicate( true )
	row.sections = run_sections.duplicate( true )
	row.extra = run_extra.duplicate( true )
	row.order()
	return row



## One JSON object. [method CaseSession.report] writes it as a line.
func to_dict() -> Dictionary:
	var lines:Array = []
	for item:Variant in output:
		if item is Dictionary:
			var packed:Dictionary = item
			lines.append( packed.duplicate( true ) )
		else:
			lines.append( { &"text": str( item ), &"msec": 0, &"n": 0 } )

	return {
		&"status": status,
		&"runcode": runcode,
		&"host": host,
		&"launch": launch,
		&"hint": hint,
		&"reason": reason,
		&"path": path,
		&"output_path": output_path,
		&"phase": phase,
		&"extra": extra.duplicate( true ),
		&"output": lines,
		&"sections": sections.duplicate( true ),
		&"phases": phases.duplicate( true ),
		&"hooks": hooks,
		&"title": title,
		&"children": _child_dicts(),
	}



## [param raw] is one object from the report file.
static func from_dict( raw:Dictionary ) -> TR_Result:
	var row := TR_Result.new()
	row.status = raw.get( &"status", Status.UNKNOWN )
	var code_v:Variant = raw.get( &"runcode", FAILED )
	if code_v is int:
		var code_i:int = code_v
		row.runcode = code_i
	elif code_v is float:
		var code_f:float = code_v
		row.runcode = int( code_f )
	row.host = raw.get( &"host", RunHost.EDITOR )
	var launch_v:Variant = raw.get( &"launch", Launch.EDITORSCRIPT )
	if launch_v is int:
		var launch_i:int = launch_v
		row.launch = launch_i as Launch
	elif launch_v is float:
		var launch_f:float = launch_v
		row.launch = int( launch_f ) as Launch
	var hint_v:Variant = raw.get( &"hint", false )
	row.hint = hint_v if hint_v is bool else false
	row.reason = str( raw.get( &"reason", "" ) )
	row.path = str( raw.get( &"path", "" ) )
	row.output_path = str( raw.get( &"output_path", "" ) )
	var phase_v:Variant = raw.get( &"phase", CaseSession.Phase.RUN )
	if phase_v is int:
		var phase_i:int = phase_v
		row.phase = phase_i as CaseSession.Phase
	elif phase_v is float:
		var phase_f:float = phase_v
		row.phase = int( phase_f ) as CaseSession.Phase

	var more:Variant = raw.get( &"extra", {} )
	if more is Dictionary:
		row.extra = more

	var lines:Variant = raw.get( &"output", [] )
	if lines is Array:
		var rows:Array = lines
		for item:Variant in rows:
			if item is Dictionary:
				var packed:Dictionary = item
				row.output.append( packed.duplicate( true ) )
			else:
				row.output.append( mark( str( item ), 0 ) )

	var blocks:Variant = raw.get( &"sections", [] )
	if blocks is Array:
		row.sections = blocks

	var phase_rows:Variant = raw.get( &"phases", [] )
	if phase_rows is Array:
		row.phases = phase_rows

	var hook_rows:Variant = raw.get( &"hooks", [] )
	if hook_rows is Array:
		var names:PackedStringArray = PackedStringArray()
		for item:Variant in hook_rows:
			var _added:bool = names.append( str( item ) )
		row.hooks = names

	row.title = str( raw.get( &"title", "" ) )
	var kids:Variant = raw.get( &"children", [] )
	if kids is Array:
		var listed:Array = kids
		for item:Variant in listed:
			if item is Dictionary:
				var packed:Dictionary = item
				row.children.append( TR_Result.from_dict( packed ) )

	row.order()
	return row


## Next tie-break. Callers that copy a line keep the number [method mark] already stored.
static func next_n() -> int:
	_mark_n += 1
	return _mark_n


## One log line. A negative [param msec] reads the clock.
static func mark( text:String, msec:int = -1 ) -> Dictionary:
	var when:int = msec
	if when < 0:
		when = Time.get_ticks_msec()

	return {
		&"text": text,
		&"msec": when,
		&"n": next_n(),
	}


## Text of one log line. A hook block uses [code]text[/code] as well.
static func line_text( item:Variant ) -> String:
	if item is Dictionary:
		var row:Dictionary = item
		return str( row.get( &"text", "" ) )

	return str( item )


## Milliseconds on one log line or hook block. Zero when the record has none.
static func line_msec( item:Variant ) -> int:
	if not item is Dictionary:
		return 0

	var row:Dictionary = item
	return _as_int( row.get( &"msec", 0 ) )


## Tie-break stored with [method mark]. Zero when the record has none.
static func line_n( item:Variant ) -> int:
	if not item is Dictionary:
		return 0

	var row:Dictionary = item
	return _as_int( row.get( &"n", 0 ) )


## The words of [param lines], still in their stored order.
static func plain( lines:Array ) -> PackedStringArray:
	var parts:PackedStringArray = PackedStringArray()
	for item:Variant in lines:
		var _added:bool = parts.append( line_text( item ) )

	return parts


## Log lines and hook blocks in time order. A block stays one stretch: a blank line, its title, then its body.
static func weave( lines:Variant, blocks:Variant ) -> PackedStringArray:
	var pieces:Array = []
	var seq:int = 0
	var rows:Array = []
	if lines is Array:
		rows = lines

	for item:Variant in rows:
		var when:int = 0
		var ord:int = seq
		if item is Dictionary:
			when = line_msec( item )
			ord = line_n( item )

		pieces.append( { &"text": line_text( item ), &"msec": when, &"n": ord } )
		seq += 1

	var found:Array = []
	if blocks is Array:
		found = blocks

	for item:Variant in found:
		if not item is Dictionary:
			continue

		var hd:Dictionary = item
		var title:String = str( hd.get( &"name", "" ) ).strip_edges()
		var text:String = str( hd.get( &"text", "" ) ).strip_edges()
		if title == "" or text == "":
			continue

		var when:int = line_msec( hd )
		var ord:int = line_n( hd )
		pieces.append( {
			&"text": "\n--- %s ---\n%s" % [ title, text ],
			&"msec": when,
			&"n": ord,
		} )

	pieces.sort_custom( earlier )
	var out:PackedStringArray = PackedStringArray()
	for item:Variant in pieces:
		if not item is Dictionary:
			continue

		var piece:Dictionary = item
		for part:String in str( piece.get( &"text", "" ) ).split( "\n" ):
			var _added:bool = out.append( part )

	return out


## Sort [member output] and [member sections] by the time they were recorded.
func order() -> void:
	output.sort_custom( earlier )
	sections.sort_custom( earlier )


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

# [method order] and [method weave] share this. The same millisecond keeps [code]n[/code].
static func earlier( a:Variant, b:Variant ) -> bool:
	if not a is Dictionary or not b is Dictionary:
		return false

	var left:Dictionary = a
	var right:Dictionary = b
	var left_msec:int = line_msec( left )
	var right_msec:int = line_msec( right )
	if left_msec == right_msec:
		return line_n( left ) < line_n( right )

	return left_msec < right_msec


static func _as_int( value:Variant ) -> int:
	if value is int:
		return value

	if value is float:
		var number:float = value
		return int( number )

	return 0


# Report files keep the child records so a later host can show their buttons.
func _child_dicts() -> Array:
	var rows:Array = []
	for child:TR_Result in children:
		rows.append( child.to_dict() )
	return rows
