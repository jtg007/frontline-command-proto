class_name ProtocolMeta
extends RefCounted
## Stateless transport metadata shared by core utilities (CLI args, build watermark)
## and NetProtocol. Bump PROTOCOL_VERSION whenever an RPC signature, snapshot layout,
## or Action id changes — mismatched clients are rejected at join.

const PROTOCOL_VERSION: int = 3
const DEFAULT_PORT: int = 27515
const MAX_CLIENTS: int = 32
