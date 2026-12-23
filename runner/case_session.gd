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
## hook. Each phase starts the clock from [member phase_budget].
## [method check] and the [code]TEST_[/code] functions record a miss on this run.

const PlayVariant = preload("play_variant.gd")
const CaseSession = preload("case_session.gd")
const StrategySession = preload("uid://yfn2jm4gvf36")

## Level names and the output gate. [method log] and the checks both use it.
const Log = preload( "uid://br7jtx5cntuan" )

# Script errors go to the engine log. The case keeps a copy for the result.
const _ErrorCapture = preload( "res://addons/enetheru.test-runner/runner/error_capture.gd" )
const _HookCatalog = preload( "hook_catalog.gd" )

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

## Process that owns this record. The variant row is the menu entry that starts it.
enum RunHost {
	EDITOR,
	PLAY,
	SCRIPT,
}

## Which hook call is in progress. Pre fills [member _live]. Post ends the case.
enum Phase {
	PRE,
	SETUP,
	RUN,
	CLEANUP,
	POST,
}

const PhaseName:PackedStringArray = [
	"PRE",
	"SETUP",
	"RUN",
	"CLEANUP",
	"POST",
]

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

## One menu row. [member name] is the label. [member token] is the short launch name.
class LaunchDef extends RefCounted:
	var host:RunHost
	var name:String
	var token:String

	func _init( row_host:RunHost, row_name:String, row_token:String ) -> void:
		host = row_host
		name = row_name
		token = row_token


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# >==================================< Host >==================================<

## Process running this record. [enum RunHost.EDITOR] until the host replaces it.
var host:RunHost = RunHost.EDITOR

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

# Ceiling taken at run().
var _log_mask:int = Log.Level.NOTICE

# Level rec() writes. Zero skips the line. Assign this before a line that is not the current level.
var _lvl:int = 0

# The case the service stops from halt. One editor case runs at a time.
static var _live_case:CaseSession

# True once post has started. A late body resume must not finish the case twice.
var _leaving:bool = false

# True once [signal finished] has been emitted.
var _left:bool = false

## True when this run started the main scene and must stop it afterwards.
var main_scene_started:bool = false

## The player scene is this process. A pack names that scene as its main scene so the template boots.
static var player_scene:bool = false

# >=================================< Phase >==================================<

# FIXME, add comment
var _phase_started:Array[bool] = []

# FIXME, add comment
var _phase_err:Array[int] = []

# True while setup, the body, or cleanup is the open wait.
var _phase_open:bool = false

# Result of the wait that just returned. Unused when the budget wins.
var _phase_code:int = OK

# Msec when the open phase's wait started.
var _phase_mark_msec:int = 0

## Seconds for one [enum Phase] when [method TR_Case._configure] names it. An unnamed phase uses [constant _DEFAULT_PHASE_S]. [method extend_phase] adds to one phase.
var phase_budget:Dictionary = {
	Phase.PRE: 5.0,
	Phase.SETUP: 5.0,
	Phase.RUN: 5.0,
	Phase.CLEANUP: 5.0,
	Phase.POST: 5.0,
}

# >================================< Prepare >=================================<

## EditorScript, Play, and ScriptHost, then each added row.
static func launch_order() -> Array[int]:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return []

	opts.ensure_play_variants()
	var order:Array[int] = []
	for variant:PlayVariant in opts.play_variants:
		if variant == null or variant.launch_id < 0:
			continue
		order.append( variant.launch_id )
	return order


## The row for [param id]. Host, label, and token come from that variant.
static func launch_def( id:int ) -> LaunchDef:
	var variant:PlayVariant = variant_by_id( id )
	if variant == null:
		return LaunchDef.new( RunHost.PLAY, "Play", "play_%d" % id )

	var token:String = variant.resource_name
	var label:String = variant.label
	if token == "":
		token = "play_%d" % id
	if label == "":
		label = token

	var which:RunHost = RunHost.PLAY
	match variant.host:
		PlayVariant.HostMode.EDITOR:
			which = RunHost.EDITOR
		PlayVariant.HostMode.SCRIPT:
			which = RunHost.SCRIPT
		_:
			which = RunHost.PLAY
	return LaunchDef.new( which, label, token )


## The play row whose launch id is [param id].
static func variant_by_id( id:int ) -> PlayVariant:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return null

	opts.ensure_play_variants()
	for variant:PlayVariant in opts.play_variants:
		if variant != null and variant.launch_id == id:
			return variant

	return null


## The play row whose [member Resource.resource_name] is [param token].
static func variant_by_token( token:String ) -> PlayVariant:
	if token == "":
		return null

	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return null

	opts.ensure_play_variants()
	for variant:PlayVariant in opts.play_variants:
		if variant != null and variant.resource_name == token:
			return variant

	return null


## The first row whose [member PlayVariant.host] is [param which].
static func variant_for_host( which:PlayVariant.HostMode ) -> PlayVariant:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return null

	opts.ensure_play_variants()
	for variant:PlayVariant in opts.play_variants:
		if variant != null and variant.host == which:
			return variant

	return null


## Launch id of [method variant_for_host]. [code]-1[/code] when that row is missing.
static func launch_id_for_host( which:PlayVariant.HostMode ) -> int:
	var variant:PlayVariant = variant_for_host( which )
	if variant == null:
		return -1
	return variant.launch_id


## Icon for a row. Editor, debug, and release each have one picture.
static func launch_icon( variant:PlayVariant ) -> StringName:
	if variant == null:
		return &"BUG_PLAY"

	match variant.host:
		PlayVariant.HostMode.EDITOR:
			return &"SCRIPT_TEXT_PLAY"
		PlayVariant.HostMode.SCRIPT:
			return &"COG_PLAY"
		_:
			match variant.build:
				PlayVariant.Build.EDITOR:
					return &"PLAY_BOX_EDIT_OUTLINE"
				PlayVariant.Build.RELEASE:
					return &"MOVIE_PLAY"
				_:
					return &"BUG_PLAY"


## Menu row that started this process. [code]TR_LAUNCH[/code] names the variant.
var launch:int = -1

## [method Engine.is_editor_hint] at prepare time.
var hint:bool = false

## TR_Case script path.
var case_path:String = ""

## Token of the variant row that started this process.
var run_kind:String = ""

## Absolute path of this run's json and log, without the extension.
## A walk may set this before the case starts. Empty means this case reserves its own.
var result_path:String = ""

## Strategy child name. Empty when this run is not a named child.
var child_name:String = ""

# >=================================< Hooks >==================================<

## Hooks for this run. Empty skips [method TR_Hook.pre] and [method TR_Hook.post].
## The options list and [member hook_paths] fill it. [method TR_Case._configure] may append.
var hooks:Array[TR_Hook] = []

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

