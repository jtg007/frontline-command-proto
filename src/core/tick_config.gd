class_name TickConfig
extends RefCounted
## Single source of truth for simulation and snapshot clocks (Contract 3).
## All gameplay durations live in seconds and convert exclusively through this module.
## Etappe 1A keeps 30 Hz sim / 15 Hz snapshots for 100% behavioral invariance;
## Stage 2 upgrades to 60 Hz / 30 Hz with client-side prediction.

const SIM_TICK_HZ: int = 30
const SNAPSHOT_HZ: int = 15
const DT: float = 1.0 / float(SIM_TICK_HZ)
const SNAPSHOT_INTERVAL_TICKS: int = SIM_TICK_HZ / SNAPSHOT_HZ


static func dt_for_hz(hz: int) -> float:
	if hz <= 0:
		return 0.0
	return 1.0 / float(hz)


## Converts a duration in seconds to a tick count at `hz` (positive durations clamp to >= 1 tick).
static func seconds_to_ticks(seconds: float, hz: int = SIM_TICK_HZ) -> int:
	if seconds <= 0.0 or hz <= 0:
		return 0
	return maxi(1, roundi(seconds * float(hz)))


static func ticks_to_seconds(ticks: int, hz: int = SIM_TICK_HZ) -> float:
	if hz <= 0:
		return 0.0
	return float(ticks) / float(hz)


## Frame-/tick-rate-invariant exponential smoothing factor: 1 - exp(-rate * dt).
static func exp_alpha(rate_per_sec: float, dt: float) -> float:
	if rate_per_sec <= 0.0 or dt <= 0.0:
		return 0.0
	return 1.0 - exp(-rate_per_sec * dt)
