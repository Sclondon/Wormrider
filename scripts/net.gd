class_name NetLink
extends Node
## The game's connection to the shared desert on the Scareathon server (/wormrider/ws; see
## server/wormrider/arena.js in scareathon-v3). Everyone who opens the game drops into the same room;
## the server keeps who is in, every worm's size, and judges every swallow. NetArena drives this.
##
## Text messages are JSON, both ways:
##   to the server:  join {name, period}   claim {by, k, v}   spawn {id}
##   from it:  welcome {you, ents, clock, gone, start}   ent   gone {id}   bots {ids}   ate {a, k, v, s}
##             alive {id, size}   full {}
## Binary packets are worm states (K_STATE, then NetArena.STATE_BYTES a worm), passed on as they are.

signal message(m: Dictionary)
signal states(data: PackedByteArray)
signal failed                      # couldn't get in, or the connection dropped

const PATH := "/wormrider/ws"
const K_STATE := 1
const GIVE_UP := 6.0               # seconds to wait to be let in

var _ws: WebSocketPeer
var _join := {}
var _waiting := 0.0
var _welcomed := false
var _joined := false


func open(server: String, join_message: Dictionary) -> void:
	_join = join_message
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 18
	var url := server.trim_suffix("/").replace("https://", "wss://").replace("http://", "ws://") + PATH
	if _ws.connect_to_url(url) != OK:
		_fail.call_deferred()


func close() -> void:
	if _ws:
		_ws.close()
	_ws = null


func is_in() -> bool:
	return _ws != null and _welcomed


func send_states(data: PackedByteArray) -> void:
	if is_in() and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send(data, WebSocketPeer.WRITE_MODE_BINARY)


func send_text(m: Dictionary) -> void:
	if is_in() and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(m))


func _fail() -> void:
	if _ws == null:
		return
	close()
	failed.emit()


func _process(delta: float) -> void:
	if _ws == null:
		return
	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _joined:
				_joined = true
				_ws.send_text(JSON.stringify(_join))
			while _ws and _ws.get_available_packet_count() > 0:
				var data := _ws.get_packet()
				if not _ws.was_string_packet():
					if data.size() > 1 and data[0] == K_STATE:
						states.emit(data)
					continue
				var m: Variant = JSON.parse_string(data.get_string_from_utf8())
				if m is Dictionary:
					if m.get("t") == "welcome":
						_welcomed = true
					elif m.get("t") == "full":
						_fail()
						return
					message.emit(m)
		WebSocketPeer.STATE_CLOSED:
			_fail()
			return
	if not _welcomed:
		_waiting += delta
		if _waiting > GIVE_UP:
			_fail()
