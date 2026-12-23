@tool
@abstract
class_name TR_Hook
extends RefCounted

##[codeblock lang=text]
##│ _  _          _
##│| || |___  ___| |__
##│| __ / _ \/ _ \ / /
##│|_||_\___/\___/_\_\
##╰─────────────────────
##[/codeblock]Work around one test run.
##
## The runner calls [method pre] and [method post], then reads
## [member retcode]. It does not name the subclass. [method _card] may add
## controls to the result card. [method _section] may add a saved block.
## [method _message] is a timeline mark and does nothing until a subclass writes it.
## [method _hook_opts] names the options script, or returns null.
## [member CaseSession.hook_paths] names extra scripts for that run.
## [method TR_Case._configure] may append another hook before pre.

const CaseSession = preload("uid://blrcpfnrs606p")
const CopyText = preload( "../ui/copy_text.gd" )
const Phase = CaseSession.Phase
const Status = CaseSession.Status

# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

## Case record, when the owner is a [CaseSession].
var session:CaseSession

## Error from the last [method pre] or [method post].
var retcode:Error = OK

# Owner that is not a case session.
var _host:Object

# Post has started. A pre that returns after that must not emit [signal done] again.
var _post_started:bool = false

#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

## [method pre] or [method post] has stored [member retcode].
signal done( code:Error )


#       █████  ██████  ███████ ████████ ██████   █████   ██████ ████████       #
#      ██   ██ ██   ██ ██         ██    ██   ██ ██   ██ ██         ██          #
#      ███████ ██████  ███████    ██    ██████  ███████ ██         ██          #
#      ██   ██ ██   ██      ██    ██    ██   ██ ██   ██ ██         ██          #
#      ██   ██ ██████  ███████    ██    ██   ██ ██   ██  ██████    ██          #
func                        ________ABSTRACT_________              ()->void:pass

## Before setup. Return the [enum Error]. [method pre] stores it.
@abstract
func _pre() -> Error


## After the procedure, including a timeout. Return the [enum Error]. [method post] stores it.
@abstract
func _post() -> Error


#            ██    ██ ██ ██████  ████████ ██    ██  █████  ██                  #
#            ██    ██ ██ ██   ██    ██    ██    ██ ██   ██ ██                  #
#            ██    ██ ██ ██████     ██    ██    ██ ███████ ██                  #
#             ██  ██  ██ ██   ██    ██    ██    ██ ██   ██ ██                  #
#              ████   ██ ██   ██    ██     ██████  ██   ██ ███████             #
func                        _________VIRTUAL_________              ()->void:pass

## False leaves this script out of the options list. [member CaseSession.hook_paths] still runs it.
func _accept() -> bool:
	return true


## Timeline mark. The default does nothing.
func _message( _text:String ) -> void:
	pass


## Line stored when the phase clock fires while this hook is still in a wait. Empty when it has nothing to add.
func _clock_line() -> String:
	return ""


## Add controls to the result card. [param slot] is an empty box on that card. The default adds nothing.
func _card( _slot:Control ) -> void:
	pass


## Saved block for this hook. [code]name[/code] is the title and [code]text[/code] is the body.
## An empty title or an empty body is left out of the log. The default adds nothing.
func _section() -> Dictionary:
	return {}


## The run inspector asks the hook script to build this block. [param data] is the stored section.
## The default is a title and the text. Null adds nothing.
static func _inspect( data:Dictionary ) -> Control:
	var title:String = str( data.get( &"name", "" ) ).strip_edges()
	var text:String = str( data.get( &"text", "" ) ).strip_edges()
	if title == "" and text == "":
		return null

	var box:VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if title != "":
		var name_label:Label = Label.new()
		name_label.text = title
		box.add_child( name_label )
	if text != "":
		box.add_child( CopyText.make( text ) )
	return box


## Options script for this hook. Null when the hook has no options.
static func _hook_opts() -> GDScript:
	return null


## Store [param owner]. A [CaseSession] is also [member session].
## A subclass calls this, then may add time with [method CaseSession.extend_phase].
func _bind_host( owner:Object ) -> void:
	_host = owner
	session = owner as CaseSession


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## Run [method _pre], store its error in [member retcode], and emit [signal done].
func pre() -> void:
	# An override may await. The base declaration cannot say so.
	@warning_ignore( "redundant_await" )
	retcode = await _pre()
	if _post_started:
		return
	done.emit( retcode )


## Run [method _post], store its error in [member retcode], and emit [signal done].
func post() -> void:
	# An override may await. The base declaration cannot say so.
	_post_started = true
	@warning_ignore( "redundant_await" )
	retcode = await _post()
	done.emit( retcode )


## Drop the owner so a hook and a session do not keep each other alive.
func release() -> void:
	session = null
	_host = null
