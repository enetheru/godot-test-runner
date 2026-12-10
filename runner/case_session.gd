@tool
extends RefCounted

##[codeblock lang=text]
##│  ___              ___            _
##│ / __|__ _ ___ ___/ __| ___ _____(_)___ _ _
##│| (__/ _` (_-</ -_)__ \/ -_|_-<_-< / _ \ ' \
##│ \___\__,_/__/\___|___/\___/__/__/_\___/_||_|
##╰───────────────────────────────────────────────
##[/codeblock]The run record shared by every host.
##
## Pass is [constant OK] and fail is [constant FAILED]. A failed
## check stays failed. This record owns the hooks. It loads the scripts named
## by the options list and by [member hook_paths], then calls
## [method TR_Hook.pre] and reads [member TR_Hook.retcode].
## [method TR_Case._configure] runs after that load and may append another
## hook. The budget timer starts after _pre, using
## [member budget_s]. [method check] and the [code]TEST_[/code] functions
## record a miss on this run.

const CaseSession = preload("case_session.gd")
const StrategySession = preload("uid://yfn2jm4gvf36")

## Level names and the output gate. [method log] and the checks both use it.
const Log = preload( "uid://br7jtx5cntuan" )

# Lines kept from one case. The dock and the batch share this cap.
const MAX_OUTPUT_LINES:int = 200

## Names for [enum Variant.Operator]. [method TEST_OP] reads the comparison rows.
const op_string:PackedStringArray = [
	"==", #  0: OP_EQUAL
	"!=", #  1: OP_NOT_EQUAL
	"<",  #  2: OP_LESS
	"<=", #  3: OP_LESS_EQUAL
	">",  #  4: OP_GREATER
	">=", #  5: OP_GREATER_EQUAL
	"+",  #  6: OP_ADD
	"-",  #  7: OP_SUBTRACT
	"*",  #  8: OP_MULTIPLY
	"/",  #  9: OP_DIVIDE
	"-",  # 10: OP_NEGATE
	"+",  # 11: OP_POSITIVE
	"%",  # 12: OP_MODULE
	"**", # 13: OP_POWER
	"<<", # 14: OP_SHIFT_LEFT
	">>", # 15: OP_SHIFT_RIGHT
	"&",  # 16: OP_BIT_AND
	"|",  # 17: OP_BIT_OR
	"^",  # 18: OP_BIT_XOR
	"~",  # 19: OP_BIT_NEGATE
	"&&", # 20: OP_AND
	"||", # 21: OP_OR
	"",   # 22: OP_XOR
	"!",  # 23: OP_NOT
	"in", # 24: OP_IN
]

## Set by the editor menu before Play. The shell passes paths after `--` instead.
const PATH_ENV:String = "CASE_PATHS"

## JSON lines from [method report]. The panel reads this path after the process exits.
const REPORT_ENV:String = "CASE_REPORT"

## Absolute project root. A packed run has no [code]res://[/code] directory of its own.
const PROJECT_ENV:String = "CASE_PROJECT"

## Default case folder. Discovery reads [method TR_Opts.cases_roots].
const CASE_ROOT:String = TR_Opts.DEFAULT_CASES_DIR

## Process that owns this record. [enum Launch] is the menu row that starts it.
enum Host {
	EDITOR,
	PLAY,
	SCRIPT,
}

## Menu row and launch id. [enum Host] is the process that row starts.
enum Launch {
	EDITORSCRIPT,
	PLAY_EDITOR,
	PLAY_DEBUG,
	PLAY_RELEASE,
	HEADLESS,
}

## Which hook call is in progress. Pre fills [member _live]. Post ends the case.
enum Phase {
	PRE,
	SETUP,
	RUN,
	CLEANUP,
	POST,
}

## Result of one run. A miss in setup or cleanup is [constant FAIL] plus [enum Phase].
## [constant OK] is [constant Error.OK]. [constant FAIL] is [constant Error.FAILED].
enum Status {
	OK,
	FAIL,
	PASS,
	TIMEOUT,
	CANCELLED,
	REFUSED,
	UNKNOWN,
	PENDING,
	INPROGRESS,
	COMPLETED,
}


## One menu row. [member name] is the label. [member trace] is the filename token.
class LaunchDef extends RefCounted:
	var host:Host
	var name:String
	var trace:String

	func _init( row_host:Host, row_name:String, row_trace:String ) -> void:
		host = row_host
		name = row_name
		trace = row_trace


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# >==================================< Host >==================================<

## Process running this record. [enum Host.EDITOR] until the host replaces it.
var host:Host = Host.EDITOR

## Scene tree for a tree host. Null on the script host.
var scene_tree:SceneTree

# Budget timer. Null on the script host, which counts [signal iterated] instead.
var _budget_timer:Timer

# True when [method attach_loop] installed the script-host budget.
var _loop_host:bool = false

# Absolute msec when the script-host budget fires. Zero while that budget is stopped.
var _loop_deadline_msec:int = 0

# Open from the first line of the case. A crash leaves this file on disk.
var _live_log:FileAccess

# The case the service stops from halt. One editor case runs at a time.
static var _live_case:CaseSession

# True once post has started. A late body resume must not finish the case twice.
var _leaving:bool = false

# True once [signal finished] has been emitted.
var _left:bool = false

# Cancel asked this case to leave. The budget uses [constant Status.TIMEOUT].
var _stopped:bool = false

## True when this run started the main scene and must stop it afterwards.
var main_scene_started:bool = false

## The player scene is this process. A pack names that scene as its main scene so the template boots.
static var player_scene:bool = false

# >=================================< Phase >==================================<

# FIXME, add comment
var _phase_started:Array[bool] = []

# FIXME, add comment
var _phase_msec:Array[float] = []

# FIXME, add comment
var _phase_err:Array[int] = []

# True while setup, the body, or cleanup is the open wait.
var _phase_open:bool = false

# Result of the wait that just returned. Unused when the budget wins.
var _phase_code:int = OK

# >================================< Prepare >=================================<

## Rows for [enum Launch]. Filled once, because a [LaunchDef] cannot be a const.
static var launch_defs:Dictionary[Launch, LaunchDef] = {}

## Menu row that started this process. Feature tags choose the play row.
var launch:Launch = Launch.EDITORSCRIPT

## [method Engine.is_editor_hint] at prepare time.
var hint:bool = false

## TR_Case script path.
var case_path:String = ""

## Trace filename token: editorscript, play_editor, play_debug, play_release, or headless.
var run_kind:String = ""

# >=================================< Hooks >==================================<

## Hooks for this run. Empty skips [method TR_Hook.pre] and [method TR_Hook.post].
## The options list and [member hook_paths] fill it. [method TR_Case._configure] may append.
var hooks:Array[TR_Hook] = []

## Default seconds for a phase that [member phase_budget] does not name.
## [code]BUDGET_S[/code] fills this before [method TR_Case._configure]. That step may replace it.
var budget_s:float = 5.0

## Seconds for one phase, set from [method TR_Case._configure]. A missing phase uses [member budget_s].
var phase_budget:Dictionary = {}

## Extra hook scripts for this run, beside the options list. Loaded before [method TR_Case._configure].
var hook_paths:PackedStringArray = PackedStringArray()

## Options-list scripts left out of this run.
var hook_skip:PackedStringArray = PackedStringArray()

## When false, the options list is not loaded. A planted session leaves that list on the outer run.
var load_listed_hooks:bool = true

# Hooks whose pre returned [constant OK]. Post runs these together.
var _live_hooks:Array[TR_Hook] = []

# The case passed to [method run]. The body phase reads it.
var _body:TR_Case

# Hooks still inside [method TR_Hook.pre] or [method TR_Hook.post].
var _hooks_left:int = 0

# A pre hook returned non-OK. The body does not start.
var _hook_failed:bool = false

# First non-OK hook code for this phase. OK when every hook passed.
var _hooks_code:int = OK

# >=================================< Timing >=================================<

## Milliseconds when the clock starts. The capture reads this for its pad.
var harness_mark_msec:int = 0

## Seconds in [method TR_Case._setup]. Negative until that phase returns.
var setup_s:float = -1.0

