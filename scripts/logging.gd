@tool
extends Object
##[codeblock lang=text]
##│ _
##│| |   ___  __ _
##│| |__/ _ \/ _` |
##│|____\___/\__, |
##╰──────────|___/───
##[/codeblock] Generic logging facade. Binds a backend's [code]trace[/code],
## [code]lvl[/code], and [code]rich[/code]. Level checks stay here.
## [code]stack[/code] is passed through and not filled. [method rich] falls
## back to [method print_rich]. [method err] and [method wrn] are [method lvl]
## at [constant Level.ERROR] and [constant Level.WARNING].
##
## No [code]class_name[/code], no autoload. The host calls
## [method set_backend] if it has a logger. Missing methods stay on the
## [Bound] fallbacks. [code]object[/code] is the identity, usually
## [code]self[/code].
##[br][color=goldenrod]TODO[/color]:


## Bitmask verbosity. Bare names are inclusive (the usual setting).
## [code]EXCLUSIVE_*[/code] is one bit, for an event check.
enum Level {
	SILENT = 0x00, ## No output.
	CRITICAL = 0x01, ## Through critical.
	ERROR = 0x03, ## Through error.
	WARNING = 0x07, ## Through warning.
	NOTICE = 0x0F, ## Through notice.
	INFO = 0x1F, ## Through info.
	DEBUG = 0x3F, ## Through debug.
	TRACE = 0x7F, ## Through trace.
	MASK = 0xFF, ## All bits.
	EXCLUSIVE_CRITICAL = 0x01, ## Critical bit.
	EXCLUSIVE_ERROR = 0x02, ## Error bit.
	EXCLUSIVE_WARNING = 0x04, ## Warning bit.
	EXCLUSIVE_NOTICE = 0x08, ## Notice bit.
	EXCLUSIVE_INFO = 0x10, ## Info bit.
	EXCLUSIVE_DEBUG = 0x20, ## Debug bit.
	EXCLUSIVE_TRACE = 0x40, ## Trace bit.
	DEFAULT = NOTICE, ## Alias of [constant NOTICE].
}


## Inclusive ceilings a host can select. Quietest first.
## Masks under [constant Level.NOTICE] do not silence notice.
const CEILINGS:Array[int] = [
	Level.SILENT,
	Level.CRITICAL,
	Level.ERROR,
	Level.WARNING,
	Level.NOTICE,
	Level.INFO,
	Level.DEBUG,
	Level.TRACE,
]


const Names:Dictionary = {
	0x00: &"SILENT",
	0xFF: &"MASK",
	0x01: &"CRITICAL",
	0x02: &"ERROR",
	0x04: &"WARNING",
	0x08: &"NOTICE",
	0x10: &"INFO",
	0x20: &"DEBUG",
	0x40: &"TRACE",
}


