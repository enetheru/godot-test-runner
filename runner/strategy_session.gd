@tool
extends RefCounted

##[codeblock lang=text]
##│ ___ _            _                 ___            _
##│/ __| |_ _ _ __ _| |_ ___ __ _ _  _/ __| ___ _____(_)___ _ _
##│\__ \  _| '_/ _` |  _/ -_) _` | || \__ \/ -_|_-<_-< / _ \ ' \
##│|___/\__|_| \__,_|\__\___\__, |\_, |___/\___/__/__/_\___/_||_|
##│                         |___/ |__/
##╰────────────────────────────────────────────────────────────────
##[/codeblock]Walks a strategy, or a folder of cases and strategies.
##
## A case child gets a [CaseSession]. A strategy child gets this walk
## again. The host is the one the starter set. [method record] is the
## result the panel, play, and the script host read.

const CaseSession = preload("uid://blrcpfnrs606p")
const StrategySession = preload("strategy_session.gd")
const Turn = preload("strategy_turn.gd")

const Status = CaseSession.Status
const RunHost = CaseSession.RunHost


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

var host:RunHost = RunHost.EDITOR

## Scene tree for a tree host. Null on the script host.
var scene_tree:SceneTree

var status:Status = Status.UNKNOWN

var runcode:int = FAILED

## Lines in the order they were written. Each entry is [code]text[/code], [code]msec[/code], and [code]n[/code].
var output:Array = []

## Hook blocks gathered from the cases this walk ran.
var sections:Array = []

## Hook failures copied from a child. [code]hook_pre[/code] and [code]hook_post[/code].
var extra:Dictionary = {}

# Child results in walk order. [method record] copies them onto the row.
var _child_rows:Array[TR_Result] = []

var case_path:String = ""

# Absolute path of this walk's json and log, without the extension.
var output_path:String = ""

## Menu row that started this process.
var launch:CaseSession.Launch = CaseSession.Launch.EDITORSCRIPT

var hint:bool = false

## Editor results. Child cases report through this, same as [member CaseSession.noted]. Empty when unused.
var noted:Callable = Callable()

# Paths already entered. Shared with a nested walk.
var _seen:Dictionary = {}


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

static func is_strategy_script( scr:Script ) -> bool:
	if scr == null \
	or scr.get_global_name() == &"TR_Strategy" \
	or scr.is_abstract():
		return false

	var current:Script = scr.get_base_script()
	while current != null:
		if current.get_global_name() == &"TR_Strategy":
			return true

		current = current.get_base_script()

	return false


static func is_strategy_path( path:String ) -> bool:
	if not path.ends_with( ".gd" ) or not ResourceLoader.exists( path ):
		return false

	var loaded:Resource = load( path )
	if not loaded is Script:
		return false

	var scr:Script = loaded
	return is_strategy_script( scr )


static func is_dir( path:String ) -> bool:
	if path.ends_with( ".gd" ):
		return false

	return DirAccess.open( path ) != null


## Editor folders list [code].gd[/code]. An exported pack lists [code].gdc[/code] and [code].gd.remap[/code] for that script.
static func script_file_name( file_name:String ) -> String:
	if file_name.ends_with( ".gd.remap" ):
		return file_name.trim_suffix( ".remap" )
	if file_name.ends_with( ".gdc" ):
		return file_name.trim_suffix( "c" )
	if file_name.ends_with( ".gd" ):
		return file_name
	return ""


## True when [param file_name] in [param folder] is a case or a strategy.
## A [constant TR_Case.Flags.STRATEGY_CHILD] script is left out.
## An exported name counts as its [code].gd[/code] script.
static func is_row_name( folder:String, file_name:String ) -> bool:
	var script_name:String = script_file_name( file_name )
	if script_name.is_empty():
		return false

	var path:String = folder.path_join( script_name )
	if CaseSession.is_strategy_child( path ):
		return false

	return CaseSession.is_case_path( path ) or is_strategy_path( path )


## Case scripts and strategy scripts in [param folder], sorted by name.
## One [code].gd[/code] name per script. A pack lists the same script twice.
static func row_files( folder:String ) -> Array[String]:
	var names:Array[String] = []
	var seen:Dictionary = {}
	for file_name:String in DirAccess.get_files_at( folder ):
		var script_name:String = script_file_name( file_name )
		if script_name.is_empty() or seen.has( script_name ):
			continue
		if not is_row_name( folder, script_name ):
			continue
		seen[ script_name ] = true
		names.append( script_name )

	names.sort()
	return names


static func run_editor(
			script:GDScript,
			host_tree:SceneTree,
			run_host:RunHost = RunHost.EDITOR,
			path:String = "",
			on_note:Callable = Callable() ) -> TR_Result:
	var where:String = path if path != "" else script.resource_path
	return await run_recorded( where, run_host, host_tree, on_note )


## One path on [param run_host]. A null tree uses the script host's loop.
## [Turn] starts the case on a later turn. This call waits for [signal Turn.idle].
static func run_recorded(
			path:String,
			run_host:RunHost,
			host_tree:SceneTree = null,
			on_note:Callable = Callable() ) -> TR_Result:
	var turn := Turn.new()
	turn.host = run_host
	turn.tree = host_tree
	turn.noted = on_note
	turn.add_path( path )
	turn.arm()
	await turn.idle
	return turn.one_row()


