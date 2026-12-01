@abstract
class_name TR_Case
extends RefCounted

##[codeblock lang=text]
##│  ___
##│ / __|__ _ ___ ___
##│| (__/ _` (_-</ -_)
##│ \___\__,_/__/\___|
##╰─────────────────────
##[/codeblock]The body of one run.
##
## The session owns the result, the budget, and the hooks. The host owns
## the clock. This script is not an editor script, a node, or a main loop.
## `@tool` is only the editor's permission to call the body. Without it the
## editor builds a placeholder and the session refuses the case.
##[br][br]
## A case that needs a different host declares that as a constant the
## session can read:
## NEEDS_TREE
## EDITOR_ONLY
## PLAY_ONLY
## NEEDS_MAIN_SCENE
## NATIVE
## BUDGET_S. Absent means no, empty, or five seconds.
## [code]OWN_PROCESS[/code] asks the launcher for a fresh executable.
## Absent means this case shares the executable. The session and its
## hooks still belong to this case alone. [method _title] is
## the name on the result card. Empty lets the card use the script path
## without its extension.
## [method _description] is the text the result card header opens. The
## card reads both before [member session] is assigned.
##[br][br]
## [method _configure] assigns [member CaseSession.budget_s] and may
## append to [member CaseSession.hooks]. It does not await. The session
## loads hook scripts from the options list and from
## [member CaseSession.hook_paths] before that call.
## [method TR_Hook.pre] runs next. The session reads
## [member TR_Hook.retcode]. The clock starts after pre, then the three
## calls below. [method TR_Hook.post] runs after those calls, including a
## timeout. A non-OK post fails a passing run.

const CaseSession = preload("uid://blrcpfnrs606p")

const Status = CaseSession.Status

## FIXME, needs docstring
enum Flags {
	NEEDS_TREE, ## FIXME, needs docstring
	EDITOR_ONLY,## FIXME, needs docstring
	PLAY_ONLY,## FIXME, needs docstring
	NEEDS_MAIN_SCENE,## FIXME, needs docstring
	NATIVE,## FIXME, needs docstring
	BUDGET_S,## FIXME, needs docstring
}

# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

## Record that built this case. Assigned before [method _configure].
var session: CaseSession

## FIXME, needs docstring
static var config:Dictionary = {}


#       █████  ██████  ███████ ████████ ██████   █████   ██████ ████████       #
#      ██   ██ ██   ██ ██         ██    ██   ██ ██   ██ ██         ██          #
#      ███████ ██████  ███████    ██    ██████  ███████ ██         ██          #
#      ██   ██ ██   ██      ██    ██    ██   ██ ██   ██ ██         ██          #
#      ██   ██ ██████  ███████    ██    ██   ██ ██   ██  ██████    ██          #
func                        ________ABSTRACT_________              ()->void:pass

@abstract
## Name on the result card. Empty lets the card use the script path without its extension.
func _title() -> String


@abstract
## Text the result card header opens. An empty string leaves the header closed.
func _description() -> String


@abstract
## FIXME, needs docstring
func _run_test() -> int


#            ██    ██ ██ ██████  ████████ ██    ██  █████  ██                  #
#            ██    ██ ██ ██   ██    ██    ██    ██ ██   ██ ██                  #
#            ██    ██ ██ ██████     ██    ██    ██ ███████ ██                  #
#             ██  ██  ██ ██   ██    ██    ██    ██ ██   ██ ██                  #
#              ████   ██ ██   ██    ██     ██████  ██   ██ ███████             #
func                        _________VIRTUAL_________              ()->void:pass

## Assign [member CaseSession.budget_s] here. Append to [member CaseSession.hooks] for a hook built in this script.
##[br]That hook's [method TR_Hook.pre] runs next.
##[br]This method must not await.
func _configure() -> void:
	pass


## FIXME, needs docstring
func _setup() -> int:
	return OK


## FIXME, needs docstring
func _cleanup() -> int:
	return OK
