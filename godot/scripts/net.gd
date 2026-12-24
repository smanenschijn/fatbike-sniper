extends Node
## Autoload "Net": co-op over a room code. Everybody plays on their own device; the relay (server/relay.js) only passes
## messages on. The host (player 1) runs the real game, a guest's game is a mirror of it:
##  - what happens (someone falls off, an explosion, a popup) goes out as a call the guests repeat: `tap` and `both`;
##  - where things are goes out as snapshots (coop.gd);
##  - a guest decides on its own screen what its shots hit and claims that (`claim`), so lag never costs you a hit.
## Playing alone, role is OFF and every function here does nothing.

signal lobby_changed
signal failed(why: String)
signal received(from: int, msg: Array)
signal left(id: int)

enum { OFF, HOST, GUEST }

const PROTO := 1            # raise it whenever the messages change: the relay keeps different versions apart
const HOME := "https://fatbike-sniper.manenschijn.eu"
const COLORS := [Color("ffd23f"), Color("35c2ff"), Color("ff6bb0"), Color("7cd957")]
const NAMES := ["Henk", "Truus", "Sjonnie", "Anita", "Gerrit", "Bep", "Kevin", "Ria", "Joop", "Wilma", "Barry", "Tineke"]
const WHY := {"unknown": "Deze kamer bestaat niet (meer).", "full": "Deze kamer zit vol.", "busy": "Alle kamers zijn bezet, probeer het zo nog eens.",
	"version": "Jullie spelen niet dezelfde versie van de game. Werk ze allebei bij.", "host": "De host is gestopt.",
	"lost": "De verbinding is weggevallen.", "offline": "Geen verbinding met de co-op-server."}

## The methods a host may have a guest repeat (nothing else gets through).
const MIRRORED := {
	"effects": ["puff", "splat", "explosion", "firework", "splash", "popup_world", "popup_screen", "add_shake", "stars"],
	"sfx": ["play", "set_slow", "fade_music_out", "restart_music", "set_intensity"],
	"hud": ["message", "set_cinematic", "show_boss", "set_bullet"],
	"world": ["fold_parasol", "set_dusk", "reset_ijsje"],
	"riders": ["flee"],
	"winter": ["crack", "net_snow"],
	"market": ["net_burst"],
	"street": ["net_keg", "net_cheese", "net_pop", "net_toll", "cheer", "scare_pigeons"],
	"game": ["start_boss", "boss_card", "boss_fight_start", "start_fireworks", "start_finale"],
	"boss": ["skip_intro", "flash_part", "_break_bike", "_break_part", "_break", "_start_dying", "_collapse", "_head_afloat",
		"_grab_tyre", "_roll_shutter", "_confetti", "play_anim"],
}

var role := OFF
var me := 0
var code := ""
var players := {}          # id -> {"name", "hearts", "out", "score", "ready"}
var my_name := ""
var live := false          # a co-op round is running: calls are being mirrored
var quiet := 0             # > 0: inside a call the guests already repeat themselves
var skip := 0              # this player already did it on their own screen
var objects := {}          # name -> object, for MIRRORED

var _ws: WebSocketPeer
var _open := false
var _why := ""
var _out: Array = []       # [[target, message]], sent together at the end of the frame
var _keys := {}
var _wait := 0.0


func active() -> bool:
	return role != OFF


func is_host() -> bool:
	return role == HOST


func is_guest() -> bool:
	return role == GUEST


# ------------------------------------------------------------ connecting

func server_url() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--coop-url="):
			return a.substr(11)
	if OS.has_feature("web"):
		var origin = JavaScriptBridge.eval("location.origin.replace(/^http/, 'ws')", true)
		if origin is String and origin != "":
			return origin + "/coop"
	return HOME.replace("https", "wss") + "/coop"


## The link (and QR code) that takes somebody straight into this room.
func join_link() -> String:
	var page := HOME + "/speel/"
	if OS.has_feature("web"):
		var here = JavaScriptBridge.eval("location.origin + location.pathname", true)
		if here is String and here != "":
			page = here
	return page + "?kamer=" + code


## The room in the address bar (?kamer=BKTR), or "".
func invited_to() -> String:
	if OS.has_feature("web"):
		var c = JavaScriptBridge.eval("new URLSearchParams(location.search).get('kamer') || ''", true)
		if c is String:
			return clean_code(c)
	return ""


static func clean_code(s: String) -> String:
	var out := ""
	for ch in s.to_upper():
		if ch >= "A" and ch <= "Z":
			out += ch
	return out.substr(0, 4)


## Open a room (no code) or join one.
func connect_to(room := "") -> void:
	close()
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 20
	_ws.outbound_buffer_size = 1 << 20
	_ws.max_queued_packets = 4096
	_why = ""
	_wait = 0.0
	var url := server_url() + "?v=%d" % PROTO + ("&room=" + room if room != "" else "")
	if _ws.connect_to_url(url) != OK:
		_ws = null
		failed.emit.call_deferred(WHY.offline)