## Fields the hosts share.
func record() -> TR_Result:
	var row:TR_Result = TR_Result.from_run(
			status, runcode, host, launch, hint, case_path,
			output, sections, extra )
	row.output_path = output_path
	for child:TR_Result in _child_rows:
		row.children.append( child )
	return row


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _begin( path:String ) -> void:
	runcode = OK
	status = Status.UNKNOWN
	output = []
	sections = []
	extra = {}
	_child_rows = []
	case_path = path
	hint = Engine.is_editor_hint()
	launch = CaseSession.detect_launch( host )
	output_path = CaseSession.reserve_result( path, CaseSession.launch_defs[ launch ].token )


func _case_file( path:String ) -> bool:
	return CaseSession.is_case_path( path ) \
		and not is_strategy_path( path ) \
		and not is_dir( path )


func _child_walk() -> StrategySession:
	var sub := StrategySession.new()
	sub.host = host
	sub.scene_tree = scene_tree
	sub._seen = _seen
	sub.noted = noted
	return sub


func _load_strategy( path:String ) -> TR_Strategy:
	var loaded:Resource = load( path )
	if not loaded is GDScript:
		return null

	var scr:GDScript = loaded
	if not scr.can_instantiate():
		return null

	var made:Variant = scr.new()
	if made is TR_Strategy:
		return made

	return null


func _instantiate( session:CaseSession, path:String ) -> TR_Case:
	var loaded:Resource = load( path )
	if not loaded is Script:
		return null

	var scr:Script = loaded
	return session.instantiate( scr )


func _prepared( path:String ) -> CaseSession:
	var session := CaseSession.new()
	session.host = host
	session.case_path = path
	session.noted = noted
	if scene_tree != null:
		session.attach_tree( scene_tree )
	else:
		session.attach_loop()

	session.result_path = output_path
	return session


func _absorb( rows:Array ) -> void:
	for row:Variant in rows:
		if row is Dictionary:
			sections.append( row )


func _phrase( code:Status, which:int ) -> String:
	var name:String = "UNKNOWN"
	var key:Variant = Status.find_key( code )
	if key != null:
		name = str( key )
	if which < 0 or which == CaseSession.Phase.RUN:
		return name

	var phase_key:Variant = CaseSession.Phase.find_key( which )
	if phase_key == null:
		return name

	return "%s %s" % [ phase_key, name ]


func _take(
		child_name:String,
		expect:Status,
		got:TR_Result,
		hook_plant:bool,
		expect_phase:int = -1,
		fold_sections:bool = false
		) -> void:
	var wanted:Status = expect if expect != Status.UNKNOWN else Status.PASS
	_keep( "%s status=%s expected=%s" % [
		child_name,
		_phrase( got.status, got.phase ),
		_phrase( wanted, expect_phase ),
	] )
	for item:Variant in got.output:
		output.append( {
			&"text": "\t" + TR_Result.line_text( item ),
			&"msec": TR_Result.line_msec( item ),
			&"n": TR_Result.line_n( item ),
		} )
	if fold_sections:
		_keep_sections( got.sections )

	var missed:bool = got.status != wanted
	if not missed and expect_phase >= 0 and got.phase != expect_phase:
		missed = true
	if missed:
		runcode = FAILED

	got.title = child_name
	_child_rows.append( got )

	if hook_plant:
		return

	if got.extra.get( &"hook_pre", false ) or got.extra.get( &"hook_post", false ):
		runcode = FAILED


func _enter( path:String ) -> bool:
	var key:String = path.trim_suffix( "/" )
	if key == "":
		return true

	if _seen.has( key ):
		_keep( "repeat %s" % key )
		runcode = FAILED
		return false

	_seen[ key ] = true
	return true


func _child_dirs( folder:String ) -> Array[String]:
	var names:Array[String] = []
	for dir_name:String in DirAccess.get_directories_at( folder ):
		if dir_name.begins_with( "." ):
			continue

		names.append( dir_name )

	names.sort()
	return names


func _seal() -> void:
	status = Status.PASS if runcode == OK else Status.FAIL


func _keep_sections( rows:Array ) -> void:
	for row:Variant in rows:
		if not row is Dictionary:
			continue
		var hd:Dictionary = row
		var title:String = str( hd.get( &"name", "" ) ).strip_edges()
		var text:String = str( hd.get( &"text", "" ) ).strip_edges()
		if title == "" or text == "":
			continue
		var when:int = TR_Result.line_msec( hd )
		output.append( {
			&"text": "\t--- %s ---" % title,
			&"msec": when,
			&"n": TR_Result.next_n(),
		} )
		for part:String in text.split( "\n" ):
			output.append( {
				&"text": "\t" + part,
				&"msec": when,
				&"n": TR_Result.next_n(),
			} )


func _keep( text:String, live:bool = true ) -> void:
	var piece:Dictionary = TR_Result.mark( text )
	output.append( piece )
	if live and noted.is_valid():
		noted.call( piece )
