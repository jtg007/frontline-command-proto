# Playtest 2 — Quick Join (2 Players, ~15 Minutes)

> **Build Scope — Current IST Prototype (`Steps A–F` Baseline, Default Server Mode):**
> This guide documents the **current playable IST build (`Steps A–F`)** prior to the upcoming `60 Hz` Stage-2 prediction, combat/armor, and drivable CV stages (see [`docs/ROADMAP_STATUS.md`](ROADMAP_STATUS.md) when browsing the repository). In this build, movement uses Stage-1 server-authoritative interpolation (`30 Hz` tick / `15 Hz` snapshots) and the Command Vehicle is a static base station.

**Goal:** Earn team resources with a **Refinery**, place and construct a **Vehicle Factory**, **buy a tank**,
and drive it out to the Commander's waypoint — catching every economy, building, or UI annoyance.

## 1. Start

1. Unzip the client for your system and start `FrontlineCommand` (`.exe` on Windows, `.x86_64` on Linux).
2. The server address is already filled in (or click **Host local test server + join** to test solo). Type your name and **both pick team Blue**.
3. Click **Join**. Your team starts with **150 resources**.

## 2. Play

| Step | Commander | Engineer / Driver |
|---|---|---|
| **1. Income** | Walk to the blue **COMMAND VEHICLE** and press **C**. Press **`2`** (or click **Refinery**) and left-click a green **RESOURCE NODE** (`-100 res`). Right-click near it to drop a waypoint. | Walk to the Refinery blueprint and **hold Left Mouse Button (or `F`)** until it reaches 100%. Your team now earns **`+50 res` every 3 s**. |
| **2. Factory** | Once your team reaches **300 res**, press **`3`** (or click **Factory**). Press **`R`** to rotate the exit lane, pick flat ground (green ghost), and left-click to place (`-300 res`). | Walk to the Vehicle Factory blueprint and **hold LMB / `F`** until it reaches 100%. |
| **3. Buy & Roll Out** | Press **`1`** (or right-click) to place a waypoint on the center hill. Watch the rollout. | Once your team reaches **200 res**, stand beside the completed Factory (clear of the spawn bay) and press **`B`** to buy a tank (`-200 res`). Press **`E`** at the tank to drive it to the waypoint! |

Other keys: **WASD** move/pan · **Q/E** rotate Commander camera · **Mouse wheel** zoom · **Right-click** cancel build tool / place waypoint · **K** respawn · **F2** switch team · **Esc** menu (mouse sensitivity) · **F8** save a bug report.

## 3. Report (1 Sentence Is Enough)

Post in Discord: build number (bottom-right corner), what you expected, what happened. For example:

> *Build b4, Playtest 2: resources dropped by 200 when I pressed B, but the tank did not appear (F8 zip attached).*

We are especially interested in:
- What was the **very first confusing moment** in placing, building, or buying?
- Were refusal messages (insufficient funds, unbuilt factory, blocked exit) immediately clear?
- Did the built tank roll out cleanly and feel smooth to drive?

**If something breaks, press F8.** A zip file is saved and its path is shown on screen (and copied to your clipboard).
Attach that zip to your message. It contains only the build, your system specs (OS/CPU/GPU), FPS statistics,
ping, economy summary, and the last 200 team-filtered game events. It contains no personal files.