func connecting() -> bool:
	return _ws != null and role == OFF


func close() -> void:
	if _ws:
		_ws.close()
	_ws = null
	_open = false
	role = OFF
	me = 0
	code = ""
	live = false
	quiet = 0
	skip = 0
	players.clear()
	_out.clear()


func _fail(why: String) -> void:
	close()
	failed.emit(WHY.get(why, WHY.lost))


func _process(dt: float) -> void:
	if _ws == null:
		return
	_ws.poll()
	var st := _ws.get_ready_state()
	if st == WebSocketPeer.STATE_CONNECTING:
		_wait += dt
		if _wait > 12.0:
			_fail("offline")
		return
	if st == WebSocketPeer.STATE_OPEN and not _open:
		_open = true
		if not OS.has_feature("web"):
			_ws.set_no_delay(true)
	while _ws and _ws.get_available_packet_count() > 0:
		var pk := _ws.get_packet()
		if _ws.was_string_packet():
			_control(pk.get_string_from_utf8())
		elif pk.size() > 1:
			var batch = bytes_to_var(pk.slice(1))
			if batch is Array:
				for m in batch:
					if m is Array and not m.is_empty() and m[0] is String and _ws:
						_receive(pk[0], m)
	if _ws and st == WebSocketPeer.STATE_CLOSED:
		if _why == "":   # the relay gives its reason twice: the last message can get lost in the closing
			_why = _ws.get_close_reason()
		_fail(_why if _why != "" else ("lost" if _open else "offline"))


func _control(text: String) -> void:
	var m = JSON.parse_string(text)
	if not m is Dictionary:
		return
	match m.get("t", ""):
		"room":
			code = m.code
			me = int(m.id)
			role = HOST if me == 1 else GUEST
			players = {me: _player(my_name)}
			send(1 if role == GUEST else 0, ["hello", my_name])
			lobby_changed.emit()
		"leave":
			var id := int(m.id)
			if players.has(id):
				left.emit(id)
				players.erase(id)
				if role == HOST:
					_send_roster()
				lobby_changed.emit()
		"error":
			_why = m.get("why", "lost")


static func _player(nm: String) -> Dictionary:
	return {"name": nm, "hearts": 3, "out": 0.0, "score": 0, "ready": false}


func _receive(from: int, m: Array) -> void:
	match m[0]:
		"hello":
			if role == HOST and m.size() > 1:
				players[from] = _player(String(m[1]).strip_edges().substr(0, 12))
				if players[from].name == "":
					players[from].name = "Maatje"
				_send_roster()
				lobby_changed.emit()
				received.emit(from, m)
		"roster":
			if from != 1 or role != GUEST:
				return
			var old := players
			players = {}
			for id in m[1]:
				players[id] = old.get(id, _player(""))
				players[id].name = m[1][id]
			lobby_changed.emit()
		"c":
			if from == 1 and role == GUEST:
				_repeat(m)
		_:
			received.emit(from, m)


func _send_roster() -> void:
	var names := {}
	for id in players:
		names[id] = players[id].name
	send(0, ["roster", names])


# ------------------------------------------------------------ sending

## Queue a message (target 0 = everybody else); it leaves at the end of the frame.
func send(target: int, m: Array) -> void:
	if _ws:
		_out.append([target, m])


func flush() -> void:
	if _ws == null or not _open or _out.is_empty():
		return
	var i := 0
	while i < _out.size():   # what goes to the same player(s) shares a frame; the order stays
		var target: int = _out[i][0]
		var batch := []
		while i < _out.size() and _out[i][0] == target:
			batch.append(_out[i][1])
			i += 1
		var pk := PackedByteArray([target])
		pk.append_array(var_to_bytes(batch))
		_ws.send(pk)
	_out.clear()


## Host: something happened that the guests must hear about, whoever caused it.
func event(m: Array) -> void:
	if role != HOST or not live:
		return
	if skip == 0:
		send(0, m)
		return
	for id in players:
		if id != me and id != skip:
			send(id, m)


## Host, at the start of a mirrored method: have the guests call it too. Whatever that method calls in turn must not
## be sent as well: put `Net.quiet += 1` ... `Net.quiet -= 1` round it.
func tap(obj: Object, method: String, args := []) -> void:
	if role == HOST and live and quiet == 0:
		event(["c", _keys.get(obj, ""), method, args])


## Call obj.method here and on every guest.
func both(obj: Object, method: String, args := []) -> void:
	tap(obj, method, args)
	quiet += 1
	obj.callv(method, args)
	quiet -= 1


## A guest hit something: the host decides what it's worth.
func claim(m: Array) -> void:
	if role == GUEST:
		send(1, m)


func register(key: String, obj: Object) -> void:
	objects[key] = obj
	_keys[obj] = key


func _repeat(m: Array) -> void:
	if m.size() < 4 or not live or not (m[2] in MIRRORED.get(m[1], [])) or not m[3] is Array:
		return
	var obj = objects.get(m[1])
	if obj and obj.has_method(m[2]):
		obj.callv(m[2], m[3])