## Seconds in [method TR_Case._run_test]. Negative until that phase returns.
var run_s:float = -1.0

## Seconds in [method TR_Case._cleanup]. Negative until that phase returns.
var cleanup_s:float = -1.0

# >=================================< Result >=================================<

## Pass is [constant OK]. Starts as [constant FAILED].
var runcode:int = FAILED

## Short result word: pass, fail, timeout, or refused.
var status:Status = Status.UNKNOWN

## Phase that produced [member status]. The run phase is not written on the label.
var status_phase:Phase = Phase.RUN

# Phase the loop is inside. A timeout or a cancel uses this.
var _open_phase:Phase = Phase.RUN

## Why a refused run did not start. Empty once a run has started.
var reason:String = ""

## Lines [method _note] stored for the report.
var output:Array[String] = []

# Engine errors captured while this case runs.
var _errors:Logger

## Hook blocks from [method TR_Hook._section]. Each entry is [code]name[/code] and [code]text[/code].
var sections:Array = []

## Hook scripts that ran, in install order. Filled before the hooks are dropped.
var used_hooks:PackedStringArray = PackedStringArray()

## Hook failures. [code]hook_pre[/code] and [code]hook_post[/code].
var extra:Dictionary = {}

## Result-card slot. [method _fill_card] lets each hook add controls. Null when this run has no card.
var card:Control

## Editor results. Called as [code](phase, line)[/code] when a phase starts or a line is stored. Empty when unused.
var noted:Callable = Callable()

#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

## Emitted once [method run] has left, including an early return.
signal finished

signal _hooks_ended( code:int )

signal _phase_ended( code:int )


#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

# A case still running when the budget fires has to fail. A result that is already set must stay.
# The open wait has to return. Leaving it suspended keeps the walk in progress.
# A pass in post can still time out. A failure already stored stays.
func _on_clock() -> void:
	if _left or not _phase_open:
		return

	var phase_name:String = str( Phase.find_key( _open_phase ) )
	rec_dbg( "clock %s" % phase_name )
	if status == Status.UNKNOWN or status == Status.PASS:
		status = Status.TIMEOUT
		status_phase = _open_phase
		runcode = FAILED
		_note( "timeout" )

	_phase_open = false
	_phase_code = Status.TIMEOUT
	_phase_ended.emit( _phase_code )


# The script host has no [Timer]. [signal iterated] is its budget clock.
func _on_loop_tick() -> void:
	if _loop_deadline_msec == 0:
		return
	if Time.get_ticks_msec() < _loop_deadline_msec:
		return

	_loop_deadline_msec = 0
	_on_clock()


# The body starts only after every pre has finished, and a failed pre must not start it.
# The last signal is the first moment both are known. Finished waits for post, or for this abort.
func _on_pre_done( code:Error, hook:TR_Hook ) -> void:
	if code != OK:
		_hook_failed = true
		if _hooks_code == OK:
			_hooks_code = code
	else:
		_live_hooks.append( hook )

	_hooks_left -= 1
	if _hooks_left > 0:
		return

	if _hook_failed:
		status = Status.FAIL
		status_phase = Phase.PRE
		runcode = FAILED
		extra.hook_pre = true
		_note( "hooks._pre() failed" )

	_hooks_ended.emit( _hooks_code )



# The session must not drop a hook that is still in post. A failed post fails a run that was passing.
func _on_post_done( code:Error, _hook:TR_Hook ) -> void:
	if code != OK:
		if _hooks_code == OK:
			_hooks_code = code
		if runcode == OK:
			status = Status.FAIL
			status_phase = Phase.POST
			runcode = FAILED
			extra.hook_post = true
			_note( "hooks._post() failed" )

	_hooks_left -= 1
	if _hooks_left > 0:
		return

	_hooks_ended.emit( _hooks_code )
	_emit_finished()


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

static func _static_init() -> void:
	launch_defs = {
		Launch.EDITORSCRIPT: LaunchDef.new( Host.EDITOR, "EditorScript", "editorscript" ),
		Launch.PLAY_EDITOR: LaunchDef.new( Host.PLAY, "Play Editor", "play_editor" ),
		Launch.PLAY_DEBUG: LaunchDef.new( Host.PLAY, "Play template_debug", "play_debug" ),
		Launch.PLAY_RELEASE: LaunchDef.new( Host.PLAY, "Play template_release", "play_release" ),
		Launch.HEADLESS: LaunchDef.new( Host.SCRIPT, "Headless -s", "headless" ),
	}


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

#region Host - The host installs the clock and builds the case.
#MARK: Host
func                        __Host___________________              ()->void:pass
# │ _  _        _
# │| || |___ __| |_
# │| __ / _ (_-<  _|
# │|_||_\___/__/\__|
# ╰──────────────────

## A play or editor host has a tree, so the budget is a [Timer] on that tree.
func attach_tree( host_tree:SceneTree ) -> void:
	scene_tree = host_tree
	_loop_host = false
	_budget_timer = _bind_budget_timer( host_tree )
	_note_main_scene()


## The script host has no tree. Its budget is the main loop's [signal iterated].
func attach_loop() -> void:
	scene_tree = null
	main_scene_started = false
	_loop_host = true
	_budget_timer = null
	_listen_loop()


## A case is either a named native class or a script that extends [TR_Case].
func instantiate( scr:Script ) -> TR_Case:
	var native_name:String = str( script_const( scr, "NATIVE", "" ) )
	if native_name != "":
		if not ClassDB.class_exists( native_name ):
			return null

		var native:Object = ClassDB.instantiate( native_name )
		if native is TR_Case:
			return native

		return null

	if not scr is GDScript:
		return null

	var gd:GDScript = scr
	if not gd.can_instantiate():
		return null

	var made:Variant = gd.new()
	if made is TR_Case:
		return made

	return null

#endregion Host

#region Checks - A miss fails the run and stores a line.
#MARK: Checks
func                        __Checks_________________              ()->void:pass
# │  ___ _           _
# │ / __| |_  ___ __| |__ ___
# │| (__| ' \/ -_) _| / /(_-<
# │ \___|_||_\___\__|_\_\/__/
# ╰───────────────────────────

## A false [param ok] fails the run. [param label] is the stored line.
func check( ok:bool, label:String ) -> void:
	if ok:
		return

	runcode = FAILED
	_note_fail( label )


## True when [param want_v] and [param got_v] match. A miss fails the run.
## Returns [constant OK] or [constant FAILED].
func TEST_EQ_RET( want_v:Variant, got_v:Variant, desc:String = "" ) -> int:
	rec_dbg( "TEST_EQ_RET(want:'%s' == got:'%s'): %s" % [want_v, got_v, desc] )
	if _test_eq( want_v, got_v, desc ):
		return OK

	runcode = FAILED
	return FAILED


## True when [param want_v] and [param got_v] match. A miss fails the run.
func TEST_EQ( want_v:Variant, got_v:Variant, desc:String = "" ) -> void:
	rec_dbg( "TEST_EQ(want:'%s' == got:'%s'): %s" % [want_v, got_v, desc] )
	if _test_eq( want_v, got_v, desc ):
		return

	runcode = FAILED


## True when [param want_v] and [param got_v] are approximately equal.
## Returns [constant OK] or [constant FAILED].
func TEST_APPROX_RET( want_v:float, got_v:float, desc:String = "" ) -> int:
	rec_dbg( "TEST_APPROX_RET(want:'%s' ~= got:'%s'): %s" % [want_v, got_v, desc] )
	if _test_approx( want_v, got_v, desc ):
		return OK

	runcode = FAILED
	return FAILED


## True when [param want_v] and [param got_v] are approximately equal.
func TEST_APPROX( want_v:float, got_v:float, desc:String = "" ) -> void:
	rec_dbg( "TEST_APPROX(want:'%s' ~= got:'%s'): %s" % [want_v, got_v, desc] )
	if _test_approx( want_v, got_v, desc ):
		return

	runcode = FAILED


