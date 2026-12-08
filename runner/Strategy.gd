@abstract
class_name TR_Strategy
extends RefCounted

## A schedule of children. It does not extend [TR_Case].
##
## [method _children] names what a run walks. A child is a dictionary.
## [code]path[/code] is a case script, a strategy script, or a folder.
## [code]case[/code] is a built [TR_Case]. [code]expect[/code] is the status
## word that passes. Empty means [code]pass[/code]. [code]skip[/code] is a
## line for a child that does not run. [code]hook_plant[/code] is true when
## the plant itself is the pre or post hook.

const CaseSession = preload("uid://blrcpfnrs606p")

const Status = CaseSession.Status


@abstract
func _title() -> String


@abstract
func _description() -> String


@abstract
func _children() -> Array[Dictionary]


## True when [param got] is the status this child was built to produce.
## [param got_phase] is checked when the expect names a phase, such as [code]setup failed[/code].
func _accept( child:Dictionary, got:Status, got_phase:CaseSession.Phase = CaseSession.Phase.RUN ) -> bool:
	var phrase:Dictionary = CaseSession.split_phrase( child.get( &"expect", "pass" ) )
	var expect:Status = phrase[ &"status" ]
	if expect == Status.UNKNOWN:
		expect = Status.PASS
	if got != expect:
		return false
	if phrase.has( &"phase" ) and got_phase != phrase[ &"phase" ]:
		return false

	return true
