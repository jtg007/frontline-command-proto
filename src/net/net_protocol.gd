class_name NetProtocol
extends RefCounted
## Shared network constants. Bump ProtocolMeta.PROTOCOL_VERSION whenever an RPC signature,
## the snapshot layout or an Action id changes — mismatched clients are rejected at join.

const PROTOCOL_VERSION: int = ProtocolMeta.PROTOCOL_VERSION
const DEFAULT_PORT: int = ProtocolMeta.DEFAULT_PORT
const MAX_CLIENTS: int = ProtocolMeta.MAX_CLIENTS
## ENet user channels: 0 = reliable commands, 1 = input (unreliable sequenced),
## 2 = snapshots (unreliable sequenced).
const ENET_CHANNELS: int = 3

const INTERP_DELAY_SEC: float = 0.12   # ~2 snapshot intervals behind newest
const HELLO_TIMEOUT_SEC: float = 10.0
const CONNECT_TIMEOUT_SEC: float = 8.0

const BUTTON_JUMP: int = 1
const BUTTON_BUILD: int = 2

## Discrete player intents. Each carries a client-chosen, strictly increasing request_id.
enum Action {
	USE_VEHICLE = 1,     ## enter the nearest own-team vehicle, or exit the current one
	TOGGLE_COMMAND = 2,  ## take / leave the Commander seat at the team's Command Vehicle
	PLACE_WAYPOINT = 3,  ## Commander only: pos = world position
	RESPAWN = 4,         ## give up and respawn at the team spawn
	SWITCH_TEAM = 5,     ## move to the other team
	PLACE_REFINERY = 6,  ## Commander only: pos = world position (snaps to Resource Node)
	PLACE_FACTORY = 7,   ## Commander only: pos = world position, yaw = facing radians
	BUY_VEHICLE = 8,     ## Infantry at completed Factory: target_id = factory id (0 = nearest)
}


static func is_valid_action(action: int) -> bool:
	return action >= Action.USE_VEHICLE and action <= Action.BUY_VEHICLE


## Pure join handshake check: returns "" when allowed, or a plain-English rejection reason.
static func check_hello(
	protocol: int,
	build_id: String,
	manifest_hash: String,
	expected_build: String,
	expected_manifest: String
) -> String:
	if protocol != PROTOCOL_VERSION:
		return "Version mismatch: server runs protocol %d (build %s), you have protocol %d (build %s). Download the latest build." % [PROTOCOL_VERSION, expected_build, protocol, build_id]
	if expected_manifest == "" or manifest_hash != expected_manifest:
		var got: String = manifest_hash.left(12) if manifest_hash != "" else "none"
		return "Def manifest mismatch: server defs (%s) differ from yours (%s). Update or verify your game files." % [expected_manifest.left(12), got]
	return ""


## "host:port", "host" or "udp://host:port" -> host
static func parse_host(address: String) -> String:
	var a: String = _strip_scheme(address)
	var colon: int = a.rfind(":")
	if colon > 0 and a.substr(colon + 1).is_valid_int():
		return a.substr(0, colon)
	return a


static func parse_port(address: String, fallback: int = DEFAULT_PORT) -> int:
	var a: String = _strip_scheme(address)
	var colon: int = a.rfind(":")
	if colon > 0 and a.substr(colon + 1).is_valid_int():
		var p: int = a.substr(colon + 1).to_int()
		if p > 0 and p <= 65535:
			return p
	return fallback


static func _strip_scheme(address: String) -> String:
	var a: String = address.strip_edges()
	var scheme: int = a.find("://")
	if scheme >= 0:
		a = a.substr(scheme + 3)
	return a.trim_suffix("/")
