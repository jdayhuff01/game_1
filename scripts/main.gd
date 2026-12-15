extends Node
## The start menu and the network connection.

const View := preload("res://scripts/view.gd")

var game: Game
var _menu := CenterContainer.new()
var _address := LineEdit.new()
var _status := Label.new()
var _buttons: Array[Button] = []


func _ready() -> void:
	_build_menu()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(func(_id): _back_to_menu("The other player left."))
	multiplayer.connection_failed.connect(func(): _back_to_menu("Could not connect. Check the IP and that the host is waiting."))
	multiplayer.server_disconnected.connect(func(): _back_to_menu("Lost connection to the host."))


func _build_menu() -> void:
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_menu)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(420, 0)
	_menu.add_child(box)

	var title := Label.new()
	title.text = "HEARTHLANDS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	box.add_child(title)

	_add_button(box, "Host a game", host)
	_address.placeholder_text = "Host's Tailscale IP (100.x.x.x)"
	box.add_child(_address)
	_add_button(box, "Join", func(): join(_address.text.strip_edges()))
	_add_button(box, "Play against the computer", func(): _start_match([1]))

	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)


func _add_button(parent: Node, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)
	_buttons.append(button)


func host() -> void:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(NetworkSettings.PORT, 1) != OK:
		_status.text = "Could not host. Is the game already hosting on this PC?"
		return
	multiplayer.multiplayer_peer = peer
	_set_buttons_disabled(true)
	var tailscale_ips := Array(IP.get_local_addresses()).filter(_is_tailscale_ip)
	if tailscale_ips.is_empty():
		_status.text = "Waiting for a player... (No Tailscale IP found. Is Tailscale running?)"
	else:
		_status.text = "Waiting for a player... Tell them to join: %s" % tailscale_ips[0]


## Tailscale gives out addresses from 100.64.0.0 to 100.127.255.255.
func _is_tailscale_ip(address: String) -> bool:
	var parts := address.split(".")
	return parts.size() == 4 and parts[0] == "100" and int(parts[1]) >= 64 and int(parts[1]) <= 127


func join(address: String) -> void:
	var peer := ENetMultiplayerPeer.new()
	if address.is_empty() or peer.create_client(address, NetworkSettings.PORT) != OK:
		_status.text = "Type the host's IP address first."
		return
	multiplayer.multiplayer_peer = peer
	_set_buttons_disabled(true)
	_status.text = "Connecting..."


func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server():
		_start_match([1, id])


## Host only: make the map and tell everyone to start. "people" has the network
## id of each person playing; the computer takes the other countries.
func _start_match(people: Array) -> void:
	var ids := people.duplicate()
	while ids.size() < PlayerSettings.COUNT:
		ids.append(0)
	while true:
		var values := WorldMap.generate(randi())
		var map := WorldMap.new(values)
		# The host starts in the top left corner and the other player opposite, with
		# the other two corners for the rest.
		var near := WorldMapSettings.START_INSET
		var far := WorldMapSettings.SIZE - Vector2i.ONE * (near + 1)
		var corners := [Vector2i(near, near), far, Vector2i(far.x, near), Vector2i(near, far.y)]
		var starts := corners.map(map.nearest_land)
		# Retry if a corner is mostly sea, or the players can't reach each other on foot.
		if range(corners.size()).all(func(i):
				return Hex.distance(corners[i], starts[i]) <= WorldMapSettings.START_MAX_DRIFT \
						and (i == 0 or not map.find_path(starts[0], starts[i]).is_empty())):
			begin_match.rpc(values, starts, ids)
			return


@rpc("authority", "call_local", "reliable")
func begin_match(values: Array, starts: Array, ids: Array) -> void:
	_menu.hide()
	game = Game.new()
	game.name = "Game"  # must be the same on both computers for messages to arrive
	add_child(game)
	game.setup(values, starts, ids)
	var view := View.new()
	view.game = game
	game.add_child(view)


func _back_to_menu(message: String) -> void:
	if game != null:
		remove_child(game)
		game.queue_free()
		game = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_set_buttons_disabled(false)
	_menu.show()
	_status.text = message


func _set_buttons_disabled(disabled: bool) -> void:
	for button in _buttons:
		button.disabled = disabled