## True when [param value] is truthy. A miss fails the run.
## Returns [constant OK] or [constant FAILED].
func TEST_TRUE_RET( value:Variant, desc:String = "" ) -> int:
	rec_dbg( "TEST_TRUE_RET('%s'): %s" % [value, desc] )
	if _test_true( value, desc ):
		return OK

	runcode = FAILED
	return FAILED


## True when [param value] is truthy. A miss fails the run.
func TEST_TRUE( value:Variant, desc:String = "" ) -> void:
	rec_dbg( "TEST_TRUE('%s'): %s" % [value, desc] )
	if _test_true( value, desc ):
		return

	runcode = FAILED


## True when [param value] is falsy. A miss fails the run.
## Returns [constant OK] or [constant FAILED].
func TEST_FALSE_RET( value:Variant, desc:String = "" ) -> int:
	rec_dbg( "TEST_FALSE_RET('%s'): %s" % [value, desc] )
	if _test_false( value, desc ):
		return OK

	runcode = FAILED
	return FAILED


## True when [param value] is falsy. A miss fails the run.
func TEST_FALSE( value:Variant, desc:String = "" ) -> void:
	rec_dbg( "TEST_FALSE('%s'): %s" % [value, desc] )
	if _test_false( value, desc ):
		return

	runcode = FAILED


## True when [param val1] [param op] [param val2] holds. [param op] is a [enum Variant.Operator].
## Returns [constant OK] or [constant FAILED].
func TEST_OP_RET( val1:Variant, op:int, val2:Variant, desc:String = "" ) -> int:
	rec_dbg( "TEST_OP_RET('%s', %s, '%s'): %s" % [val1, op_string[op], val2, desc] )
	if _test_op( val1, op, val2, desc ):
		return OK

	runcode = FAILED
	return FAILED


## True when [param val1] [param op] [param val2] holds. [param op] is a [enum Variant.Operator].
func TEST_OP( val1:Variant, op:int, val2:Variant, desc:String = "" ) -> void:
	rec_dbg( "TEST_OP('%s', %s, '%s'): %s" % [val1, op_string[op], val2, desc] )
	if _test_op( val1, op, val2, desc ):
		return

	runcode = FAILED


# Store [param msg] as a Godot error line and send that line to the editor output.
# The first line is [code]file:line - message[/code]. Later lines stay as written.
func _note_fail( msg:String ) -> void:
	var lines:PackedStringArray = msg.split( "\n", false )
	var head:String = lines[0] if not lines.is_empty() else msg
	var site:String = _fail_site()
	var shown:String = head if site.is_empty() else "%s - %s" % [ site, head ]
	if lines.size() > 1:
		var rest:Array[String] = []
		rest.append( shown )
		for index:int in range( 1, lines.size() ):
			rest.append( lines[ index ] )
		shown = "\n".join( PackedStringArray( rest ) )

	_note( shown )
	if Engine.is_editor_hint():
		printerr( shown )
	else:
		push_error( shown )


# First frame outside this session. [code]res://file.gd:line[/code].
func _fail_site() -> String:
	var stack:Array = get_stack()
	for frame:Dictionary in stack:
		var source:String = str( frame.source )
		if source.is_empty() or source.ends_with( "/case_session.gd" ) or source.ends_with( "/logging.gd" ):
			continue

		var line_no:int = frame.line
		return "%s:%d" % [ source, line_no ]

	return ""


# [method TEST_EQ] must return a code and also store the miss. This writes the miss.
func _test_eq( want_v:Variant, got_v:Variant, desc:String = "" ) -> bool:
	if want_v == got_v:
		return true

	_note_fail( "\n".join( [
		desc if desc != "" else "not equal",
		"\twanted: '%s' == got: '%s'" % [want_v, got_v],
	] ) )
	return false


# [method TEST_APPROX] must return a code and also store the miss. This writes the miss.
func _test_approx( want_v:float, got_v:float, desc:String = "" ) -> bool:
	if is_equal_approx( want_v, got_v ):
		return true

	_note_fail( "\n".join( [
		desc if desc != "" else "not approximately equal",
		"\twanted: '%s' ~= got: '%s'" % [want_v, got_v],
	] ) )
	return false


# [method TEST_TRUE] must return a code and also store the miss. This writes the miss.
func _test_true( value:Variant, desc:String = "" ) -> bool:
	if value:
		return true

	_note_fail( "\n".join( [
		desc if desc != "" else "not true",
		"\twanted: true | value != (0 & null)",
		"\tgot: '%s'" % value,
	] ) )
	return false


# [method TEST_FALSE] must return a code and also store the miss. This writes the miss.
func _test_false( value:Variant, desc:String = "" ) -> bool:
	if not value:
		return true

	_note_fail( "\n".join( [
		desc if desc != "" else "not false",
		"\twanted: false | value == (0 & null)",
		"\tgot: '%s'" % value,
	] ) )
	return false


# [method TEST_OP] must return a code and also store the miss. This writes the miss.
func _test_op( val1:Variant, op:int, val2:Variant, desc:String = "" ) -> bool:
	var op_result:bool = false
	match op:
		OP_EQUAL:
			op_result = val1 == val2
		OP_NOT_EQUAL:
			op_result = val1 != val2
		OP_GREATER_EQUAL:
			op_result = val1 >= val2
		OP_GREATER:
			op_result = val1 > val2
		OP_LESS_EQUAL:
			op_result = val1 <= val2
		OP_LESS:
			op_result = val1 < val2

	if op_result:
		return true

	_note_fail( "\n".join( [
		desc if desc != "" else "comparison failed",
		"\tOp: ('%s' %s '%s') is false" % [val1, op_string[op], val2],
	] ) )
	return false

#endregion Checks

#region Run - Run the case. A sync host refuses an await.
#MARK: Run
func                        __Run____________________              ()->void:pass
# │ ___
# │| _ \_  _ _ _
# │|   / || | ' \
# │|_|_\\_,_|_||_|
# ╰────────────────

## The host rejected the case before it ran. The report still needs a row.
func refuse( why:String, script_path:String = "" ) -> void:
	_prepare( script_path )

	status = Status.REFUSED
	reason = why
	runcode = FAILED
	_live_write( "refused %s" % why )
	_close()


## One editor run. A missing tree is [constant Status.REFUSED].
static func run_editor(
			script:GDScript,
			host_tree:SceneTree,
			run_host:CaseSession.Host = CaseSession.Host.EDITOR,
			path:String = "",
			slot:Control = null,
			on_note:Callable = Callable() ) -> TR_Result:
	var session:CaseSession = CaseSession.new()
	session.host = run_host
	session.card = slot
	session.noted = on_note
	var where:String = path if path != "" else "case"
	if host_tree == null:
		var missing := TR_Result.new()
		missing.status = CaseSession.Status.REFUSED
		missing.runcode = FAILED
		missing.host = run_host
		missing.reason = "No SceneTree for %s" % where
		missing.path = where
		missing.output.append( missing.reason )
		return missing

	session.attach_tree( host_tree )
	var body:TR_Case = session.instantiate( script )
	assert( body != null )

	var turn := StrategySession.Turn.new()
	turn.host = run_host
	turn.tree = host_tree
	turn.add_body( session, body )
	turn.arm()
	await turn.idle
	var row:TR_Result = session.record()
	row.output = _cap_output( row.output )
	return row


# The dock and a batch share one line cap. The end of a failure has to stay visible.
static func _cap_output( lines:Array[String] ) -> Array[String]:
	if lines.size() <= MAX_OUTPUT_LINES:
		return lines.duplicate()

	var skip:int = lines.size() - MAX_OUTPUT_LINES
	var capped:Array[String] = []
	capped.append( "… (%d earlier lines omitted)" % skip )
	for i:int in range( skip, lines.size() ):
		capped.append( lines[ i ] )

	return capped


## Starts the case. [signal finished] fires when the case has left, including an early return.
## This call does not await the hooks or the body.
func run( case:TR_Case ) -> void:
	_run_case( case )