## Bound backend. Created by [method set_backend].
class Bound extends RefCounted:
	const Shim = preload( "uid://br7jtx5cntuan" )

	# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
	# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
	# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
	# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
	# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
	func                        ________PROPERTIES_______              ()->void:pass

	# Defaults. bind replaces the callables when the backend has those methods.

	# Local mute when the backend has no disabled property.
	var _disabled:bool = false

	# Fallback verbosity for can_log.
	var _default_lvl:int = Level.DEFAULT

	# trace(args, object, stack). The fallback prints until bind replaces it.
	var _fn_trace:Callable = _fallback_trace

	# lvl(lvl, content, object, stack). The fallback prints until bind replaces it.
	var _fn_lvl:Callable = _fallback_lvl

	# rich(lvl, text, object, stack). The fallback prints until bind replaces it.
	var _fn_rich:Callable = _fallback_rich

	# Live backend. bind assigns it.
	var _source:Object = null

	## Mute. Forwards to the backend [code]disabled[/code] when it has one.
	var disabled:bool:
		get = _get_disabled,
		set = _set_disabled


	#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
	#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
	#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
	#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
	#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
	func                        _________METHODS_________              ()->void:pass

	## Point at [param p_source] and bind [code]trace[/code], [code]lvl[/code],
	## and [code]rich[/code] when those methods exist.
	func bind( p_source:Object ) -> void:
		_source = p_source
		if p_source.has_method( &"trace" ):
			_fn_trace = Callable( p_source, &"trace" )
		if p_source.has_method( &"lvl" ):
			_fn_lvl = Callable( p_source, &"lvl" )
		if p_source.has_method( &"rich" ):
			_fn_rich = Callable( p_source, &"rich" )


	## True when [param object] may emit [param what_lvl].
	func can_log( what_lvl:int, object:Object ) -> bool:
		if disabled:
			return false
		var class_lvl:int = _default_lvl
		var local_lvl:int = _default_lvl
		if is_instance_valid( object ):
			var variant:Variant = object.get( &"class_lvl" )
			if variant is int:
				class_lvl = variant
			variant = object.get( &"local_lvl" )
			if variant is int:
				local_lvl = variant
		var enabled:int = _default_lvl | class_lvl | local_lvl
		return ( enabled & Shim.event_bit( what_lvl ) ) != 0


	#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
	#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
	#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
	#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
	#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
	func                        ________INTERNAL_________              ()->void:pass

	func _get_disabled() -> bool:
		if is_instance_valid( _source ) \
		and &"disabled" in _source:
			var flag:Variant = _source.get( &"disabled" )
			if flag is bool:
				return flag
		return _disabled


	func _set_disabled( value:bool ) -> void:
		_disabled = value
		if is_instance_valid( _source ) \
		and &"disabled" in _source:
			_source.set( &"disabled", value )


	## Prints [param args]. [param object] is prefixed when set.
	func _fallback_trace( args:Dictionary, _object:Object, stack:Array ) -> void:
		if stack.is_empty(): stack = Shim.get_stack_popped(2)
		var call_site:Dictionary = stack[0]
		var _args:String = "()" if args.is_empty() else "(%s)" % str( args )
		print_rich( "".lpad(stack.size(), "\t"), Shim.link("{source}:{line}".format(call_site), str(call_site.function)) + _args )


	## Prints [param content]. The event bit chooses [method push_error],
	## [method push_warning], or [method print]. Those engine sinks already
	## stamp the level, so the body is sent bare. [method print] does not,
	## and the stored line always carries one label. [param object] is the
	## identity for collection and is not written into the line.
	func _fallback_lvl( p_lvl:int, content:Variant, object:Object, _stack:Array ) -> void:
		var body:String = ""
		if content is Array:
			var arr:Array = content
			body = " ".join( arr.map( str ) )
		elif content is Dictionary:
			body = JSON.stringify( content, "  " )
		else:
			body = str( content )

		var label:String = ""
		if p_lvl < Level.DEFAULT:
			var key:Variant = Level.find_key( p_lvl )
			if key != null:
				label = str( key )
		var labeled:String = body if label.is_empty() else ( label + ": " + body )

		var bit:int = Shim.event_bit( p_lvl )
		if bit & (Level.EXCLUSIVE_CRITICAL | Level.EXCLUSIVE_ERROR):
			if Engine.is_editor_hint():
				printerr( body )
			else:
				push_error( body )
		elif bit & Level.EXCLUSIVE_WARNING:
			# [method print] leaves the WARNING label in the default text colour.
			push_warning( body )
		else:
			print_rich( body )

		if is_instance_valid( object ):
			_collect( object, labeled )


	## A test keeps its lines on [code]output[/code]. Other objects are left alone.
	func _collect( object:Object, msg:String ) -> void:
		var slot:Variant = object.get( &"output" )
		if slot is Array:
			var lines:Array = slot
			lines.append( msg )


	## Level already passed. Print [param text] as BBCode, with no object prefix.
	func _fallback_rich( _p_lvl:int, content:Variant, _object:Object, _stack:Array ) -> void:
		print_rich( str(content) )


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# Active Bound. Created on first use.
static var _bound:Bound


## Current backend object (null = print fallbacks).
static var backend:Object:
	get: return _session()._source


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## Allow log output.
static func enable() -> void:
	_session().disabled = false


## Mute all log output.
static func disable() -> void:
	_session().disabled = true


## True when output is muted.
static func is_disabled() -> bool:
	return _session().disabled


## Bind [param new_backend]. An invalid object keeps the print fallback.
static func set_backend( new_backend:Object ) -> void:
	_bound = Bound.new()
	if is_instance_valid( new_backend ):
		_bound.bind( new_backend )


## Drop the backend and return to print fallbacks.
static func clear_backend() -> void:
	_bound = Bound.new()


## Highest set bit of [param what_lvl], so inclusive [constant Level.INFO]
## still means an INFO event.
static func event_bit( what_lvl:int ) -> int:
	if what_lvl <= 0:
		return 0
	var shift:int = 0
	var v:int = what_lvl
	while v > 1:
		v >>= 1
		shift += 1
	return 1 << shift


## True when [param mask] includes the event bit of [param what_lvl].
static func allows( mask:int, what_lvl:int ) -> bool:
	var bit:int = event_bit( what_lvl )
	if bit == 0:
		return false
	return ( mask & bit ) != 0


## Inclusive level name. Unknown masks come back as the number.
static func level_name( mask:int ) -> String:
	var key:Variant = Level.find_key( mask )
	if key == null:
		return str( mask )
	var text:String = str( key )
	if text == "DEFAULT":
		return "NOTICE"
	return text


## Title-case label for [param mask]. Same word as [method level_name].
static func level_label( mask:int ) -> String:
	return level_name( mask ).capitalize()


