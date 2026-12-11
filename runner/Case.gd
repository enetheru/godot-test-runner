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
## A case that needs a different host overrides [method features] and
## returns bits from [enum Flags]. No bits means every host can run it.
## A player executable starts with [code]--headless[/code] unless the mask
## includes [constant Flags.NEEDS_WINDOW].
## [code]NATIVE[/code] names a native class to instantiate instead of
## this script. An unnamed phase uses the five seconds declared on the session.
## [code]OWN_PROCESS[/code] asks the launcher for a
## fresh executable. Absent means this case shares the executable. The
## session and its hooks still belong to this case alone. [method _title] is
## the name on the result card. Empty lets the card use the script path
## without its extension.
## [method _description] is the text the result card header opens. The
## card reads both before [member session] is assigned.
##[br][br]
## [method _configure] writes [member CaseSession.phase_budget] and may
## append to [member CaseSession.hooks]. It does not await. The session
## loads hook scripts from the options list and from
## [member CaseSession.hook_paths] before that call. A phase the case does
## not name keeps the session default. [method TR_Hook.pre] runs next, inside the
## pre clock. The session reads [member TR_Hook.retcode]. The three calls
## below follow. [method TR_Hook.post] runs after those calls, including a
## timeout. A non-OK post fails a passing run.

const CaseSession = preload("uid://blrcpfnrs606p")

const Status = CaseSession.Status

## Host requirements. [method features] returns a combination of these bits.
## An empty mask means every host can run the script.
## [method TR_Strategy.features] returns the same bits.
enum Flags {
	## The body uses a node, [code]process_frame[/code], or another signal only a scene tree emits.
	## The script host refuses the case. The editor and every play flavour can run it.
	NEEDS_TREE = 1 << 0,

	## The body calls [EditorInterface] or another editor singleton.
	## Play and the script host refuse the case.
	EDITOR_ONLY = 1 << 1,

	## The body runs on a game scene tree.
	## The editor and the script host refuse the case.
	PLAY_ONLY = 1 << 2,

	## The body assumes the project main scene is the current scene.
	## Any other scene, and the script host, refuse the case.
	NEEDS_MAIN_SCENE = 1 << 3,

	## The body reads the game window.
	## A player launch without this bit starts the executable with [code]--headless[/code].
	## The script host, and a headless player, refuse the case.
	NEEDS_WINDOW = 1 << 4,

	## The script is left out of the tree.
	## A strategy may still name its path. A nested class is not a row, so it does not use this bit.
	STRATEGY_CHILD = 1 << 5,

	## The body calls [code]assert[/code].
	## A release export drops that call, so template_release does not run the script.
	ASSERT = 1 << 6,
}

# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

## Record that built this case. Assigned before [method _configure].
var session:CaseSession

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
## [constant OK] passes. Any other [enum Error] fails the run.
func _run_test() -> int


#            ██    ██ ██ ██████  ████████ ██    ██  █████  ██                  #
#            ██    ██ ██ ██   ██    ██    ██    ██ ██   ██ ██                  #
#            ██    ██ ██ ██████     ██    ██    ██ ███████ ██                  #
#             ██  ██  ██ ██   ██    ██    ██    ██ ██   ██ ██                  #
#              ████   ██ ██   ██    ██     ██████  ██   ██ ███████             #
func                        _________VIRTUAL_________              ()->void:pass

## Name a [member CaseSession.phase_budget] entry here. Append to [member CaseSession.hooks] for a hook built in this script.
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


#                 ███████ ████████  █████  ████████ ██  ██████                 #
#                 ██         ██    ██   ██    ██    ██ ██                      #
#                 ███████    ██    ███████    ██    ██ ██                      #
#                      ██    ██    ██   ██    ██    ██ ██                      #
#                 ███████    ██    ██   ██    ██    ██  ██████                 #
func                        __________STATIC_________              ()->void:pass

## Bits from [enum Flags] this case requires.
## A subclass replaces the whole mask. The base mask is empty.
static func features() -> int:
	return 0