# This function returns before any hook suspends, so a hook is not its child. The body is a later call.
func _run_case( case:TR_Case ) -> void:
	_live_case = self
	_body = case
	if not _open( case ):
		_emit_finished()
		return

	if not _install_hooks():
		_emit_finished()
		return

	_configure_case( case )
	_bind_hooks()
	_prepare_budget()
	_arm_errors()
	rec( "begin %s" % case_path )
	_process_phases.call_deferred()


## [param value] is a [enum Status], or a word such as [code]pass[/code] or [code]fail[/code].
static func status_from( value:Variant, fallback:Status = Status.UNKNOWN ) -> Status:
	if value is int:
		var code:int = value
		return code as Status

	var word:String = str( value ).strip_edges().to_lower().replace( " ", "_" )
	if word == "" or word == "unknown":
		return fallback

	if word == "ok":
		word = "pass"

	var key:String = word.to_upper()
	if Status.keys().has( key ):
		var named:int = Status[ key ]
		return named as Status

	return fallback


## A phrase such as [code]setup failed[/code] is a phase plus [constant FAIL].
## A single word is only a status. [code]phase[/code] is absent when the phrase names none.
static func split_phrase( value:Variant ) -> Dictionary:
	var text:String = str( value ).strip_edges().to_lower()
	var phase_name:String = ""
	var status_word:String = text
	var parts:PackedStringArray = text.split( " ", false )
	if parts.size() == 2:
		var head:String = parts[ 0 ].to_upper()
		if Phase.keys().has( head ):
			phase_name = head
			status_word = parts[ 1 ]

	if status_word == "failed":
		status_word = "fail"

	var parsed:Status = status_from( status_word )
	var out:Dictionary = { &"status": parsed }
	if phase_name != "":
		out[ &"phase" ] = Phase[ phase_name ]

	return out


## [param child] field [code]expect[/code] as a [enum Status]. Absent means [constant Status.PASS].
static func read_expect( child:Dictionary ) -> Status:
	if not child.has( &"expect" ):
		return Status.PASS

	var found:Variant = child[ &"expect" ]
	if found is int:
		var code:int = found
		return code as Status

	return Status.UNKNOWN


## [param child] field [code]phase[/code] when the status has to land in that phase. Absent means any phase.
static func read_expect_phase( child:Dictionary ) -> int:
	if not child.has( &"phase" ):
		return -1

	var found:Variant = child[ &"phase" ]
	if found is int:
		return found

	return -1


const _ErrorCapture = preload( "res://addons/enetheru.test-runner/runner/error_capture.gd" )


func _arm_errors() -> void:
	# Script errors go to the engine log. Keep a copy on this case.
	_errors = _ErrorCapture.new()
	OS.add_logger( _errors )


func _take_errors() -> void:
	if _errors == null:
		return

	OS.remove_logger( _errors )
	var capture:Object = _errors
	_errors = null
	var stored:Variant = capture.get( &"lines" )
	if not stored is Array:
		return

	for line:Variant in stored:
		output.append( str( line ) )


## Fields the hosts share.
func record() -> TR_Result:
	_take_errors()
	var row:TR_Result = TR_Result.from_run(
			status, runcode, host, launch, hint, case_path,
			output, sections, extra, reason )
	row.phase = status_phase
	row.phases = _phase_rows()
	row.hooks = used_hooks.duplicate()
	return row


# One row per phase that started. Order is [enum Phase].
func _phase_rows() -> Array:
	var rows:Array = []
	for phase:int in Phase.values():
		if phase >= _phase_started.size() or not _phase_started[ phase ]:
			continue
		var key:Variant = Phase.find_key( phase )
		var name:String = str( key ) if key != null else str( phase )
		var duration:float = 0.0
		if phase < _phase_msec.size():
			duration = _phase_msec[ phase ]
		var code:int = OK
		if phase < _phase_err.size():
			code = _phase_err[ phase ]
		rows.append( {
			&"name": name,
			&"duration": duration,
			&"code": code,
		} )
	return rows

#endregion Run

#region Scripts - Find case scripts and read the constants they declare.
#MARK: Scripts
func                        __Scripts________________              ()->void:pass
# │ ___         _      _
# │/ __| __ _ _(_)_ __| |_ ___
# │\__ \/ _| '_| | '_ \  _(_-<
# │|___/\__|_| |_| .__/\__/__/
# ╰──────────────|_|───────────

## [param scr] extends [TR_Case], is not [TR_Case] itself, and is not abstract.
static func is_case_script( scr:Script ) -> bool:
	if scr == null \
	or scr.get_global_name() == &"TR_Case" \
	or scr.is_abstract():
		return false

	var current:Script = scr.get_base_script()
	while current != null:
		if current.get_global_name() == &"TR_Case":
			return true

		current = current.get_base_script()
	return false


## [param script_path] loads as a case script.
static func is_case_path( script_path:String ) -> bool:
	if not script_path.ends_with( ".gd" ) or not ResourceLoader.exists( script_path ):
		return false

	var loaded:Resource = load( script_path )
	if not loaded is Script:
		return false

	var scr:Script = loaded
	return is_case_script( scr )


## True when [param script_path] is a case the tree leaves out.
## A strategy may still name that path. A nested class has no path.
static func is_strategy_child( script_path:String ) -> bool:
	if not is_case_path( script_path ):
		return false

	var loaded:Resource = load( script_path )
	if not loaded is Script:
		return false

	var scr:Script = loaded
	return ( script_features( scr ) & TR_Case.Flags.STRATEGY_CHILD ) != 0


## The shell puts paths after `--`. [constant PATH_ENV] is that list when the shell did not.
static func case_paths() -> PackedStringArray:
	var paths:PackedStringArray = _script_paths( OS.get_cmdline_user_args() )
	if not paths.is_empty():
		return paths

	var from_env:String = OS.get_environment( PATH_ENV )
	if from_env == "":
		return paths
	return _script_paths( from_env.split( ";" ) )


## A case flag may live on a base script. The nearest declaration wins.
static func script_const( scr:Script, key:String, fallback:Variant ) -> Variant:
	var current:Script = scr
	while current != null:
		var found:Dictionary = current.get_script_constant_map()
		if found.has( key ):
			return found[ key ]

		current = current.get_base_script()
	return fallback


## A bool constant on the case script, such as [code]OWN_PROCESS[/code].
## [method TR_Case.features] is not one of these. Anything other than a bool is not set.
static func script_flag( scr:Script, key:String ) -> bool:
	var found:Variant = script_const( scr, key, false )
	if found is bool:
		var flag:bool = found
		return flag

	return false


## [method TR_Case.features] on [param scr]. A missing script requires nothing.
static func script_features( scr:Script ) -> int:
	if scr == null:
		return 0

	var found:Variant = scr.call( &"features" )
	assert( found is int )
	if found is int:
		var mask:int = found
		return mask

	return 0


## True when [param path] declares [code]OWN_PROCESS[/code].
## A directory stays in the executable that opened it.
static func owns_process( path:String ) -> bool:
	if not path.ends_with( ".gd" ) or not ResourceLoader.exists( path ):
		return false

	var loaded:Resource = load( path )
	if not loaded is Script:
		return false

	var scr:Script = loaded
	return script_flag( scr, "OWN_PROCESS" )


## True when a player launch of [param paths] must open a window.
static func batch_needs_window( paths:PackedStringArray ) -> bool:
	var cache:Dictionary = {}
	for path:String in paths:
		if _needs_window( path, cache ):
			return true

	return false


## Groups [param paths] into executable launches.
## Consecutive cases share one launch. [code]OWN_PROCESS[/code] is its own launch.
## A window case does not share a launch with a case that can run headless.
static func launch_batches( paths:PackedStringArray ) -> Array[PackedStringArray]:
	var batches:Array[PackedStringArray] = []
	var shared:Array[String] = []
	var shared_window:bool = false
	var cache:Dictionary = {}
	for path:String in paths:
		if owns_process( path ):
			if not shared.is_empty():
				batches.append( PackedStringArray( shared ) )
				shared = []

			batches.append( PackedStringArray( [ path ] ) )
			continue

		var window:bool = _needs_window( path, cache )
		if not shared.is_empty() and window != shared_window:
			batches.append( PackedStringArray( shared ) )
			shared = []

		shared.append( path )
		shared_window = window

	if not shared.is_empty():
		batches.append( PackedStringArray( shared ) )

	return batches


