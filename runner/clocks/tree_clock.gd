@tool
extends TR_Clock

## One-shot timer on a scene-tree root.


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# Scene-tree timer. bind creates it.
var _timer: Timer


#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

func _on_timeout() -> void:
	notify()


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func prepare( seconds: float ) -> void:
	# start() writes the wait and the warnings. Pause keeps that work off the case.
	_timer.paused = true
	_timer.wait_time = maxf( seconds, 0.001 )
	_timer.start()


func start( _seconds: float ) -> void:
	_timer.paused = false


func stop() -> void:
	_timer.paused = true


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

func bind( tree: SceneTree ) -> void:
	var prior: Node = tree.root.get_node_or_null( "CaseClock" )
	if prior is Timer:
		_timer = prior
		for conn: Dictionary in _timer.timeout.get_connections():
			_timer.timeout.disconnect( conn.callable )
		var adopt := _timer.timeout.connect( _on_timeout )
		if adopt != OK:
			push_error( "tree_clock.bind: adopt failed (%s)" % error_string( adopt ) )
		_timer.stop()
		return

	_timer = Timer.new()
	_timer.name = "CaseClock"
	_timer.one_shot = true
	var err := _timer.timeout.connect( _on_timeout )
	if err != OK:
		push_error( "tree_clock.bind: connect failed (%s)" % error_string( err ) )
	tree.root.add_child( _timer )
