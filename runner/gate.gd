@tool
extends RefCounted

##[codeblock lang=text]
##│  ___      _
##│ / __|__ _| |_ ___
##│| (_ / _` |  _/ -_)
##│ \___\__,_|\__\___|
##╰─────────────────────
##[/codeblock]Depth of in-flight test runs.
##
## [method create_hold] returns a hold. Close or free drops it.
## [signal running_changed] fires when the depth leaves zero and when the
## last hold is gone.
##[br][br]
## A semaphore count is permits left. [method Semaphore.wait] takes one and
## blocks the calling thread at zero. [method Semaphore.post] returns one and
## wakes a waiter. This count is how many runs are inside. Zero means idle.
## [method push] records an arrival and the caller continues. [method pop] at
## zero stays at zero.
##[br][br]
## The editor thread keeps running during a test. The plugin pauses Command
## Server while the depth is above zero.

const Self = preload("gate.gd")

##[codeblock lang=text]
##│ _  _     _    _
##│| || |___| |__| |
##│| __ / _ \ / _` |
##│|_||_\___/_\__,_|
##╰───────────────────
##[/codeblock]One in-flight test run.
##
## Close or free pops the gate. Predelete pops without calling a method on this object.
class Hold extends RefCounted:
	# Gate this hold drops on leave or when it is freed.
	var _push:Callable
	var _pop:Callable
	# False after leave. The predelete notice pops only while this is true.
	var _open:bool = true

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE:
			if _open:
				_pop.call()


	func _init( gate:Object ) -> void:
		_push = Callable( gate, &"push" )
		_pop = Callable( gate, &"pop" )


	func open() -> void:
		if _open:
			return
		_open = true
		_push.call()


	## Pop while this hold is still alive.
	## RefCounted predelete cannot call back into this object.
	func close() -> void:
		if _open:
			_open = false
			_pop.call()


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# Process-wide gate. shared creates it on first use.
static var _shared:Self

# In-flight holds. Zero means idle.
var _depth:int = 0


#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

signal running_changed( running:bool )


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

static func shared() -> Self:
	if _shared == null:
		_shared = Self.new()
	return _shared


static func create_hold() -> Hold:
	return Hold.new( shared() )


func is_running() -> bool:
	return _depth > 0


func push() -> void:
	_depth += 1
	if _depth == 1:
		running_changed.emit( true )


func pop() -> void:
	if _depth == 0:
		return
	_depth -= 1
	if _depth == 0:
		running_changed.emit( false )