# The executable is chosen before the body runs, so the bit has to be visible on the path.
static func _needs_window( path:String, cache:Dictionary ) -> bool:
	var key:String = path.trim_suffix( "/" )
	if cache.has( key ):
		var cached:Variant = cache[ key ]
		if cached is bool:
			var flag:bool = cached
			return flag

	cache[ key ] = false
	var window:bool = _read_window( key, cache )
	cache[ key ] = window
	return window


# A folder is one executable, so one child that needs a window opens it for that launch.
static func _read_window( path:String, cache:Dictionary ) -> bool:
	if path.ends_with( ".gd" ):
		return _script_window( path, cache )

	if not StrategySession.is_dir( path ):
		return false

	for file_name:String in StrategySession.row_files( path ):
		if _needs_window( path.path_join( file_name ), cache ):
			return true

	for dir_name:String in DirAccess.get_directories_at( path ):
		if dir_name.begins_with( "." ):
			continue

		if _needs_window( path.path_join( dir_name ), cache ):
			return true

	return false


# The bit lives on the case. A strategy keeps it on a child, so the child has to be read too.
static func _script_window( path:String, cache:Dictionary ) -> bool:
	if not ResourceLoader.exists( path ):
		return false

	var loaded:Resource = load( path )
	if not loaded is Script:
		return false

	var scr:Script = loaded
	if is_case_script( scr ):
		return (script_features( scr ) & TR_Case.Flags.NEEDS_WINDOW) != 0

	if StrategySession.is_strategy_script( scr ):
		return _strategy_window( loaded, cache )

	return false


# A strategy this process cannot construct may still hold a window case. Open a window rather than refuse that case later.
static func _strategy_window( loaded:Resource, cache:Dictionary ) -> bool:
	if not loaded is GDScript:
		return false

	var scr:GDScript = loaded
	if not scr.can_instantiate():
		return true

	var made:Variant = scr.new()
	if not made is TR_Strategy:
		return false

	var body:TR_Strategy = made
	for item:Variant in body._children():
		if not item is Dictionary:
			continue

		var child:Dictionary = item
		var body_case:Variant = child.get( &"case" )
		if body_case is TR_Case:
			var case_body:TR_Case = body_case
			var case_scr:Script = case_body.get_script()
			if case_scr != null and (script_features( case_scr ) & TR_Case.Flags.NEEDS_WINDOW) != 0:
				return true

		var child_path:Variant = child.get( &"path" )
		if child_path is String:
			var next:String = child_path
			if _needs_window( next, cache ):
				return true

	return false


## [code]BUDGET_S[/code] may be written as an int. The clock needs seconds.
static func script_seconds( scr:Script, key:String, fallback:float ) -> float:
	var found:Variant = script_const( scr, key, fallback )
	if found is float:
		var number:float = found
		return number

	if found is int:
		var counted:int = found
		return float( counted )

	return fallback

#endregion Scripts

#region Report - Which process a menu row starts, and the report the panel reads back.
#MARK: Report
func                        __Report_________________              ()->void:pass
# │ ___                   _
# │| _ \___ _ __  ___ _ _| |_
# │|   / -_) '_ \/ _ \ '_|  _|
# │|_|_\___| .__/\___/_|  \__|
# ╰────────|_|─────────────────

## True when [param id] may run [param scr].
## [param flags] is the mask from [method TR_Case.features] or [method TR_Strategy.features].
## The script is not constructed.
## The editor runs any row. A case and a strategy use the same mask on every other host.
## [constant TR_Case.Flags.ASSERT] stays off [constant Launch.PLAY_RELEASE].
## [constant TR_Case.Flags.EDITOR_ONLY] stays on the editor.
## [constant TR_Case.Flags.PLAY_ONLY] stays on a play host.
## The script host also refuses [constant TR_Case.Flags.NEEDS_TREE], [constant TR_Case.Flags.NEEDS_WINDOW], and [constant TR_Case.Flags.NEEDS_MAIN_SCENE].
static func launch_allows( id:Launch, scr:Script, flags:int ) -> bool:
	var which:CaseSession.Host = launch_defs[ id ].host
	if which == Host.EDITOR:
		return true

	if not is_case_script( scr ) and not StrategySession.is_strategy_script( scr ):
		return false

	return running_allows( id, flags )


## Paths from [param paths] that [method launch_allows] accepts.
## A folder stays. The walk judges each file when it opens that folder.
static func launch_paths( id:Launch, paths:PackedStringArray ) -> PackedStringArray:
	var kept:Array[String] = []
	for path:String in paths:
		if path_runs( id, path ):
			kept.append( path )

	return PackedStringArray( kept )


## True when [param path] may run for [param id].
## A folder stays, and a script that is neither a case nor a strategy stays.
static func path_runs( id:Launch, path:String ) -> bool:
	if not path.ends_with( ".gd" ) or not ResourceLoader.exists( path ):
		return true

	var loaded:Resource = load( path )
	if not loaded is Script:
		return true

	var scr:Script = loaded
	if not is_case_script( scr ) and not StrategySession.is_strategy_script( scr ):
		return true

	return running_allows( id, script_features( scr ) )


## Menu row for a process that has already started.
## The child is not given [enum Launch]. Play rows come from the export feature tags.
static func detect_launch( which:Host ) -> Launch:
	if which == Host.SCRIPT:
		return Launch.HEADLESS

	if which == Host.EDITOR:
		return Launch.EDITORSCRIPT

	if OS.has_feature( "template_release" ):
		return Launch.PLAY_RELEASE

	if OS.has_feature( "template_debug" ):
		return Launch.PLAY_DEBUG

	return Launch.PLAY_EDITOR


# One mask for a case and a strategy. The editor runs any mask.
static func running_allows( id:Launch, flags:int ) -> bool:
	var which:Host = launch_defs[ id ].host
	if which == Host.EDITOR:
		return true

	if id == Launch.PLAY_RELEASE \
	and (flags & TR_Case.Flags.ASSERT) != 0:
		return false

	if (flags & TR_Case.Flags.EDITOR_ONLY) != 0:
		return false

	if (flags & TR_Case.Flags.PLAY_ONLY) != 0:
		return which == Host.PLAY

	if which == Host.SCRIPT:
		return (flags & TR_Case.Flags.NEEDS_TREE) == 0 \
			and (flags & TR_Case.Flags.NEEDS_WINDOW) == 0 \
			and (flags & TR_Case.Flags.NEEDS_MAIN_SCENE) == 0

	return true


## Lines written as the case runs. A crash leaves this file behind.
static func live_log_file() -> String:
	var folder:String = ProjectSettings.globalize_path( "user://test_runner_results" )
	return folder.path_join( "live.log" )


## One file for every host. The panel reads it while the process runs, and again when it exits.
static func report_file() -> String:
	return ProjectSettings.globalize_path( "user://case_report.txt" )


## A new batch must not append to the previous process's lines.
static func clear_report() -> void:
	var report_path:String = report_file()
	if not FileAccess.file_exists( report_path ):
		return

	var err:Error = DirAccess.remove_absolute( report_path )
	if err != OK:
		push_error( "CaseSession.clear_report: %s" % error_string( err ) )


## Print [param row] for a person and append one JSON line. The panel reads the line back.
static func report( row:TR_Result ) -> void:
	print( row.line() )

	var report_path:String = OS.get_environment( REPORT_ENV )
	if report_path == "":
		return

	var prior:String = ""
	if FileAccess.file_exists( report_path ):
		prior = FileAccess.get_file_as_string( report_path )
	var file:FileAccess = FileAccess.open( report_path, FileAccess.WRITE )
	if file == null:
		return

	if prior != "" and not file.store_string( prior ):
		return

	if prior != "" and not prior.ends_with( "\n" ) and not file.store_string( "\n" ):
		return

	var encoded:String = JSON.stringify( row.to_dict() )
	if not file.store_string( encoded ):
		push_error( "CaseSession.report: write failed" )
		return

	if not file.store_string( "\n" ):
		push_error( "CaseSession.report: write failed" )


