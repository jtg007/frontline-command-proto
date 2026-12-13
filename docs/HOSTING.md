# Hosting a Dedicated Test Server

> **Build Scope — Current IST Prototype (`Steps A–F` Baseline, `PROTOCOL_VERSION = 2`):**
> Applies to the packaged headless Linux dedicated server for **Playtest 2** (default economy/building mode) and **Playtest 1** (`--starter-tank`). Current Stage-1 server simulation runs at `30 Hz` (upgrading to `60 Hz` simulation / `30 Hz` snapshots with `manifest_hash` verification and `Ed25519` moderation identities in Stages 1–2; see `docs/ROADMAP_STATUS.md`).

The dedicated server is a self-contained headless Linux `x86_64` program. It needs **one open UDP port** (default `27515`) that players can reach. About 1 CPU core and 200 MB RAM is plenty for early playtests.

## Option A — Linux VPS (Recommended, ~5 EUR/Month)

```bash
unzip frontline-command-<build>-server-linux.zip
cd frontline-command-<build>-server-linux
./start_server.sh                         # Playtest 2 default economy mode on UDP 27515
# ./start_server.sh --starter-tank        # Playtest 1 mode (pre-spawns 1 tank per team)
# PORT=28000 MAX_PLAYERS=32 ./start_server.sh
```

Open the UDP port in your firewall (e.g. `sudo ufw allow 27515/udp`). Players join directly with `<server-ip>:27515`.
To keep the server running after logout, run it inside `tmux`, `screen`, or a `systemd` unit.

## Option B — Home Linux PC + UDP Tunnel (Zero Port Forwarding)

Run `./start_server.sh` on any Linux machine and point a UDP tunnel service (for example `playit.gg`) at local **UDP** port `27515`. Share the public `host:port` address it prints.

## Pre-Filling the Server Address in Client Packages

From a repository checkout with Godot 4.7.x export templates installed, bake your public server address into the client join menu:

```bash
tools/package.sh --server-address=203.0.113.5:27515
```

## Logs, Version Checks & `F8` Bug Reports

- The server streams structured state events (`JOIN`, `LEAVE`, `COMMAND`, `ORDER`, `BUILD`, `ECON`, `BUY`, `BUG`) to `stdout`.
- When any connected player presses **`F8`**, the server sends that player a team-filtered event tail and writes a full all-team host copy to `~/.local/share/godot/app_userdata/Frontline Command Proto/bug_reports/`.
- Clients with a mismatched `NetProtocol.PROTOCOL_VERSION` are rejected cleanly at handshake with a plain-English update prompt.