## A ceiling name, [code]default[/code], or one of [constant CEILINGS].
## Anything else is -1.
static func parse_level( value:Variant ) -> int:
	if value is int:
		var n:int = value
		return _known_ceiling( n )
	if value is float:
		var f:float = value
		return _known_ceiling( int( f ) )
	var name:String = str( value ).strip_edges().to_lower()
	if name == "default":
		return Level.NOTICE
	if name.is_valid_int():
		return _known_ceiling( name.to_int() )
	for mask:int in CEILINGS:
		if level_name( mask ).to_lower() == name:
			return mask
	return -1


## Returns a BBCode URL link string.
static func link( url:String, text:String = "" ) -> String:
	return "[url='{url}'][color=57b3ff]{text}[/color][/url]".format({
		&'url':url, &'text':(url if text.is_empty() else text) })


## [method get_stack] with the top [param n] frames plus this wrapper removed.
static func get_stack_popped( n:int = 0 ) -> Array:
	var stack:Array = get_stack()
	for _i:int in mini( n + 1, maxi( stack.size() - 1, 0 ) ):
		stack.pop_front()
	return stack


## Hex and text rows for [param bytes]. [param cols] is the row width.
static func format_bytes( bytes:PackedByteArray, cols:int = 8 ) -> String:
	if bytes.is_empty():
		return "Empty"

	var lines:Array[String] = []
	lines.append( "size: %d" % bytes.size() )

	var position:int = 0
	while true:
		var slice:PackedByteArray = bytes.slice( position, position + cols )
		if slice.is_empty():
			break

		var line:String = "%08X: " % position
		for byte:int in slice:
			line += "%02X " % byte

		line = line.rpad( 10 + cols * 3, " " )
		for byte:int in slice:
			line += char( byte ) if byte > 32 else "."

		lines.append( line )

		position += cols
		if slice.size() < cols:
			break

	return "\n".join( PackedStringArray( lines ) )


## Bbcode link to the frame [param depth] steps above this call.
## [code]1[/code] is the caller. [method link] draws the line.
static func call_site( depth:int = 1 ) -> String:
	var stack:Array = get_stack_popped( depth )
	if stack.is_empty():
		return ""

	var frame:Dictionary = stack[ 0 ]
	var place:String = "{source}:{line}".format( frame )
	var fn:String = str( frame.function )
	return link( place, "%s:%s()" % [ place, fn ] )


## Call-site trace. [param object] is the identity (usually [code]self[/code]).
## [param stack] is passed through and not filled here.
static func trace( args:Dictionary = {}, object:Object = null, stack:Array = [] ) -> void:
	var bound:Bound = _session()
	if bound.can_log( Level.TRACE, object ):
		bound._fn_trace.call( args, object, stack )


## Message at [param p_lvl]. [param object] is the identity.
## [param stack] is passed through and not filled here.
static func lvl( p_lvl:int, content:Variant, object:Object = null, stack:Array = [] ) -> void:
	var bound:Bound = _session()
	if bound.can_log( p_lvl, object ):
		bound._fn_lvl.call( p_lvl, content, object, stack )


## [method print_rich] of [param text] when [param p_lvl] passes.
## [param object] is the identity. [param stack] is passed through and not
## filled here. A backend [code]rich[/code] is used when it exists; otherwise
## the line is printed as BBCode with no extra prefix.
static func rich( p_lvl:int, content:Variant, object:Object = null, stack:Array = [] ) -> void:
	var bound:Bound = _session()
	if bound.can_log( p_lvl, object ):
		bound._fn_rich.call( p_lvl, content, object, stack )


## ERROR message. [param object] is the identity.
## [param stack] is passed through and not filled here.
static func err( content:Variant, object:Object = null, stack:Array = [] ) -> void:
	var bound:Bound = _session()
	if bound.can_log( Level.ERROR, object ):
		bound._fn_lvl.call( Level.ERROR, content, object, stack )


## WARNING message. [param object] is the identity.
## [param stack] is passed through and not filled here.
static func wrn( content:Variant, object:Object = null, stack:Array = [] ) -> void:
	var bound:Bound = _session()
	if bound.can_log( Level.WARNING, object ):
		bound._fn_lvl.call( Level.WARNING, content, object, stack )


## Message at [param p_lvl]. [param object] is the identity.
## [param stack] is passed through and not filled here.
## returns a bool so it can be used in an assert to remove it from release code
static func ret( p_lvl:int, content:Variant, object:Object = null, stack:Array = [] ) -> bool:
	var bound:Bound = _session()
	if bound.can_log( p_lvl, object ):
		bound._fn_lvl.call( p_lvl, content, object, stack )
	return true


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

## Active [Bound], creating an empty one if needed.
static func _session() -> Bound:
	if _bound == null:
		_bound = Bound.new()
	return _bound


static func _known_ceiling( n:int ) -> int:
	if CEILINGS.has( n ):
		return n
	return -1