## Records written by [method report] since [method clear_report].
static func load_report() -> Array[TR_Result]:
	var rows:Array[TR_Result] = []
	var report_path:String = report_file()
	if not FileAccess.file_exists( report_path ):
		return rows

	var text:String = FileAccess.get_file_as_string( report_path )
	for raw_line:String in text.split( "\n" ):
		var line:String = raw_line.strip_edges()
		if line == "":
			continue

		var parsed:Variant = JSON.parse_string( line )
		if parsed is Dictionary:
			var raw:Dictionary = parsed
			rows.append( TR_Result.from_dict( raw ) )

	return rows


## Paths in [param paths] with no line in the report file.
static func unreported( paths:PackedStringArray ) -> PackedStringArray:
	var seen:Dictionary = {}
	for row:TR_Result in load_report():
		if row.path == "":
			continue

		seen[ row.path ] = true

	var missing:Array[String] = []
	for path:String in paths:
		if seen.has( path ):
			continue

		missing.append( path )

	return PackedStringArray( missing )

#endregion Report

#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

#region Open - Accept the case, then configure it and start the clock.
#MARK: Open
func                        __Open___________________              ()->void:pass
# │  ___
# │ / _ \ _ __  ___ _ _
# │| (_) | '_ \/ -_) ' \
# │ \___/| .__/\___|_||_|
# ╰──────|_|──────────────

# A case that cannot run on this host should refuse before hooks or the clock start.
func _open( case:TR_Case ) -> bool:
	var scr:GDScript = case.get_script()
	var script_path:String = ""
	if scr != null:
		script_path = scr.resource_path
	# A strategy builds the body in memory. The starter's path stays.
	if script_path == "":
		script_path = case_path

	_prepare( script_path )
	case.session = self

	if not _loop_host \
	and _budget_timer == null:
		return _deny( "no clock" )

	var mask:int = script_features( scr )
	if (mask & TR_Case.Flags.EDITOR_ONLY) != 0 \
	and host != Host.EDITOR:
		return _deny( "editor_only" )

	if (mask & TR_Case.Flags.PLAY_ONLY) != 0 \
	and host != Host.PLAY:
		return _deny( "play_only" )

	if (mask & TR_Case.Flags.NEEDS_MAIN_SCENE) != 0 \
	and not main_scene_started:
		return _deny( "needs_main_scene" )

	if (mask & TR_Case.Flags.NEEDS_TREE) != 0 \
	and scene_tree == null:
		return _deny( "needs_tree" )

	if (mask & TR_Case.Flags.NEEDS_WINDOW) != 0 \
	and DisplayServer.get_name() == "headless":
		return _deny( "needs_window" )

	if (mask & TR_Case.Flags.ASSERT) != 0 \
	and launch == Launch.PLAY_RELEASE:
		return _deny( "assert" )

	budget_s = case.config.get(&"budget_s", 5.0)
	return true


# Every refused open is a status and a false result, so each flag check can end the same way.
func _deny( why:String ) -> bool:
	refuse( why )
	return false


# The report and the trace name need the path and the kind before the case changes the budget.
func _prepare( script_path:String = "" ) -> void:
	launch = detect_launch( host )
	hint = Engine.is_editor_hint()
	if script_path != "":
		case_path = script_path
	run_kind = launch_defs[ launch ].trace
	_open_live_log()


# The case sets its budget and may append hooks. That step must finish before any hook runs.
func _configure_case( case:TR_Case ) -> void:
	# Void, and not awaited. An override that awaits is outside this step.
	case._configure()


# A missing hook the case asked for fails the run. An optional hook that declines does not.
func _install_hooks() -> bool:
	var forced:PackedStringArray = hook_paths.duplicate()
	var optional:PackedStringArray = PackedStringArray()
	if load_listed_hooks:
		optional = TR_Opts.hook_paths()
	var seen:Dictionary = {}
	for hook:TR_Hook in hooks:
		var scr:Script = hook.get_script()
		if scr != null and not scr.resource_path.is_empty():
			seen[ scr.resource_path ] = true

	var err:String = _load_hook_paths( seen, forced, true )
	if err.is_empty():
		err = _load_hook_paths( seen, optional, false )
	if not err.is_empty():
		status = Status.FAIL
		runcode = FAILED
		_note( "hook failed to load %s" % err )
		_close()
		_release_hooks()
		return false

	return true


# Load [param script_path]. An empty string means the hook declined.
# Any other string is why it failed. A [TR_Hook] is the instance.
func _spawn_hook( script_path:String, forced:bool ) -> Variant:
	var gd:GDScript = TR_Opts.script_for( script_path )
	if gd != null:
		return _hook_from_script( gd, forced )
	if not forced:
		return "missing"
	if not ResourceLoader.exists( script_path ):
		return "missing"
	return _spawn_outside( script_path )


# A case constant names a script the scan did not keep.
func _spawn_outside( script_path:String ) -> Variant:
	var loaded:Resource = load( script_path )
	if not loaded is GDScript:
		return "not a script"

	var gd:GDScript = loaded
	if not gd.can_instantiate():
		return "cannot instantiate"
	return _hook_from_script( gd, true )


# Only a [TR_Hook] belongs on the list. An optional hook may decline without failing the run.
func _hook_from_script( gd:GDScript, forced:bool ) -> Variant:
	var made:Variant = gd.new()
	if not made is TR_Hook:
		return "not a hook"

	var hook:TR_Hook = made
	if not forced \
	and not hook._accept():
		return ""
	return hook


# The same script must not be loaded twice. A forced path is one the case asked for.
func _load_hook_paths( seen:Dictionary, paths:PackedStringArray, forced:bool ) -> String:
	for path:String in paths:
		if path.is_empty() \
		or seen.has( path ):
			continue
		if not forced \
		and hook_skip.has( path ):
			continue

		var made:Variant = _spawn_hook( path, forced )
		if made is String:
			var why:String = made
			if why.is_empty():
				seen[ path ] = true
				continue
			if forced:
				return "%s (%s)" % [ path, why ]
			push_error( "CaseSession: %s (%s)" % [ path, why ] )
			continue

		var hook:TR_Hook = made
		hooks.append( hook )
		seen[ path ] = true
		var scr:Script = hook.get_script()
		if scr != null and not scr.resource_path.is_empty():
			seen[ scr.resource_path ] = true
	return ""


# A hook reads the session during pre, so the owner has to be set before the hooks start.
func _bind_hooks() -> void:
	for hook:TR_Hook in hooks:
		hook.bind_host( self )


# One clock node outlives the case. The previous timeout must not fire into a freed session.
func _bind_budget_timer( host_tree:SceneTree ) -> Timer:
	var prior:Node = host_tree.root.get_node_or_null( "CaseClock" )
	if prior is Timer:
		var timer:Timer = prior
		for conn:Dictionary in timer.timeout.get_connections():
			var c:Callable = conn.callable
			timer.timeout.disconnect( c )
		var adopt:int = timer.timeout.connect( _on_clock )
		if adopt != OK:
			push_error( "CaseSession._bind_budget_timer: adopt failed (%s)" % error_string( adopt ) )
		timer.one_shot = true
		timer.paused = true
		# The editor tree can be paused. An inherited timer then never ticks.
		timer.process_mode = Node.PROCESS_MODE_ALWAYS
		return timer

	var made := Timer.new()
	made.name = "CaseClock"
	made.one_shot = true
	made.paused = true
	made.process_mode = Node.PROCESS_MODE_ALWAYS
	var err:int = made.timeout.connect( _on_clock )
	if err != OK:
		push_error( "CaseSession._bind_budget_timer: connect failed (%s)" % error_string( err ) )
	host_tree.root.add_child( made )
	return made


# The script host counts [signal iterated] instead of a [Timer]. A second connection would time out twice.
func _listen_loop() -> void:
	var loop:MainLoop = Engine.get_main_loop()
	if loop == null \
	or not loop.has_signal( &'iterated' ):
		return

	var sig:Signal = Signal( loop, &'iterated' )
	if sig.is_connected( _on_loop_tick ):
		return

	var err:int = sig.connect( _on_loop_tick )
	if err != OK:
		push_error( "CaseSession._listen_loop: connect failed (%s)" % error_string( err ) )


