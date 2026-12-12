@abstract
class_name TR_Strategy
extends RefCounted

##[codeblock lang=text]
##│ ___ _            _
##│/ __| |_ _ _ __ _| |_ ___ __ _ _  _
##│\__ \  _| '_/ _` |  _/ -_) _` | || |
##│|___/\__|_| \__,_|\__\___\__, |\_, |
##│                         |___/ |__/
##╰──────────────────────────────────────
##[/codeblock]A schedule of children. It does not extend [TR_Case].
##
## [method _children] names what a run walks. A child is a dictionary.
## [code]path[/code] is a case script, a strategy script, or a folder.
## [code]case[/code] is a built [TR_Case]. [code]expect[/code] is a
## [enum CaseSession.Status]. Absent means [constant Status.PASS].
## [code]phase[/code] is a [enum CaseSession.Phase] when that status has to
## land in one phase. [code]skip[/code] is a line for a child that does not
## run. [code]hook_plant[/code] is true when the plant itself is the pre or
## post hook.

const CaseSession = preload("uid://blrcpfnrs606p")

const Status = CaseSession.Status


#       █████  ██████  ███████ ████████ ██████   █████   ██████ ████████       #
#      ██   ██ ██   ██ ██         ██    ██   ██ ██   ██ ██         ██          #
#      ███████ ██████  ███████    ██    ██████  ███████ ██         ██          #
#      ██   ██ ██   ██      ██    ██    ██   ██ ██   ██ ██         ██          #
#      ██   ██ ██████  ███████    ██    ██   ██ ██   ██  ██████    ██          #
func                        ________ABSTRACT_________              ()->void:pass

@abstract
func _title() -> String


@abstract
func _description() -> String


@abstract
func _children() -> Array[Dictionary]


#            ██    ██ ██ ██████  ████████ ██    ██  █████  ██                  #
#            ██    ██ ██ ██   ██    ██    ██    ██ ██   ██ ██                  #
#            ██    ██ ██ ██████     ██    ██    ██ ███████ ██                  #
#             ██  ██  ██ ██   ██    ██    ██    ██ ██   ██ ██                  #
#              ████   ██ ██   ██    ██     ██████  ██   ██ ███████             #
func                        _________VIRTUAL_________              ()->void:pass

## Bits from [enum TR_Case.Flags]. A subclass replaces the whole mask.
## The base mask is empty, so every host can run the strategy.
static func _features() -> int:
	return 0


## True when [param got] is the [enum Status] this child was built to produce.
## [param got_phase] is checked when the child names a [code]phase[/code].
func _accept( child:Dictionary, got:Status, got_phase:CaseSession.Phase = CaseSession.Phase.RUN ) -> bool:
	var expect:Status = CaseSession.read_expect( child )
	if got != expect:
		return false

	var expect_phase:int = CaseSession.read_expect_phase( child )
	if expect_phase >= 0 and got_phase != expect_phase:
		return false

	return true