# Instance id to the millisecond that hook finished pre or post.
var _hook_done_msec:Dictionary = {}

# >=================================< Timing >=================================<

## Milliseconds when setup starts. The capture reads this for its pad.
var harness_mark_msec:int = 0

## Seconds each phase took. The key appears when that phase's clock closes.
var phase_s:Dictionary = {}

# Milliseconds when each phase opened. The result orders lines against this.
var phase_msec:Dictionary = {}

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

## Lines [method _note] stored for the report. Each entry is [code]text[/code], [code]msec[/code], and [code]n[/code].
var output:Array = []

# Engine errors captured while this case runs.
var _errors:Logger

## Hook blocks from [method TR_Hook._section]. Each entry keeps the time that hook finished.
var sections:Array = []

## Hook scripts that ran, in install order. Filled before the hooks are dropped.
var used_hooks:PackedStringArray = PackedStringArray()

## Hook failures. [code]hook_pre[/code] and [code]hook_post[/code].
var extra:Dictionary = {}

## Result-card slot. Each hook may add controls here. Null when this run has no card.
var card:Control

## Editor results. Called with one record when a phase starts, a line is stored, or a hook block is stored. Empty when unused.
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
# Earlier phases leave a capture alone. Post is the cleanup wait, and its budget is the limit.
func _on_clock() -> void:
	if _left or not _phase_open:
		return

	_lvl = Log.Level.DEBUG if (_log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0 else 0
	if _lvl != 0:
		var phase_name:String = str( Phase.find_key( _open_phase ) )
		rec( "clock %s" % phase_name )
	if status == Status.UNKNOWN or status == Status.PASS:
		status = Status.TIMEOUT
		status_phase = _open_phase
		runcode = FAILED
		_note( "timeout" )
	if _open_phase == Phase.POST:
		for hook:TR_Hook in hooks:
			var clock_line:String = hook._clock_line()
			if clock_line != "":
				_note( clock_line )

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
# The last signal is the first moment both are known. Post still runs so the hooks can clean up.
func _on_pre_done( code:Error, hook:TR_Hook ) -> void:
	_hook_done_msec[ hook.get_instance_id() ] = Time.get_ticks_msec()
	# Post cleans up every hook whose pre returned, including a failed one.
	_live_hooks.append( hook )
	if code != OK:
		_hook_failed = true
		if _hooks_code == OK:
			_hooks_code = code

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
func _on_post_done( code:Error, hook:TR_Hook ) -> void:
	_hook_done_msec[ hook.get_instance_id() ] = Time.get_ticks_msec()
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
	# One clock node outlives the case. The previous timeout must not fire into a freed session.
	var prior:Node = host_tree.root.get_node_or_null( "CaseClock" )
	if prior is Timer:
		var timer:Timer = prior
		for conn:Dictionary in timer.timeout.get_connections():
			var c:Callable = conn.callable
			timer.timeout.disconnect( c )
		var adopt:int = timer.timeout.connect( _on_clock )
		if adopt != OK:
			push_error( "CaseSession.attach_tree: adopt failed (%s)" % error_string( adopt ) )
		timer.one_shot = true
		timer.paused = true
		# The editor tree can be paused. An inherited timer then never ticks.
		timer.process_mode = Node.PROCESS_MODE_ALWAYS
		_budget_timer = timer
	else:
		var made := Timer.new()
		made.name = "CaseClock"
		made.one_shot = true
		made.paused = true
		made.process_mode = Node.PROCESS_MODE_ALWAYS
		var err:int = made.timeout.connect( _on_clock )
		if err != OK:
			push_error( "CaseSession.attach_tree: connect failed (%s)" % error_string( err ) )
		host_tree.root.add_child( made )
		_budget_timer = made

	# Flags.NEEDS_MAIN_SCENE can only be judged once the tree's current scene is known.
	main_scene_started = scene_is_main( scene_tree )


## The script host has no tree. Its budget is the main loop's [signal iterated].
func attach_loop() -> void:
	scene_tree = null
	main_scene_started = false
	_loop_host = true
	_budget_timer = null
	# The script host counts [signal iterated] instead of a [Timer]. A second connection would time out twice.
	var loop:MainLoop = Engine.get_main_loop()
	if loop == null \
	or not loop.has_signal( &'iterated' ):
		return

	var sig:Signal = Signal( loop, &'iterated' )
	if sig.is_connected( _on_loop_tick ):
		return

	var err:int = sig.connect( _on_loop_tick )
	if err != OK:
		push_error( "CaseSession.attach_loop: connect failed (%s)" % error_string( err ) )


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


## Seconds [param phase] took. Negative when that clock has not closed.
func phase_took( phase:Phase ) -> float:
	if not phase_s.has( phase ):
		return -1.0

	var found:Variant = phase_s[ phase ]
	if found is int:
		var whole:int = found
		return float( whole )

	if found is float:
		var seconds:float = found
		return seconds

	return -1.0


## Add [param seconds] to the budget already stored for [param phase].
func extend_phase( phase:Phase, seconds:float ) -> void:
	phase_budget[ phase ] += seconds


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
	_lvl = Log.Level.DEBUG if (_log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0 else 0
	if _lvl != 0:
		rec( "TEST_EQ_RET(want:'%s' == got:'%s'): %s" % [want_v, got_v, desc] )
	if _test_eq( want_v, got_v, desc ):
		return OK

	runcode = FAILED
	return FAILED


## True when [param want_v] and [param got_v] match. A miss fails the run.
func TEST_EQ( want_v:Variant, got_v:Variant, desc:String = "" ) -> void:
	_lvl = Log.Level.DEBUG if (_log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0 else 0
	if _lvl != 0:
		rec( "TEST_EQ(want:'%s' == got:'%s'): %s" % [want_v, got_v, desc] )
	if _test_eq( want_v, got_v, desc ):
		return

	runcode = FAILED


## True when [param want_v] and [param got_v] are approximately equal.
## Returns [constant OK] or [constant FAILED].
func TEST_APPROX_RET( want_v:float, got_v:float, desc:String = "" ) -> int:
	_lvl = Log.Level.DEBUG if (_log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0 else 0
	if _lvl != 0:
		rec( "TEST_APPROX_RET(want:'%s' ~= got:'%s'): %s" % [want_v, got_v, desc] )
	if _test_approx( want_v, got_v, desc ):
		return OK

	runcode = FAILED
	return FAILED


## True when [param want_v] and [param got_v] are approximately equal.
func TEST_APPROX( want_v:float, got_v:float, desc:String = "" ) -> void:
	_lvl = Log.Level.DEBUG if (_log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0 else 0
	if _lvl != 0:
		rec( "TEST_APPROX(want:'%s' ~= got:'%s'): %s" % [want_v, got_v, desc] )
	if _test_approx( want_v, got_v, desc ):
		return

	runcode = FAILED


## True when [param value] is truthy. A miss fails the run.
## Returns [constant OK] or [constant FAILED].
func TEST_TRUE_RET( value:Variant, desc:String = "" ) -> int:
	_lvl = Log.Level.DEBUG if (_log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0 else 0
	if _lvl != 0:
		rec( "TEST_TRUE_RET('%s'): %s" % [value, desc] )
	if _test_true( value, desc ):
		return OK

	runcode = FAILED
	return FAILED


## True when [param value] is truthy. A miss fails the run.
func TEST_TRUE( value:Variant, desc:String = "" ) -> void:
	_lvl = Log.Level.DEBUG if (_log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0 else 0
	if _lvl != 0:
		rec( "TEST_TRUE('%s'): %s" % [value, desc] )
	if _test_true( value, desc ):
		return

	runcode = FAILED


## True when [param value] is falsy. A miss fails the run.
## Returns [constant OK] or [constant FAILED].
func TEST_FALSE_RET( value:Variant, desc:String = "" ) -> int:
	_lvl = Log.Level.DEBUG if (_log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0 else 0
	if _lvl != 0:
		rec( "TEST_FALSE_RET('%s'): %s" % [value, desc] )
	if _test_false( value, desc ):
		return OK

	runcode = FAILED
	return FAILED


## True when [param value] is falsy. A miss fails the run.
func TEST_FALSE( value:Variant, desc:String = "" ) -> void:
	_lvl = Log.Level.DEBUG if (_log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0 else 0
	if _lvl != 0:
		rec( "TEST_FALSE('%s'): %s" % [value, desc] )
	if _test_false( value, desc ):
		return

	runcode = FAILED


## True when [param val1] [param op] [param val2] holds. [param op] is a [enum Variant.Operator].
## Returns [constant OK] or [constant FAILED].
func TEST_OP_RET( val1:Variant, op:int, val2:Variant, desc:String = "" ) -> int:
	_lvl = Log.Level.DEBUG if (_log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0 else 0
	if _lvl != 0:
		rec( "TEST_OP_RET('%s', %s, '%s'): %s" % [val1, op_string[op], val2, desc] )
	if _test_op( val1, op, val2, desc ):
		return OK

	runcode = FAILED
	return FAILED


## True when [param val1] [param op] [param val2] holds. [param op] is a [enum Variant.Operator].
func TEST_OP( val1:Variant, op:int, val2:Variant, desc:String = "" ) -> void:
	_lvl = Log.Level.DEBUG if (_log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0 else 0
	if _lvl != 0:
		rec( "TEST_OP('%s', %s, '%s'): %s" % [val1, op_string[op], val2, desc] )
	if _test_op( val1, op, val2, desc ):
		return

	runcode = FAILED


## Drop one captured assertion that contains [param message].
## A debug guard the case calls on purpose. Any other assertion still fails the run.
func accept_assert( message:String ) -> void:
	if _errors == null:
		return

	var stored:Variant = _errors.get( &"lines" )
	if not stored is Array:
		return

	var kept:Array[String] = []
	var dropped:bool = false
	for line:Variant in stored:
		var text:String = str( line )
		if not dropped and text.contains( message ):
			dropped = true
			continue

		kept.append( text )

	_errors.set( &"lines", kept )
	if not dropped:
		return

	var still:bool = false
	for text:String in kept:
		if text.contains( "Assertion failed" ):
			still = true
			break

	_errors.set( &"asserted", still )


# Store [param msg] as a Godot error line and send that line to the editor output.
# The first line is [code]file:line - message[/code]. Later lines stay as written.
func _note_fail( msg:String ) -> void:
	var lines:PackedStringArray = msg.split( "\n", false )
	var head:String = lines[0] if not lines.is_empty() else msg
	# First frame outside this session. [code]res://file.gd:line[/code].
	var site:String = ""
	var stack:Array = get_stack()
	for frame:Dictionary in stack:
		var source:String = str( frame.source )
		if source.is_empty() or source.ends_with( "/case_session.gd" ) or source.ends_with( "/logging.gd" ):
			continue

		var line_no:int = frame.line
		site = "%s:%d" % [ source, line_no ]
		break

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
			run_host:RunHost = RunHost.EDITOR,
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
		missing.output.append( TR_Result.mark( missing.reason ) )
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
	# The dock and a batch share one line cap. The end of a failure has to stay visible.
	if row.output.size() <= MAX_OUTPUT_LINES:
		row.output = row.output.duplicate()
	else:
		var skip:int = row.output.size() - MAX_OUTPUT_LINES
		var first:Variant = row.output[ skip ]
		var capped:Array = []
		capped.append( {
			&"text": "… (%d earlier lines omitted)" % skip,
			&"msec": TR_Result.line_msec( first ),
			&"n": TR_Result.line_n( first ) - 1,
		} )
		for i:int in range( skip, row.output.size() ):
			capped.append( row.output[ i ] )
		row.output = capped

	return row


## Starts the case. [signal finished] fires when the case has left, including an early return.
## This call does not await the hooks or the body.
func run( case:TR_Case ) -> void:
	var opts:TR_Opts = TR_Opts.shared()
	_log_mask = opts.logging_level if opts != null else Log.Level.NOTICE
	_lvl = Log.Level.NOTICE if (_log_mask & Log.Level.EXCLUSIVE_NOTICE) != 0 else 0

	# This function returns before any hook suspends, so a hook is not its child. The body is a later call.
	_live_case = self
	_body = case
	# A case that cannot run on this host should refuse before hooks or the clock start.
	var case_script:GDScript = case.get_script()
	var script_path:String = ""
	if case_script != null:
		script_path = case_script.resource_path
	# A strategy builds the body in memory. The starter's path stays.
	if script_path == "":
		script_path = case_path

	_prepare( script_path )
	case.session = self

	if not _loop_host \
	and _budget_timer == null:
		refuse( "no clock" )
		_emit_finished()
		return

	var mask:int = script_features( case_script )
	var why:String = ""
	match mask:
		_ when (mask & TR_Case.Flags.EDITOR_ONLY) != 0 \
		and host != RunHost.EDITOR:
			why = "editor_only"
		_ when (mask & TR_Case.Flags.PLAY_ONLY) != 0 \
		and host != RunHost.PLAY:
			why = "play_only"
		_ when (mask & TR_Case.Flags.NEEDS_MAIN_SCENE) != 0 \
		and not main_scene_started:
			why = "needs_main_scene"
		_ when (mask & TR_Case.Flags.NEEDS_TREE) != 0 \
		and scene_tree == null:
			why = "needs_tree"
		_ when (mask & TR_Case.Flags.NEEDS_WINDOW) != 0 \
		and DisplayServer.get_name() == "headless":
			why = "needs_window"
		_ when (mask & TR_Case.Flags.ASSERT) != 0 \
		and is_release_pack( launch ):
			why = "assert"

	if why != "":
		refuse( why )
		_emit_finished()
		return

	# A missing hook the case asked for fails the run. An optional hook that declines does not.
	var forced:PackedStringArray = hook_paths.duplicate()
	var optional:PackedStringArray = PackedStringArray()
	if load_listed_hooks:
		optional = _HookCatalog.paths()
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
		_emit_finished()
		return

	# The case may name a phase budget and append hooks. That step must finish before any hook runs.
	# Void, and not awaited. An override that awaits is outside this step.
	case._configure()
	for hook:TR_Hook in hooks:
		hook._bind_host( self )

	# Each phase starts its own wait. A reused timer must not fire before that.
	if is_instance_valid( _budget_timer ):
		_budget_timer.paused = true
	_loop_deadline_msec = 0

	# Script errors go to the engine log. Keep a copy on this case.
	_errors = _ErrorCapture.new()
	OS.add_logger( _errors )
	if _lvl != 0:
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


## Fields the hosts share.
func record() -> TR_Result:
	# Captured script errors belong on the result. The logger does not outlive the case.
	if _errors != null:
		OS.remove_logger( _errors )
		var capture:Object = _errors
		_errors = null
		var stored:Variant = capture.get( &"lines" )
		if stored is Array:
			for line:Variant in stored:
				output.append( TR_Result.mark( str( line ) ) )

	var row:TR_Result = TR_Result.from_run(
			status, runcode, host, launch, hint, case_path,
			output, sections, extra, reason )
	row.output_path = result_path
	row.phase = status_phase
	# One row per phase that started. Order is [enum Phase].
	var phases:Array = []
	for phase:int in Phase.values():
		if phase >= _phase_started.size() or not _phase_started[ phase ]:
			continue
		var key:Variant = Phase.find_key( phase )
		var name:String = str( key ) if key != null else str( phase )
		var duration:float = 0.0
		var took:float = phase_took( phase )
		if took >= 0.0:
			duration = took
		var code:int = OK
		if phase < _phase_err.size():
			code = _phase_err[ phase ]
		var started:int = 0
		var stored_msec:Variant = phase_msec.get( phase, 0 )
		if stored_msec is int:
			started = stored_msec
		phases.append( {
			&"name": name,
			&"duration": duration,
			&"code": code,
			&"msec": started,
		} )
	row.phases = phases
	row.hooks = used_hooks.duplicate()
	return row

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
## [method TR_Case._features] is not one of these. Anything other than a bool is not set.
static func script_flag( scr:Script, key:String ) -> bool:
	var found:Variant = script_const( scr, key, false )
	if found is bool:
		var flag:bool = found
		return flag

	return false


## [method TR_Case._features] on [param scr]. A missing script requires nothing.
static func script_features( scr:Script ) -> int:
	if scr == null:
		return 0

	var found:Variant = scr.call( &"_features" )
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
## A case joins the launch already opened for the executable it can share.
## [code]OWN_PROCESS[/code] opens its own launch. Two of those stay apart.
## A window case does not share a launch with a case that can run headless.
## Paths inside one launch keep their order from [param paths].
static func launch_batches( paths:PackedStringArray ) -> Array[PackedStringArray]:
	var groups:Array = []
	var headless_at:int = -1
	var window_at:int = -1
	var cache:Dictionary = {}
	for path:String in paths:
		if owns_process( path ):
			var alone:Array[String] = []
			alone.append( path )
			groups.append( alone )
			continue

		var window:bool = _needs_window( path, cache )
		var slot:int = window_at if window else headless_at
		if slot < 0:
			slot = groups.size()
			groups.append( Array() )
			if window:
				window_at = slot
			else:
				headless_at = slot

		var bucket:Array = groups[ slot ]
		bucket.append( path )
		groups[ slot ] = bucket

	var batches:Array[PackedStringArray] = []
	for item:Variant in groups:
		var members:Array = item
		batches.append( PackedStringArray( members ) )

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
	# A folder is one executable, so one child that needs a window opens it for that launch.
	var window:bool = false
	if key.ends_with( ".gd" ):
		# The bit lives on the case. A strategy keeps it on a child, so the child has to be read too.
		if ResourceLoader.exists( key ):
			var loaded:Resource = load( key )
			if loaded is Script:
				var scr:Script = loaded
				if is_case_script( scr ):
					window = (script_features( scr ) & TR_Case.Flags.NEEDS_WINDOW) != 0
				elif StrategySession.is_strategy_script( scr ):
					# A strategy this process cannot construct may still hold a window case. Open a window rather than refuse that case later.
					if loaded is GDScript:
						var gd:GDScript = loaded
						if not gd.can_instantiate():
							window = true
						else:
							var made:Variant = gd.new()
							if made is TR_Strategy:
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
											window = true
											break

									var child_path:Variant = child.get( &"path" )
									if child_path is String:
										var next:String = child_path
										if _needs_window( next, cache ):
											window = true
											break
	elif StrategySession.is_dir( key ):
		for file_name:String in StrategySession.row_files( key ):
			if _needs_window( key.path_join( file_name ), cache ):
				window = true
				break

		if not window:
			for dir_name:String in DirAccess.get_directories_at( key ):
				if dir_name.begins_with( "." ):
					continue

				if _needs_window( key.path_join( dir_name ), cache ):
					window = true
					break

	cache[ key ] = window
	return window


## Read a numeric constant from [param scr]. An int becomes seconds. Anything else returns [param fallback].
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
## [param flags] is the mask from [method TR_Case._features] or [method TR_Strategy._features].
## The script is not constructed.
## The editor runs any row. A case and a strategy use the same mask on every other host.
## [constant TR_Case.Flags.ASSERT] stays off a release pack.
## [constant TR_Case.Flags.EDITOR_ONLY] stays on the editor.
## [constant TR_Case.Flags.PLAY_ONLY] stays on a play host.
## The script host also refuses [constant TR_Case.Flags.NEEDS_TREE], [constant TR_Case.Flags.NEEDS_WINDOW], and [constant TR_Case.Flags.NEEDS_MAIN_SCENE].
static func launch_allows( id:int, scr:Script, flags:int ) -> bool:
	var which:RunHost = launch_def( id ).host
	if which == RunHost.EDITOR:
		return true

	if not is_case_script( scr ) and not StrategySession.is_strategy_script( scr ):
		return false

	return running_allows( id, flags )


## Paths from [param paths] that [method launch_allows] accepts.
## A folder stays. The walk judges each file when it opens that folder.
static func launch_paths( id:int, paths:PackedStringArray ) -> PackedStringArray:
	var kept:Array[String] = []
	for path:String in paths:
		if path_runs( id, path ):
			kept.append( path )

	return PackedStringArray( kept )


## True when [param path] may run for [param id].
## A folder stays, and a script that is neither a case nor a strategy stays.
static func path_runs( id:int, path:String ) -> bool:
	if not path.ends_with( ".gd" ) or not ResourceLoader.exists( path ):
		return true

	var loaded:Resource = load( path )
	if not loaded is Script:
		return true

	var scr:Script = loaded
	if not is_case_script( scr ) and not StrategySession.is_strategy_script( scr ):
		return true

	return running_allows( id, script_features( scr ) )


## Launch id for the variant named by [code]TR_LAUNCH[/code]. [code]-1[/code] when that row is missing.
static func detect_launch() -> int:
	var token:String = OS.get_environment( "TR_LAUNCH" )
	var marked:PlayVariant = variant_by_token( token )
	if marked == null:
		return -1
	return marked.launch_id


# A release build refuses an assert case.
static func is_release_pack( id:int ) -> bool:
	var variant:PlayVariant = variant_by_id( id )
	if variant == null:
		return false
	return variant.build == PlayVariant.Build.RELEASE


# One mask for a case and a strategy. The editor runs any mask.
static func running_allows( id:int, flags:int ) -> bool:
	var which:RunHost = launch_def( id ).host
	if which == RunHost.EDITOR:
		return true

	if is_release_pack( id ) \
	and (flags & TR_Case.Flags.ASSERT) != 0:
		return false

	if (flags & TR_Case.Flags.EDITOR_ONLY) != 0:
		return false

	if (flags & TR_Case.Flags.PLAY_ONLY) != 0:
		return which == RunHost.PLAY

	if which == RunHost.SCRIPT:
		return (flags & TR_Case.Flags.NEEDS_TREE) == 0 \
			and (flags & TR_Case.Flags.NEEDS_WINDOW) == 0 \
			and (flags & TR_Case.Flags.NEEDS_MAIN_SCENE) == 0

	return true


## Lines written as the case runs. A crash leaves this file behind.
static func live_log_file() -> String:
	return TR_Opts.output_folder().path_join( "live.log" )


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

## Absolute path for one run, without an extension. Empty when the pattern is refused.
static func reserve_result( script_path:String, runner:String ) -> String:
	var stamp:String = Time.get_datetime_string_from_system( false, true )
	stamp = stamp.replace( ":", "-" ).replace( " ", "_" )
	var pattern:String = TR_Opts.DEFAULT_RESULT_PATTERN
	var opts:TR_Opts = TR_Opts.shared()
	if opts != null and not opts.output_file_pattern.strip_edges().is_empty():
		pattern = opts.output_file_pattern.strip_edges()

	var has_seq:bool = pattern.contains( "{seq}" )
	var rel:String = _result_rel( script_path, runner, stamp, "", pattern )
	if rel.is_empty():
		return ""

	var root:String = TR_Opts.output_folder()
	var run_id:String = root.path_join( rel )
	# A second file with this name must not replace the first.
	var base:String = run_id
	var clash:int = 1
	while FileAccess.file_exists( run_id + ".json" ):
		clash += 1
		var seq_text:String = "_%d" % clash
		var next_id:String = base + seq_text
		if has_seq:
			var next_rel:String = _result_rel( script_path, runner, stamp, seq_text, pattern )
			if next_rel.is_empty():
				return ""
			next_id = root.path_join( next_rel )
		if next_id.is_empty() or next_id == run_id:
			return ""
		run_id = next_id

	return run_id


# Called again with _N when that json already exists, so {seq} can carry the suffix.
static func _result_rel(
		script_path:String,
		runner:String,
		stamp:String,
		seq_text:String,
		pattern:String ) -> String:
	var text:String = pattern.strip_edges().replace( "\\", "/" )
	if text.is_empty():
		text = TR_Opts.DEFAULT_RESULT_PATTERN
	if text.begins_with( "/" ) or ( text.length() >= 2 and text.substr( 1, 1 ) == ":" ):
		return ""

	var script_name:String = script_path.get_file().get_basename()
	if script_name.is_empty():
		script_name = "run"

	var rel_dir:String = script_path.trim_prefix( "res://" ).get_base_dir().replace( "\\", "/" )
	if rel_dir == ".":
		rel_dir = ""

	var flat:String = script_name
	if not rel_dir.is_empty():
		flat = "%s-%s" % [ rel_dir.replace( "/", "-" ), script_name ]

	var date:String = stamp
	var clock:String = ""
	var split_at:int = stamp.find( "_" )
	if split_at >= 0:
		date = stamp.substr( 0, split_at )
		clock = stamp.substr( split_at + 1 )

	var tags:Dictionary = {
		"dir": rel_dir,
		"name": script_name,
		"flat": flat,
		"runner": runner,
		"date": date,
		"clock": clock,
		"time": stamp,
		"seq": seq_text,
	}
	var built:String = ""
	var i:int = 0
	while i < text.length():
		var open:int = text.find( "{", i )
		if open < 0:
			built += text.substr( i )
			break

		built += text.substr( i, open - i )
		var close:int = text.find( "}", open + 1 )
		if close < 0:
			built += text.substr( open )
			break

		var key:String = text.substr( open + 1, close - open - 1 )
		if tags.has( key ):
			built += str( tags[ key ] )
		else:
			built += text.substr( open, close - open + 1 )
		i = close + 1

	built = built.replace( "\\", "/" )
	var kept:Array[String] = []
	for part:String in built.split( "/", false ):
		if part == "." or part == "..":
			return ""

		var clean:String = part.replace( "<", "" ).replace( ">", "" ).replace( ":", "" )
		clean = clean.replace( "\"", "" ).replace( "|", "" ).replace( "?", "" ).replace( "*", "" )
		clean = clean.strip_edges()
		while clean.ends_with( "." ):
			clean = clean.trim_suffix( "." )
		if clean.is_empty():
			continue

		kept.append( clean )

	if kept.is_empty():
		return ""
	return "/".join( kept )


# The report needs the path and the kind before the case changes the budget.
func _prepare( script_path:String = "" ) -> void:
	var detected:int = detect_launch()
	if detected >= 0:
		launch = detected
	hint = Engine.is_editor_hint()
	if script_path != "":
		case_path = script_path
	run_kind = launch_def( launch ).token
	if result_path.is_empty():
		result_path = reserve_result( case_path, run_kind )
	# Truncate the live log at the start of this case and keep it open.
	if _live_log != null:
		return

	var folder:String = TR_Opts.output_folder()
	var mk:Error = DirAccess.make_dir_recursive_absolute( folder )
	if mk != OK and not DirAccess.dir_exists_absolute( folder ):
		return

	_live_log = FileAccess.open( live_log_file(), FileAccess.WRITE )
	_live_write( "open %s" % case_path )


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
# A missing path stays on. False turns that hook off.
func _load_hook_paths( seen:Dictionary, paths:PackedStringArray, forced:bool ) -> String:
	var enabled_hooks:Dictionary[String, bool] = {}
	if not forced:
		var listed:TR_Opts = TR_Opts.shared()
		if listed != null:
			enabled_hooks = listed.enabled_hooks

	for path:String in paths:
		if path.is_empty() \
		or seen.has( path ):
			continue
		if not forced:
			# A missing path stays on. False turns that hook off.
			var skipped:bool = hook_skip.has( path )
			if enabled_hooks.has( path ) and not enabled_hooks[ path ]:
				skipped = true
			if skipped:
				continue

		# Load [param path]. An empty string means the hook declined.
		# Any other string is why it failed. A [TR_Hook] is the instance.
		var gd:GDScript = _HookCatalog.script_for( path )
		var made:Variant = null
		if gd != null:
			made = _hook_from_script( gd, forced )
		elif not forced:
			made = "missing"
		elif not ResourceLoader.exists( path ):
			made = "missing"
		else:
			# A case constant names a script the scan did not keep.
			var loaded:Resource = load( path )
			if not loaded is GDScript:
				made = "not a script"
			else:
				var outside:GDScript = loaded
				if not outside.can_instantiate():
					made = "cannot instantiate"
				else:
					made = _hook_from_script( outside, true )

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

#endregion Open


#region Phases
#MARK: Phases
func                        __Phases_________________              ()->void:pass
# │ ___ _
# │| _ \ |_  __ _ ___ ___ ___
# │|  _/ ' \/ _` (_-</ -_|_-<
# │|_| |_||_\__,_/__/\___/__/
# ╰───────────────────────────

# The record just stored. The card and the inspector read it.
func _emit( piece:Dictionary ) -> void:
	if noted.is_valid():
		noted.call( piece )


func _process_phases() -> void:
	if _leaving or _left:
		return

	if _phase_started.resize(Phase.size()) \
	or _phase_err.resize(Phase.size()):
		# FIXME write some error message here.
		return

	_phase_started.fill(false)
	_phase_err.fill(OK)
	phase_s.clear()

	# Pre starts after this returns, so this walk is not the parent of the phases.
	# The queue runs it in this same flush. Nothing waits for another frame.
	_phase_pre.call_deferred()


# Hooks before setup. A failure or a timeout ends the case.
func _phase_pre() -> void:
	if _left:
		return

	_open_phase_clock( Phase.PRE )
	var started_msec:int = _phase_mark_msec
	# call_deferred would run the body inside the message-queue flush.
	# The editor progress dialog refuses to open there.
	var code:int = OK
	if Engine.is_editor_hint() \
	and not OS.has_feature( "headless" ):
		# Start pre on this stack. Cancel still releases the wait through [signal _phase_ended].
		var got:Array[int] = []
		var take := func( ended:int ) -> void:
			got.append( ended )
		var bind_err:int = _phase_ended.connect( take, CONNECT_ONE_SHOT )
		if bind_err != OK:
			push_error( "CaseSession._phase_pre: connect failed (%s)" % error_string( bind_err ) )

		# Not awaited: cancel emits [signal _phase_ended] while pre is still suspended.
		@warning_ignore( "missing_await" )
		_body_pre()
		if got.is_empty():
			await _phase_ended

		if got.is_empty():
			code = _phase_code
		else:
			code = got[ 0 ]
	else:
		_body_pre.call_deferred()
		code = await _phase_ended
	_phase_err[ Phase.PRE ] = code
	_close_phase_clock( Phase.PRE, started_msec )

	# The procedure stops. Post still asks the hooks to clean up.
	if _hook_failed \
	or status == Status.CANCELLED \
	or status == Status.FAIL \
	or status == Status.TIMEOUT:
		_phase_post.call_deferred()
		return

	# Deferred so this function returns first and is not setup's parent. Still this flush.
	if not _left:
		_phase_setup.call_deferred()


# The case setup. A failure ends the case before the body.
func _phase_setup() -> void:
	if _left:
		return

	_open_phase_clock( Phase.SETUP )
	var started_msec:int = _phase_mark_msec
	# call_deferred would run the body inside the message-queue flush.
	# The editor progress dialog refuses to open there.
	var code:int = OK
	if Engine.is_editor_hint() \
	and not OS.has_feature( "headless" ):
		# Start setup on this stack. Cancel still releases the wait through [signal _phase_ended].
		var got:Array[int] = []
		var take := func( ended:int ) -> void:
			got.append( ended )
		var bind_err:int = _phase_ended.connect( take, CONNECT_ONE_SHOT )
		if bind_err != OK:
			push_error( "CaseSession._phase_setup: connect failed (%s)" % error_string( bind_err ) )

		# Not awaited: cancel emits [signal _phase_ended] while setup is still suspended.
		@warning_ignore( "missing_await" )
		_body_setup()
		if got.is_empty():
			await _phase_ended

		if got.is_empty():
			code = _phase_code
		else:
			code = got[ 0 ]
	else:
		_body_setup.call_deferred()
		code = await _phase_ended
	_phase_err[ Phase.SETUP ] = code
	_close_phase_clock( Phase.SETUP, started_msec )
	if status == Status.UNKNOWN and code != OK:
		status = Status.FAIL
		status_phase = Phase.SETUP
		runcode = FAILED

	# A failed setup must not start the body. Post still asks the hooks to clean up.
	if status == Status.CANCELLED \
	or status == Status.FAIL \
	or status == Status.TIMEOUT:
		_phase_post.call_deferred()
		return

	if not _left:
		_phase_run.call_deferred()


# The case body. A pass stands until a check fails it.
func _phase_run() -> void:
	if _left:
		return

	_open_phase_clock( Phase.RUN )
	# The body starts as a pass. A check can fail it, and that fail outranks the return.
	if status == Status.UNKNOWN:
		runcode = OK

	var started_msec:int = _phase_mark_msec
	# call_deferred would run the body inside the message-queue flush.
	# The editor progress dialog refuses to open there.
	var code:int = OK
	if Engine.is_editor_hint() \
	and not OS.has_feature( "headless" ):
		# Start the body on this stack. Cancel still releases the wait through [signal _phase_ended].
		var got:Array[int] = []
		var take := func( ended:int ) -> void:
			got.append( ended )
		var bind_err:int = _phase_ended.connect( take, CONNECT_ONE_SHOT )
		if bind_err != OK:
			push_error( "CaseSession._phase_run: connect failed (%s)" % error_string( bind_err ) )

		# Not awaited: cancel emits [signal _phase_ended] while the body is still suspended.
		@warning_ignore( "missing_await" )
		_body_run()
		if got.is_empty():
			await _phase_ended

		if got.is_empty():
			code = _phase_code
		else:
			code = got[ 0 ]
	else:
		_body_run.call_deferred()
		code = await _phase_ended
	_phase_err[ Phase.RUN ] = code
	_close_phase_clock( Phase.RUN, started_msec )
	if status == Status.UNKNOWN:
		if runcode == OK:
			runcode = _phase_err[ Phase.RUN ]
		status = Status.PASS if runcode == OK else Status.FAIL
		status_phase = Phase.RUN

	# Cancel and the run budget end the procedure. A failed body still runs cleanup.
	if status == Status.CANCELLED or status == Status.TIMEOUT:
		_phase_post.call_deferred()
		return

	if not _left:
		_phase_cleanup.call_deferred()


# The case cleanup. A failure fails a run that was passing.
func _phase_cleanup() -> void:
	if _left:
		return

	_open_phase_clock( Phase.CLEANUP )
	var started_msec:int = _phase_mark_msec
	# call_deferred would run the body inside the message-queue flush.
	# The editor progress dialog refuses to open there.
	var code:int = OK
	if Engine.is_editor_hint() \
	and not OS.has_feature( "headless" ):
		# Start cleanup on this stack. Cancel still releases the wait through [signal _phase_ended].
		var got:Array[int] = []
		var take := func( ended:int ) -> void:
			got.append( ended )
		var bind_err:int = _phase_ended.connect( take, CONNECT_ONE_SHOT )
		if bind_err != OK:
			push_error( "CaseSession._phase_cleanup: connect failed (%s)" % error_string( bind_err ) )

		# Not awaited: cancel emits [signal _phase_ended] while cleanup is still suspended.
		@warning_ignore( "missing_await" )
		_body_cleanup()
		if got.is_empty():
			await _phase_ended

		if got.is_empty():
			code = _phase_code
		else:
			code = got[ 0 ]
	else:
		_body_cleanup.call_deferred()
		code = await _phase_ended
	_phase_err[ Phase.CLEANUP ] = code
	_close_phase_clock( Phase.CLEANUP, started_msec )
	if code != OK \
	and ( status == Status.PASS or status == Status.UNKNOWN ):
		status = Status.FAIL
		status_phase = Phase.CLEANUP
		runcode = FAILED

	if not _left:
		_phase_post.call_deferred()


# Hooks after the procedure. A timeout still has to finish the case.
func _phase_post() -> void:
	if _left:
		return

	_open_phase_clock( Phase.POST )
	var started_msec:int = _phase_mark_msec
	# call_deferred would run the body inside the message-queue flush.
	# The editor progress dialog refuses to open there.
	var code:int = OK
	if Engine.is_editor_hint() \
	and not OS.has_feature( "headless" ):
		# Start post on this stack. Cancel still releases the wait through [signal _phase_ended].
		var got:Array[int] = []
		var take := func( ended:int ) -> void:
			got.append( ended )
		var bind_err:int = _phase_ended.connect( take, CONNECT_ONE_SHOT )
		if bind_err != OK:
			push_error( "CaseSession._phase_post: connect failed (%s)" % error_string( bind_err ) )

		# Not awaited: cancel emits [signal _phase_ended] while post is still suspended.
		@warning_ignore( "missing_await" )
		_body_post()
		if got.is_empty():
			await _phase_ended

		if got.is_empty():
			code = _phase_code
		else:
			code = got[ 0 ]
	else:
		_body_post.call_deferred()
		code = await _phase_ended
	_phase_err[ Phase.POST ] = code
	_close_phase_clock( Phase.POST, started_msec )

	# Post's own hooks finish the case when they return. A timeout does not.
	if not _left:
		_emit_finished()


# Name, budget, and the start msec for [param phase].
func _open_phase_clock( phase:Phase ) -> void:
	_phase_started[ phase ] = true
	var note_phase:bool = ( _log_mask & Log.Level.EXCLUSIVE_NOTICE ) != 0
	var note_debug:bool = ( _log_mask & Log.Level.EXCLUSIVE_DEBUG ) != 0
	if note_phase:
		rec( "Phase: %s" % PhaseName[phase] )
	# The card hears the phase name.
	var phase_name:String = PhaseName[phase]
	if phase_name != "" and noted.is_valid():
		noted.call( { &"kind": &"phase", &"name": phase_name } )

	if phase == Phase.SETUP:
		harness_mark_msec = Time.get_ticks_msec()

	_open_phase = phase
	# One full budget for this phase. The previous phase does not spend it.
	var seconds:float = phase_budget[phase]
	if note_debug:
		rec( "budget %s %.3f" % [ PhaseName[phase], seconds ], Log.Level.DEBUG )
	if is_instance_valid( _budget_timer ):
		_budget_timer.paused = false
		_budget_timer.wait_time = seconds
		_budget_timer.start()
	else:
		_loop_deadline_msec = Time.get_ticks_msec() + int( seconds * 1000.0 )

	_phase_mark_msec = Time.get_ticks_msec()
	phase_msec[ phase ] = _phase_mark_msec


# Duration and the phase line. [member _phase_err] is already stored.
func _close_phase_clock( phase:Phase, started_msec:int ) -> void:
	phase_s[ phase ] = ( Time.get_ticks_msec() - started_msec ) / 1000.0
	if status == Status.CANCELLED:
		_phase_err[ phase ] = Status.CANCELLED
	if ( _log_mask & Log.Level.EXCLUSIVE_NOTICE ) != 0:
		rec( "".join( [
			PhaseName[phase],
			": ",
			str( Status.find_key( _phase_err[ phase ] ) ),
		] ) )
	if is_instance_valid( _budget_timer ):
		_budget_timer.paused = true
	_loop_deadline_msec = 0


# Run the pre hooks and end the phase wait.
func _body_pre() -> void:
	_phase_code = OK
	_phase_open = true
	_phase_code = await _process_hooks( hooks, Phase.PRE )
	if _phase_open:
		_phase_open = false
		_phase_ended.emit( _phase_code )


# Run setup and end the phase wait.
func _body_setup() -> void:
	_phase_code = OK
	_phase_open = true
	@warning_ignore( "redundant_await" )
	_phase_code = await _body._setup()
	if _phase_open:
		_phase_open = false
		_phase_ended.emit( _phase_code )


# Run the case body and end the phase wait.
func _body_run() -> void:
	_phase_code = OK
	_phase_open = true
	@warning_ignore( "redundant_await" )
	_phase_code = await _body._run_test()
	if _phase_open:
		_phase_open = false
		_phase_ended.emit( _phase_code )


# Run cleanup and end the phase wait.
func _body_cleanup() -> void:
	_phase_code = OK
	_phase_open = true
	@warning_ignore( "redundant_await" )
	_phase_code = await _body._cleanup()
	if _phase_open:
		_phase_open = false
		_phase_ended.emit( _phase_code )


# Run the post hooks and end the phase wait.
func _body_post() -> void:
	_phase_code = OK
	_phase_open = true
	_phase_code = await _process_hooks( hooks, Phase.POST )
	if _phase_open:
		_phase_open = false
		_phase_ended.emit( _phase_code )


## Leave this run. The open phase ends as [constant Status.CANCELLED].
## A pass in cleanup or post is replaced. A failure already stored stays.
## The hooks finish their own cleanup in post. This does not drop the session.
func cancel() -> void:
	if _left:
		return

	# Cleanup and post run after a pass. Cancel still replaces that pass.
	if status == Status.UNKNOWN or status == Status.PASS:
		status = Status.CANCELLED
		status_phase = _open_phase
		runcode = FAILED
		_note( "cancelled" )

	# The caller is a hook that will not return. It must not hold the phase open.
	# Hooks already in pre still finish. Post is where every hook cleans up.
	if _open_phase == Phase.PRE or _open_phase == Phase.POST:
		if _hooks_left > 0:
			_hooks_left -= 1
		if _hooks_left > 0:
			return
		_hooks_ended.emit( _hooks_code )
		if _open_phase == Phase.POST:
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

	# The captured assertion is the failure. A pass return from the aborted function is 0.
	if _errors != null:
		var capture:Object = _errors
		var hit:Variant = capture.get( &"asserted" )
		if hit is bool and hit:
			if runcode == OK:
				runcode = FAILED
			if status == Status.PASS or status == Status.UNKNOWN:
				status = Status.FAIL

	_close_live_log()
	_left = true
	if _live_case == self:
		_live_case = null

	_close()
	_release_hooks()
	finished.emit()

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
	var note_debug:bool = (_log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0
	var on_done:Callable
	match phase:
		Phase.PRE:
			_live_hooks = []
			_hook_failed = false
			_hooks_code = OK
			if hooks.is_empty():
				if note_debug:
					rec( "hooks PRE 0", Log.Level.DEBUG )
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
			# Nobody connected, so there is nothing to wait for.
			if pending.is_empty():
				if note_debug:
					rec( "hooks post skip", Log.Level.DEBUG )
				_emit_finished()
				return OK
			# Pre may still hold a one-shot on a hook that never returned.
			for hook:TR_Hook in pending:
				for conn:Dictionary in hook.done.get_connections():
					var done_call:Callable = conn.callable
					hook.done.disconnect( done_call )
			on_done = _on_post_done

	_hooks_left = pending.size()
	if note_debug:
		rec( "hooks %s %d" % [ str( Phase.find_key( phase ) ), _hooks_left ], Log.Level.DEBUG )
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
	# Copy each hook block before [method TR_Hook.release] drops the owner.
	for hook:TR_Hook in hooks:
		var got:Variant = hook._section()
		if not got is Dictionary:
			continue
		var row:Dictionary = got
		var title:String = str( row.get( &"name", "" ) ).strip_edges()
		var text:String = str( row.get( &"text", "" ) ).strip_edges()
		if title == "" and text == "":
			continue
		var block:Dictionary = row.duplicate( true )
		block[ &"name" ] = title
		block[ &"text" ] = text
		block[ &"kind" ] = &"section"
		var scr:Script = hook.get_script()
		if scr != null and scr.resource_path != "":
			block[ &"builder" ] = scr.resource_path
		var ticks:int = Time.get_ticks_msec()
		var stored:Variant = _hook_done_msec.get( hook.get_instance_id(), 0 )
		if stored is int:
			var stored_i:int = stored
			if stored_i > 0:
				ticks = stored_i
		block[ &"msec" ] = ticks
		block[ &"n" ] = TR_Result.next_n()
		sections.append( block )
		_emit( block )

	used_hooks = PackedStringArray()
	for hook:TR_Hook in hooks:
		var scr:Script = hook.get_script()
		if scr != null and scr.resource_path != "":
			var _added:bool = used_hooks.append( scr.resource_path )

	# Each hook may add controls to [member card]. An empty slot stays hidden.
	if card != null \
	and is_instance_valid( card ):
		for hook:TR_Hook in hooks:
			hook._card( card )

		card.visible = card.get_child_count() > 0

	# A hook may hold this session. Dropping both sides breaks that cycle.
	for hook:TR_Hook in hooks:
		hook.release()
	hooks = []
	_live_hooks = []
	card = null

#endregion Hooks


#region Record - Lines, the launch, and stopping the clock.
#MARK: Record
func                        __Record_________________              ()->void:pass
# │ ___                   _
# │| _ \___ __ ___ _ _ __| |
# │|   / -_) _/ _ \ '_/ _` |
# │|_|_\___\__\___/_| \__,_|
# ╰──────────────────────────

## Store [param text] at [param level]. The caller already tested the ceiling taken at [method run].
## That line is collected on [member output].
func rec( text:String, level:int = Log.Level.NOTICE ) -> void:
	# The case keeps the line. Passing this session makes the logger append a second copy.
	Log.lvl( level, text )
	var piece:Dictionary = TR_Result.mark( text )
	output.append( piece )
	_live_write( text )
	_emit( piece )


# A stored line has to reach the report and the hooks. A capture hook may be tracing it.
func _note( text:String ) -> void:
	var piece:Dictionary = TR_Result.mark( text )
	output.append( piece )
	_live_write( text )
	_emit( piece )

	for hook:TR_Hook in hooks:
		hook._message( text )


# Stopping the clock here keeps the report out of the next phase.
func _close() -> void:
	if is_instance_valid( _budget_timer ):
		_budget_timer.paused = true
	_loop_deadline_msec = 0
	_close_live_log()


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

#endregion Record