# The timer exists before pre. Each phase starts its own wait.
func _prepare_budget() -> void:
	budget_s = maxf( budget_s, 0.001 )
	_pause_budget()
	if _budget_timer == null:
		return

	_budget_timer.wait_time = budget_s
	_budget_timer.start()


# One full budget for this phase. The previous phase does not spend it.
func _arm_phase_budget( phase:int, phase_name:String ) -> void:
	var seconds:float = budget_s
	if phase_budget.has( phase ):
		var found:Variant = phase_budget[ phase ]
		if found is int:
			var whole:int = found
			seconds = float( whole )
		elif found is float:
			seconds = found

	seconds = maxf( seconds, 0.001 )
	rec_dbg( "budget %s %.3f" % [ phase_name, seconds ] )
	if is_instance_valid( _budget_timer ):
		_budget_timer.paused = false
		_budget_timer.wait_time = seconds
		_budget_timer.start()
		return

	_loop_deadline_msec = Time.get_ticks_msec() + int( seconds * 1000.0 )


func _pause_budget() -> void:
	if is_instance_valid( _budget_timer ):
		_budget_timer.paused = true
	_loop_deadline_msec = 0

#endregion Open

#region Phases
#MARK: Phases
func                        __Phases_________________              ()->void:pass
# │ ___ _
# │| _ \ |_  __ _ ___ ___ ___
# │|  _/ ' \/ _` (_-</ -_|_-<
# │|_| |_||_\__,_/__/\___/__/
# ╰───────────────────────────

# The open result draws this phase before the body, and the lines after it.
# The budget clock is paused so the frame is not part of the timeout.
func _paint_progress() -> void:
	if not noted.is_valid() or OS.has_feature( "headless" ) or scene_tree == null:
		return

	var clock:bool = is_instance_valid( _budget_timer ) and not _budget_timer.paused
	if clock:
		_budget_timer.paused = true

	await scene_tree.process_frame
	if clock and is_instance_valid( _budget_timer ):
		_budget_timer.paused = false


# [member noted] fills the open result. An empty phase is a log line. An empty line is a phase name.
func _tell( phase_name:String, line:String ) -> void:
	if noted.is_valid():
		noted.call( phase_name, line )


func _process_phases() -> void:
	if _leaving or _left:
		return

	if _phase_started.resize(Phase.size()) \
	or _phase_msec.resize(Phase.size()) \
	or _phase_err.resize(Phase.size()):
		# FIXME write some error message here.
		return

	_phase_started.fill(false)
	_phase_msec.fill(0.0)
	_phase_err.fill(OK)

	# Each phase starts a fresh budget, including pre and post.
	for phase:Phase in Phase.values():
		if _left:
			return

		_phase_started[phase] = true
		var phase_key:Variant = Phase.find_key( phase )
		var phase_name:String = str( phase_key ) if phase_key != null else ""
		rec( "Phase: %s" % phase_name )
		_tell( phase_name, "" )
		await _paint_progress()

		if phase == Phase.SETUP:
			harness_mark_msec = Time.get_ticks_msec()

		_open_phase = phase
		_arm_phase_budget( phase, phase_name )
		# The body starts as a pass. A check can fail it, and that fail outranks the return.
		if phase == Phase.RUN and status == Status.UNKNOWN:
			runcode = OK

		var phase_ms:int = Time.get_ticks_msec()
		# call_deferred would run the body inside the message-queue flush.
		# The editor progress dialog refuses to open there.
		if Engine.is_editor_hint() and not OS.has_feature( "headless" ):
			_phase_err[ phase ] = await _run_phase( phase )
		else:
			_begin_phase.call_deferred( phase )
			_phase_err[ phase ] = await _phase_ended
		_phase_msec[phase] = ( Time.get_ticks_msec() - phase_ms ) / 1000.0
		rec( "".join( [
			phase_name,
			": ",
			str( Status.find_key( _phase_err[ phase ] ) ),
		] ) )
		_pause_budget()
		await _paint_progress()

		match phase:
			Phase.SETUP:
				setup_s = _phase_msec[phase]
				if status == Status.UNKNOWN and _phase_err[phase] != OK:
					status = Status.FAIL
					status_phase = Phase.SETUP
					runcode = FAILED
			Phase.RUN:
				run_s = _phase_msec[phase]
				if status == Status.UNKNOWN:
					if runcode == OK:
						runcode = _phase_err[phase]
					status = Status.PASS if runcode == OK else Status.FAIL
					status_phase = Phase.RUN
			Phase.CLEANUP:
				cleanup_s = _phase_msec[phase]
				if _phase_err[phase] != OK \
				and ( status == Status.PASS or status == Status.UNKNOWN ):
					status = Status.FAIL
					status_phase = Phase.CLEANUP
					runcode = FAILED

		# A failed or timed-out pre is an abort. Setup must not start.
		if phase == Phase.PRE and ( _hook_failed or status == Status.TIMEOUT ):
			_emit_finished()
			return

		# A failed setup must not start the body or cleanup.
		if phase == Phase.SETUP and status_phase == Phase.SETUP:
			_emit_finished()
			return

	# Post finishes itself when its hooks return. A timeout ends the phase and still has to finish the case.
	_emit_finished()


# Start the phase on this stack. Cancel still releases the wait through [signal _phase_ended].
func _run_phase( which:int ) -> int:
	var got:Array[int] = []
	var take := func( code:int ) -> void:
		got.append( code )
	var bind_err:int = _phase_ended.connect( take, CONNECT_ONE_SHOT )
	if bind_err != OK:
		push_error( "CaseSession._run_phase: connect failed (%s)" % error_string( bind_err ) )

	# Not awaited: cancel emits [signal _phase_ended] while the body is still suspended.
	@warning_ignore( "missing_await" )
	@warning_ignore( "return_value_discarded" )
	_begin_phase( which )
	if got.is_empty():
		await _phase_ended

	if got.is_empty():
		return _phase_code

	return got[ 0 ]


func _begin_phase( which:int ) -> int:
	_phase_code = OK
	_phase_open = true

	match which:
		Phase.PRE:
			_phase_code = await _process_hooks( hooks, Phase.PRE )
		Phase.SETUP:
			@warning_ignore("redundant_await")
			_phase_code = await _body._setup()
		Phase.RUN:
			@warning_ignore("redundant_await")
			_phase_code = await _body._run_test()
		Phase.CLEANUP:
			@warning_ignore("redundant_await")
			_phase_code = await _body._cleanup()
		Phase.POST:
			_phase_code = await _process_hooks( _live_hooks, Phase.POST )

	if _phase_open:
		_phase_open = false
		_phase_ended.emit( _phase_code )

	return _phase_code


## Leave this run. The open phase ends as [constant Status.CANCELLED].
## A pass in cleanup or post is replaced. A failure already stored stays.
func cancel() -> void:
	if _left:
		return

	_stopped = true
	# Cleanup and post run after a pass. Cancel still replaces that pass.
	if status == Status.UNKNOWN or status == Status.PASS:
		status = Status.CANCELLED
		status_phase = _open_phase
		runcode = FAILED
		_note( "cancelled" )

	# Post already started and has not emitted. Do not wait on it.
	if _leaving:
		_emit_finished()
		return

	if _phase_open:
		_phase_open = false
		_phase_code = Status.CANCELLED
		_phase_ended.emit( _phase_code )
		return

	_emit_finished()


func _emit_finished() -> void:
	if _left:
		return

	_fail_for_assert()
	_close_live_log()
	_left = true
	if _live_case == self:
		_live_case = null

	_close()
	_release_hooks()
	finished.emit()


# The captured assertion is the failure. A pass return from the aborted function is 0.
func _fail_for_assert() -> void:
	if _errors == null:
		return

	var capture:Object = _errors
	var hit:Variant = capture.get( &"asserted" )
	if not hit is bool or not hit:
		return

	if runcode == OK:
		runcode = FAILED
	if status == Status.PASS or status == Status.UNKNOWN:
		status = Status.FAIL

