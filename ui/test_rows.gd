@tool
extends RefCounted

##[codeblock lang=text]
##│ _____       _   ___
##│|_   _|__ __| |_| _ \_____ __ _____
##│  | |/ -_|_-<  _|   / _ \ V  V (_-<
##│  |_|\___/__/\__|_|_\___/\_/\_//__/
##╰─────────────────────────────────────
##[/codeblock]Rows the test list keeps for one run.
##
## [code]TestDef[/code] is a folder. [code]TestResult[/code] is the latest
## run of one file, shown in an [InfoBox].

const CaseSession = preload("uid://blrcpfnrs606p")

const InfoBox = preload( "uid://gli414sa5hot" )

const Status = CaseSession.Status

##[codeblock lang=text]
##│ _____       _   ___       __
##│|_   _|__ __| |_|   \ ___ / _|
##│  | |/ -_|_-<  _| |) / -_)  _|
##│  |_|\___/__/\__|___/\___|_|
##╰────────────────────────────────
##[/codeblock]TestDef
class TestDef extends RefCounted:
	var name:String
	var folder_path:String
	var test_scripts:Array
	## Nested folders. Empty when this folder has only scripts.
	var children:Array = []
	var results:Dictionary[TreeItem, TestResult]


##[codeblock lang=text]
##│ _____       _   ___             _ _
##│|_   _|__ __| |_| _ \___ ____  _| | |_
##│  | |/ -_|_-<  _|   / -_|_-< || | |  _|
##│  |_|\___/__/\__|_|_\___/__/\_,_|_|\__|
##╰─────────────────────────────────────────
##[/codeblock]TestResult
class TestResult extends RefCounted:
	## Panel widget for this run.
	var latest:InfoBox
	var retcode:int = 0
	## OK, FAILED, or TIMEOUT. Empty until the run returns.
	var status:Status = Status.UNKNOWN
	var output:Array


	func _to_string() -> String:
		return JSON.stringify( {
			"latest": latest,
			"retcode": retcode,
			"status": str(Status.find_key(status)),
			"output": output,
		}, "  ", false )