#endregion Phases


#region Hooks
#MARK: Hooks
func                        __Hooks__________________              ()->void:pass
# │ _  _          _
# │| || |___  ___| |__ ___
# │| __ / _ \/ _ \ / /(_-<
# │|_||_\___/\___/_\_\/__/
# ╰────────────────────────

# The hook is not awaited, so its work is not joined under the case.
# [signal TR_Hook.done] is connected first so a hook that returns immediately is still counted.
func _process_hooks( pending:Array[TR_Hook], phase:Phase ) -> int:
	var on_done:Callable
	match phase:
		Phase.PRE:
			_live_hooks = []
			_hook_failed = false
			_hooks_code = OK
			if hooks.is_empty():
				rec_dbg( "hooks PRE 0" )
				return OK
			on_done = _on_pre_done
		Phase.SETUP: pass
		Phase.RUN: pass
		Phase.CLEANUP: pass
		Phase.POST:
			_hooks_code = OK
			if _leaving:
				return OK
			_leaving = true
			# A timeout or a cancel already ended the case. An empty hook list has nothing to run.
			if _stopped \
			or status == Status.TIMEOUT \
			or _live_hooks.is_empty():
				rec_dbg( "hooks post skip" )
				_emit_finished()
				return OK
			on_done = _on_post_done

	_hooks_left = pending.size()
	rec_dbg( "hooks %s %d" % [ str( Phase.find_key( phase ) ), _hooks_left ] )
	var started:Array[TR_Hook] = []
	for hook:TR_Hook in pending:
		var err:int = hook.done.connect( on_done.bind( hook ), CONNECT_ONE_SHOT )
		if err != OK:
			push_error( "CaseSession: hook done connect failed (%s)" % error_string( err ) )
			on_done.call( ERR_CANT_CONNECT, hook )
			continue

		started.append( hook )

	# Hooks have no relation to each other so we can defer all calls simultaneously.
	for hook:TR_Hook in started:
		match phase:
			Phase.PRE:
				hook.pre.call_deferred()
			Phase.POST:
				hook.post.call_deferred()

	# A connect miss on the last hook emits before this wait is armed.
	if _hooks_left > 0:
		return await _hooks_ended

	return _hooks_code


# A hook may hold this session. Sections and the card are taken first, then both sides of that link are dropped.
func _release_hooks() -> void:
	_collect_sections()
	used_hooks = PackedStringArray()
	for hook:TR_Hook in hooks:
		var scr:Script = hook.get_script()
		if scr != null and scr.resource_path != "":
			var _added:bool = used_hooks.append( scr.resource_path )
	_fill_card()
	# A hook may hold this session. Dropping both sides breaks that cycle.
	for hook:TR_Hook in hooks:
		hook.release()
	hooks = []
	_live_hooks = []
	card = null


# Copy each hook block before [method TR_Hook.release] drops the owner.
func _collect_sections() -> void:
	for hook:TR_Hook in hooks:
		var got:Variant = hook._section()
		if not got is Dictionary:
			continue
		var row:Dictionary = got
		var title:String = str( row.get( &"name", "" ) ).strip_edges()
		var text:String = str( row.get( &"text", "" ) ).strip_edges()
		var trace:String = str( row.get( &"trace", "" ) ).strip_edges()
		if title == "" or ( text == "" and trace == "" ):
			continue
		var block:Dictionary = { &"name": title, &"text": text }
		if trace != "":
			block[ &"trace" ] = trace
		sections.append( block )


# Each hook may add controls to [member card]. An empty slot stays hidden.
func _fill_card() -> void:
	if card == null \
	or not is_instance_valid( card ):
		return

	for hook:TR_Hook in hooks:
		hook._card( card )

	card.visible = card.get_child_count() > 0

#endregion Hooks


#region Record - Lines, the launch, and stopping the clock.
#MARK: Record
func                        __Record_________________              ()->void:pass
# │ ___                   _
# │| _ \___ __ ___ _ _ __| |
# │|   / -_) _/ _ \ '_/ _` |
# │|_|_\___\__\___/_| \__,_|
# ╰──────────────────────────

func rec_crt( msg:String ) -> void:
	rec( msg, Log.Level.CRITICAL )


func rec_err( msg:String ) -> void:
	rec( msg, Log.Level.ERROR )


func rec_wrn( msg:String ) -> void:
	rec( msg, Log.Level.WARNING )


## Write [param text] when [param level] is inside the options ceiling.
## That line is collected on [member output]. A quieter line is dropped.
func rec( text:String, level:int = Log.Level.NOTICE ) -> void:
	var opts:TR_Opts = TR_Opts.shared() # FIXME, cache this value
	var mask:int = opts.lvl if opts != null else Log.Level.NOTICE
	if not Log.allows( mask, level ):
		return

	# The case keeps the line. Passing this session makes the logger append a second copy.
	Log.lvl( level, text )
	output.append( text )
	_live_write( text )
	_tell( "", text )


func rec_inf( msg:String ) -> void:
	rec( msg, Log.Level.INFO )


func rec_dbg( msg:String ) -> void:
	rec( msg, Log.Level.DEBUG )


func rec_trc( msg:String ) -> void:
	rec( msg, Log.Level.TRACE )


# A stored line has to reach the report and the hooks. A capture hook may be tracing it.
func _note( text:String ) -> void:
	output.append( text )
	_live_write( text )
	_tell( "", text )

	for hook:TR_Hook in hooks:
		hook._message( text )


# Stopping the clock here keeps the report out of the next phase.
func _close() -> void:
	_pause_budget()
	_close_live_log()


# Truncate the live log at the start of this case and keep it open.
func _open_live_log() -> void:
	if _live_log != null:
		return

	var folder:String = ProjectSettings.globalize_path( "user://test_runner_results" )
	var mk:Error = DirAccess.make_dir_recursive_absolute( folder )
	if mk != OK and not DirAccess.dir_exists_absolute( folder ):
		return

	_live_log = FileAccess.open( live_log_file(), FileAccess.WRITE )
	_live_write( "open %s" % case_path )


func _live_write( text:String ) -> void:
	if _live_log == null:
		return

	var stored:bool = _live_log.store_line( text )
	if not stored:
		return

	_live_log.flush()


func _close_live_log() -> void:
	if _live_log == null:
		return

	_live_log.close()
	_live_log = null


# Flags.NEEDS_MAIN_SCENE can only be judged once the tree's current scene is known.
func _note_main_scene() -> void:
	main_scene_started = scene_is_main( scene_tree )


## True when [param host_tree] is showing the project main scene.
## The player scene is the play host. A pack's main-scene setting points at it, and that does not count.
static func scene_is_main( host_tree:SceneTree ) -> bool:
	if player_scene:
		return false

	if host_tree == null \
	or host_tree.current_scene == null:
		return false

	var started:String = str( ProjectSettings.get_setting( "application/run/main_scene", "" ) )
	if started.begins_with( "uid://" ):
		var id:int = ResourceUID.text_to_id( started )
		if ResourceUID.has_id( id ):
			started = ResourceUID.uid_to_path( started )

	return host_tree.current_scene.scene_file_path == started

#endregion Record


#region Paths - Paths from the command line or from CASE_PATHS.
#MARK: Paths
func                        __Paths__________________              ()->void:pass
# │ ___      _   _
# │| _ \__ _| |_| |_  ___
# │|  _/ _` |  _| ' \(_-<
# │|_| \__,_|\__|_||_/__/
# ╰───────────────────────

# Discovery and the shell hand us mixed tokens. Only a project script or a project folder can be a case.
static func _script_paths( items:PackedStringArray ) -> PackedStringArray:
	var paths:Array[String] = []
	for item:String in items:
		var trimmed:String = item.trim_suffix( "/" )
		if not trimmed.begins_with( "res://" ):
			continue
		if trimmed.ends_with( ".gd" ) or DirAccess.open( trimmed ) != null:
			paths.append( trimmed )
	return PackedStringArray( paths )

#endregion Paths
