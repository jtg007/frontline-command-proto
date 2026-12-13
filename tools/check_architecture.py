#!/usr/bin/env python3
"""Architecture ratchet gate & exact Godot 4 GDScript dependency scanner.

Enforces the binding architecture constitution (AGENTS.md + docs/ARCHITECTURE_CONTRACTS.md):
  1. One-way layer dependency law (and absolute server <-> client isolation + sole @rpc in NetBridge)
  2. Anti-single-core entity tick law (no _process/_physics_process outside explicit root allowlist)
  3. Input & ActionOwner discipline (cmd_clobbers = 0, owner_conflicts = 0, ratcheted legacy_role_chains)
  4. God-class line-count ratchet (350-line default, frozen exact IST ceilings for legacy files)
  5. Tick-rate coupling ratchet (no new 30/60 Hz literals, raw *_TICKS, or per-tick lerpf outside TickConfig)

Also provides an exact GDScript dependency query mode:
  python3 tools/check_architecture.py --deps <path_or_symbol>
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from collections import deque
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any


SCAN_DIRS = ("src", "tests", "tools")

# Contract 1.1 one-way layer permissions inside src/
LAYER_ALLOWED_TARGETS: dict[str, set[str]] = {
    "core": {"core"},
    "defs": {"core", "defs"},
    "world": {"core", "world"},
    "rules": {"core", "defs", "world", "rules"},
    "sim": {"core", "defs", "rules", "sim"},
    "net": {"core", "defs", "rules", "sim", "net"},
    "server": {"core", "defs", "world", "rules", "sim", "net", "server"},
    "client": {"core", "defs", "world", "rules", "sim", "net", "client"},
    "root": {"core", "defs", "world", "rules", "sim", "net", "server", "client", "root"},
}

RE_CLASS_NAME = re.compile(r"^\s*class_name\s+([A-Za-z_]\w*)\b", re.MULTILINE)
RE_EXTENDS_CLASS = re.compile(r"^\s*extends\s+([A-Za-z_]\w*)\b", re.MULTILINE)
RE_EXTENDS_PATH = re.compile(r'^\s*extends\s+["\']res://([^"\']+)["\']', re.MULTILINE)
RE_PRELOAD_LOAD = re.compile(
    r'\b(?:ResourceLoader\.)?(preload|load)\s*\(\s*["\']res://([^"\']+)["\']'
)
RE_RPC_ANNOTATION = re.compile(r"@rpc\b")
RE_PROCESS_FUNC = re.compile(r"^\s*func\s+(_(?:physics_)?process)\s*\(")
RE_RAW_INPUT = re.compile(
    r"(?<![.\w])Input\.\w+|\bfunc\s+(_input|_unhandled_input|_unhandled_key_input)\s*\("
)
RE_LATE_MASK_CLOBBER = re.compile(
    r"\b(?:buttons|action_mask)\s*&=\s*~"
)
RE_IF_ELIF = re.compile(r"^\s*(?:if|elif)\b")
RE_ROLE_FLAG_GROUPS = (
    re.compile(r"\.(?:alive\b|is_alive\s*\()"),
    re.compile(r"\.is_commander(?:\b|\s*\()"),
    re.compile(r"\.(?:vehicle_id\b|in_vehicle\s*\()"),
)
RE_ENUM_MODE = re.compile(r"^\s*enum\s+Mode\b")
RE_DIRECT_ROLE_WRITE = re.compile(r"\.(?:is_commander|vehicle_id)\s*=(?!=)")

# Tick-rate coupling patterns (outside src/core/tick_config.gd)
RE_RAW_HZ_FRACTION = re.compile(r"\b\d+(?:\.\d+)?\s*/\s*(?:30|60)(?:\.0)?\b")
RE_TICK_RATE_CONST_OR_REF = re.compile(r"\bconst\s+TICK_RATE\b|\bNetProtocol\.TICK_RATE\b")
RE_RAW_TICKS_CONST = re.compile(r"\bconst\s+[A-Z0-9_]*_TICKS\b")
RE_TICK_STRIDE_MULT = re.compile(r"\bSNAPSHOT_INTERVAL_TICKS\s*\*\s*\d+")
RE_PER_TICK_SMOOTHING = re.compile(r"\bconst\s+SMOOTHING\b")
RE_RAW_30HZ_RANGE = re.compile(r"\brange\s*\(\s*30(?:\s*\*\s*\d+)?\s*\)")
RE_LERPF_CALL = re.compile(r"\blerpf\s*\(")
RE_CONST_BLEND_ARG = re.compile(
    r"^(?:[A-Za-z_]\w*\.)?SMOOTHING$|^(?:\d+\.\d+|\.\d+)$"
)


@dataclass
class GdFileInfo:
    rel_path: str
    abs_path: Path
    layer: str | None
    line_count: int
    class_name: str | None
    raw_lines: list[str]
    code_lines_no_comments: list[str]
    code_lines_no_strings: list[str]
    # target rel_path -> sorted list of reasons (e.g. "preload", "extends", "symbol:BuildRules")
    imports: dict[str, list[str]] = field(default_factory=dict)
    # non-.gd res:// preloads (e.g. .tscn)
    resource_imports: list[str] = field(default_factory=list)


def strip_comments_preserve_strings(text: str) -> list[str]:
    """Strip GDScript # comments while respecting single, double, and triple-quoted strings."""
    out_chars: list[str] = []
    n = len(text)
    i = 0
    in_quote: str | None = None
    while i < n:
        ch = text[i]
        if in_quote is not None:
            if len(in_quote) == 3:
                if text[i : i + 3] == in_quote:
                    out_chars.append(in_quote)
                    in_quote = None
                    i += 3
                    continue
                out_chars.append(ch)
                i += 1
            else:
                if ch == "\\" and i + 1 < n:
                    out_chars.append(ch)
                    out_chars.append(text[i + 1])
                    i += 2
                    continue
                out_chars.append(ch)
                if ch == in_quote or ch == "\n":
                    in_quote = None
                i += 1
        else:
            if text[i : i + 3] in ('"""', "'''"):
                in_quote = text[i : i + 3]
                out_chars.append(in_quote)
                i += 3
            elif ch in ('"', "'"):
                in_quote = ch
                out_chars.append(ch)
                i += 1
            elif ch == "#":
                while i < n and text[i] != "\n":
                    i += 1
            else:
                out_chars.append(ch)
                i += 1
    return "".join(out_chars).splitlines()


def strip_comments_and_strings(text: str) -> list[str]:
    """Strip both comments and string literal contents (preserving line count and newlines)."""
    out_chars: list[str] = []
    n = len(text)
    i = 0
    in_quote: str | None = None
    while i < n:
        ch = text[i]
        if in_quote is not None:
            if len(in_quote) == 3:
                if text[i : i + 3] == in_quote:
                    in_quote = None
                    i += 3
                    continue
                if ch == "\n":
                    out_chars.append("\n")
                else:
                    out_chars.append(" ")
                i += 1
            else:
                if ch == "\\" and i + 1 < n:
                    out_chars.append("  ")
                    i += 2
                    continue
                if ch == in_quote:
                    in_quote = None
                    out_chars.append(" ")
                elif ch == "\n":
                    in_quote = None
                    out_chars.append("\n")
                else:
                    out_chars.append(" ")
                i += 1
        else:
            if text[i : i + 3] in ('"""', "'''"):
                in_quote = text[i : i + 3]
                out_chars.append("   ")
                i += 3
            elif ch in ('"', "'"):
                in_quote = ch
                out_chars.append(" ")
                i += 1
            elif ch == "#":
                while i < n and text[i] != "\n":
                    i += 1
            else:
                out_chars.append(ch)
                i += 1
    return "".join(out_chars).splitlines()


def layer_of(rel_path: str) -> str | None:
    parts = Path(rel_path).parts
    if not parts or parts[0] != "src":
        return None
    if len(parts) == 2:
        return "root"
    return parts[1]


def normalize_rel(path: str) -> str:
    p = path.strip().replace("\\", "/")
    if p.startswith("res://"):
        p = p[len("res://") :]
    while p.startswith("./"):
        p = p[2:]
    return p


def has_per_tick_lerpf(code_line: str) -> bool:
    """Detect lerpf(a, b, <constant_or_SMOOTHING>) using balanced-parenthesis parsing."""
    for match in RE_LERPF_CALL.finditer(code_line):
        start = match.end()
        depth = 1
        args: list[str] = []
        buf: list[str] = []
        i = start
        while i < len(code_line) and depth > 0:
            ch = code_line[i]
            if ch == "(":
                depth += 1
                buf.append(ch)
            elif ch == ")":
                depth -= 1
                if depth == 0:
                    args.append("".join(buf).strip())
                else:
                    buf.append(ch)
            elif ch == "," and depth == 1:
                args.append("".join(buf).strip())
                buf = []
            else:
                buf.append(ch)
            i += 1
        if len(args) == 3:
            third = args[2].strip()
            if RE_CONST_BLEND_ARG.match(third):
                return True
    return False


def scan_gd_files(root: Path) -> tuple[dict[str, GdFileInfo], dict[str, str]]:
    files: dict[str, GdFileInfo] = {}
    class_to_file: dict[str, str] = {}

    gd_paths: list[Path] = []
    for scan_dir in SCAN_DIRS:
        base = root / scan_dir
        if base.is_dir():
            gd_paths.extend(sorted(base.rglob("*.gd")))

    for abs_path in sorted(set(gd_paths)):
        rel = abs_path.relative_to(root).as_posix()
        text = abs_path.read_text(encoding="utf-8")
        raw_lines = text.splitlines()
        no_comments = strip_comments_preserve_strings(text)
        no_strings = strip_comments_and_strings(text)
        no_comments_joined = "\n".join(no_comments)
        cn_match = RE_CLASS_NAME.search(no_comments_joined)
        cn = cn_match.group(1) if cn_match else None
        if cn:
            class_to_file[cn] = rel
        files[rel] = GdFileInfo(
            rel_path=rel,
            abs_path=abs_path,
            layer=layer_of(rel),
            line_count=len(raw_lines),
            class_name=cn,
            raw_lines=raw_lines,
            code_lines_no_comments=no_comments,
            code_lines_no_strings=no_strings,
        )

    # Precompile symbol regexes for fast, accurate static & type reference scanning
    symbol_patterns: list[tuple[str, str, re.Pattern[str], re.Pattern[str]]] = [
        (
            cls,
            target,
            re.compile(rf"(?<![.\w]){re.escape(cls)}\."),
            re.compile(rf"(?<![.\w]){re.escape(cls)}\b"),
        )
        for cls, target in sorted(class_to_file.items())
    ]

    for rel, info in files.items():
        no_comments_text = "\n".join(info.code_lines_no_comments)
        no_strings_text = "\n".join(info.code_lines_no_strings)
        imp: dict[str, set[str]] = {}

        # 1. extends "res://..."
        for m in RE_EXTENDS_PATH.finditer(no_comments_text):
            target = normalize_rel(m.group(1))
            if target != rel:
                if target in files:
                    imp.setdefault(target, set()).add("extends_path")
                else:
                    info.resource_imports.append(target)

        # 2. extends ClassName
        m_ext = RE_EXTENDS_CLASS.search(no_comments_text)
        if m_ext:
            ext_cls = m_ext.group(1)
            if ext_cls in class_to_file and class_to_file[ext_cls] != rel:
                imp.setdefault(class_to_file[ext_cls], set()).add(f"extends:{ext_cls}")

        # 3. preload("res://...") / load("res://...") / ResourceLoader.load("res://...")
        for m in RE_PRELOAD_LOAD.finditer(no_comments_text):
            kind = m.group(1)
            target = normalize_rel(m.group(2))
            if target == rel:
                continue
            if target in files or target.endswith(".gd"):
                imp.setdefault(target, set()).add(kind)
            else:
                info.resource_imports.append(target)

        # 4. ClassName. static references and type/identifier references
        for cls, target, rx_static, rx_ident in symbol_patterns:
            if target == rel:
                continue
            if rx_static.search(no_strings_text):
                imp.setdefault(target, set()).add(f"static:{cls}.")
            elif rx_ident.search(no_strings_text):
                imp.setdefault(target, set()).add(f"symbol:{cls}")

        info.imports = {k: sorted(v) for k, v in sorted(imp.items())}
        info.resource_imports = sorted(set(info.resource_imports))

    return files, class_to_file


def resolve_dep_target(
    query: str,
    files: dict[str, GdFileInfo],
    class_to_file: dict[str, str],
) -> str | None:
    norm = normalize_rel(query)
    if norm in files:
        return norm
    if query in class_to_file:
        return class_to_file[query]
    # Case-insensitive class_name match
    lower = query.lower()
    for cls, rel in class_to_file.items():
        if cls.lower() == lower:
            return rel
    # Basename match if unambiguous
    matches = [rel for rel in files if Path(rel).name == norm or Path(rel).stem == norm]
    if len(matches) == 1:
        return matches[0]
    return None


def compute_deps(
    target_rel: str,
    files: dict[str, GdFileInfo],
) -> dict[str, Any]:
    reverse_graph: dict[str, dict[str, list[str]]] = {rel: {} for rel in files}
    for src_rel, info in files.items():
        for dst_rel, reasons in info.imports.items():
            if dst_rel in reverse_graph:
                reverse_graph[dst_rel][src_rel] = reasons

    direct_imports = files[target_rel].imports
    direct_callers = dict(sorted(reverse_graph.get(target_rel, {}).items()))

    # BFS over reverse graph for transitively affected files with hop distances
    visited: dict[str, int] = {}
    queue: deque[tuple[str, int]] = deque()
    for caller in sorted(direct_callers):
        visited[caller] = 1
        queue.append((caller, 1))
    while queue:
        curr, depth = queue.popleft()
        for parent in sorted(reverse_graph.get(curr, {})):
            if parent == target_rel or parent in visited:
                continue
            visited[parent] = depth + 1
            queue.append((parent, depth + 1))

    return {
        "target": target_rel,
        "class_name": files[target_rel].class_name,
        "direct_imports": direct_imports,
        "resource_imports": files[target_rel].resource_imports,
        "direct_callers": direct_callers,
        "transitively_affected": [
            {"file": f, "hop": visited[f]}
            for f in sorted(visited, key=lambda x: (visited[x], x))
        ],
    }


def load_ratchet(ratchet_path: Path) -> dict[str, Any]:
    if not ratchet_path.is_file():
        return {
            "schema_version": 1,
            "default_max_lines": 350,
            "max_lines_overrides": {},
            "allowed_rpc_files": ["src/net/net_bridge.gd"],
            "allowed_process_roots": {},
            "allowed_input_files": [
                "src/client/client_input.gd",
            ],
            "legacy_raw_input_sites": {},
            "legacy_layer_couplings": [],
            "legacy_role_chains": {},
            "legacy_tick_couplings": {},
        }
    return json.loads(ratchet_path.read_text(encoding="utf-8"))


def audit_repository(root: Path, ratchet_path: Path) -> dict[str, Any]:
    files, _class_to_file = scan_gd_files(root)
    ratchet = load_ratchet(ratchet_path)

    default_max_lines = int(ratchet.get("default_max_lines", 350))
    max_lines_overrides: dict[str, int] = {
        normalize_rel(k): int(v) for k, v in ratchet.get("max_lines_overrides", {}).items()
    }
    allowed_rpc_files = {normalize_rel(p) for p in ratchet.get("allowed_rpc_files", ["src/net/net_bridge.gd"])}
    allowed_process_roots: dict[str, set[str]] = {
        normalize_rel(k): set(v.get("hooks", []))
        for k, v in ratchet.get("allowed_process_roots", {}).items()
    }
    allowed_input_files = {
        normalize_rel(p) for p in ratchet.get("allowed_input_files", [])
    }
    legacy_raw_input_caps: dict[str, int] = {
        normalize_rel(k): int(v["max_count"] if isinstance(v, dict) else v)
        for k, v in ratchet.get("legacy_raw_input_sites", {}).items()
    }
    legacy_layer_allow: set[tuple[str, str]] = {
        (normalize_rel(item["source"]), normalize_rel(item["target"]))
        for item in ratchet.get("legacy_layer_couplings", [])
    }
    legacy_role_chain_caps: dict[str, int] = {
        normalize_rel(k): int(v["max_count"] if isinstance(v, dict) else v)
        for k, v in ratchet.get("legacy_role_chains", {}).items()
    }
    legacy_tick_caps: dict[str, int] = {
        normalize_rel(k): int(v["max_count"] if isinstance(v, dict) else v)
        for k, v in ratchet.get("legacy_tick_couplings", {}).items()
    }

    action_owner_exists = "src/rules/action_owner.gd" in files

    layer_violations: list[str] = []
    rpc_violations: list[str] = []
    entity_tick_violations: list[str] = []
    cmd_clobbers: list[str] = []
    owner_conflicts: list[str] = []
    ratchet_breaches: list[str] = []
    ratchet_tightenings: list[str] = []

    observed_legacy_layer: set[tuple[str, str]] = set()
    observed_raw_input_counts: dict[str, int] = {}
    observed_role_chain_counts: dict[str, int] = {}
    observed_tick_counts: dict[str, int] = {}

    for rel, info in sorted(files.items()):
        # --- 1. One-way layer dependency check (src/ files) ---
        if info.layer is not None:
            allowed_targets = LAYER_ALLOWED_TARGETS.get(info.layer, set())
            for dst_rel, reasons in info.imports.items():
                dst_layer = layer_of(dst_rel)
                if dst_layer is None:
                    continue
                # Hard absolute law: server <-> client is NEVER allowed, even in ratchet.
                if (info.layer == "server" and dst_layer == "client") or (
                    info.layer == "client" and dst_layer == "server"
                ):
                    layer_violations.append(
                        f"{rel} ({info.layer}) -> {dst_rel} ({dst_layer}) [{', '.join(reasons)}]: "
                        "forbidden server <-> client cross-import"
                    )
                    continue
                if dst_layer not in allowed_targets:
                    pair = (rel, dst_rel)
                    if pair in legacy_layer_allow:
                        observed_legacy_layer.add(pair)
                    else:
                        layer_violations.append(
                            f"{rel} ({info.layer}) -> {dst_rel} ({dst_layer}) [{', '.join(reasons)}]: "
                            f"layer '{info.layer}' may only import from {sorted(allowed_targets)}"
                        )

        # --- 1b. Sole @rpc in NetBridge ---
        if info.layer is not None and rel not in allowed_rpc_files:
            for lineno, line in enumerate(info.code_lines_no_strings, 1):
                if RE_RPC_ANNOTATION.search(line):
                    rpc_violations.append(
                        f"{rel}:{lineno}: @rpc annotation outside NetBridge allowlist"
                    )

        # --- 2. Anti-Single-Core entity tick law (src/ files) ---
        if info.layer is not None:
            allowed_hooks = allowed_process_roots.get(rel, set())
            for lineno, line in enumerate(info.code_lines_no_comments, 1):
                m_proc = RE_PROCESS_FUNC.match(line)
                if m_proc:
                    hook = m_proc.group(1)
                    if hook not in allowed_hooks:
                        entity_tick_violations.append(
                            f"{rel}:{lineno}: forbidden '{hook}()' outside allowed_process_roots"
                        )

        # --- 3a. Input boundary & late bitmask clobbering (src/ files) ---
        if info.layer is not None:
            raw_input_lines: list[int] = []
            for lineno, line in enumerate(info.code_lines_no_strings, 1):
                if RE_RAW_INPUT.search(line):
                    raw_input_lines.append(lineno)
                if rel not in {"src/rules/action_owner.gd", "src/client/client_input.gd"}:
                    if RE_LATE_MASK_CLOBBER.search(line):
                        cmd_clobbers.append(
                            f"{rel}:{lineno}: late bitmask clearing outside ActionOwner/ClientInput"
                        )

            if raw_input_lines and rel not in allowed_input_files:
                observed_raw_input_counts[rel] = len(raw_input_lines)
                cap = legacy_raw_input_caps.get(rel, 0)
                if cap == 0:
                    for lineno in raw_input_lines:
                        cmd_clobbers.append(
                            f"{rel}:{lineno}: raw Godot input query outside allowed_input_files"
                        )
                elif len(raw_input_lines) > cap:
                    excess = len(raw_input_lines) - cap
                    msg = (
                        f"{rel}: raw input sites grew to {len(raw_input_lines)} "
                        f"(frozen ratchet max={cap}, +{excess})"
                    )
                    cmd_clobbers.append(msg)
                    ratchet_breaches.append(msg)

        # --- 3b. Role guard chains & ActionOwner conflict check (src/ files) ---
        if info.layer is not None and rel != "src/rules/action_owner.gd":
            role_chain_lines: list[int] = []
            for lineno, line in enumerate(info.code_lines_no_strings, 1):
                if RE_IF_ELIF.match(line):
                    matched_groups = sum(1 for rx in RE_ROLE_FLAG_GROUPS if rx.search(line))
                    if matched_groups >= 2:
                        role_chain_lines.append(lineno)
                if action_owner_exists:
                    if RE_ENUM_MODE.match(line):
                        owner_conflicts.append(
                            f"{rel}:{lineno}: competing 'enum Mode' outside ActionOwner"
                        )
                    if RE_DIRECT_ROLE_WRITE.search(line):
                        owner_conflicts.append(
                            f"{rel}:{lineno}: direct role-flag mutation outside ActionOwner"
                        )

            if role_chain_lines:
                observed_role_chain_counts[rel] = len(role_chain_lines)
                cap = legacy_role_chain_caps.get(rel, 0)
                if len(role_chain_lines) > cap:
                    msg = (
                        f"{rel}: role-guard chains={len(role_chain_lines)} exceeds "
                        f"ratchet max={cap} (lines {role_chain_lines})"
                    )
                    ratchet_breaches.append(msg)
                    if action_owner_exists:
                        owner_conflicts.append(msg)

        # --- 4. God-class line-count ratchet (all scanned .gd files) ---
        max_lines = max_lines_overrides.get(rel, default_max_lines)
        if info.line_count > max_lines:
            ratchet_breaches.append(
                f"{rel}: {info.line_count} lines exceeds limit {max_lines} "
                f"(+{info.line_count - max_lines})"
            )

        # --- 5. Tick-rate coupling ratchet (all scanned .gd files except tick_config.gd) ---
        if rel != "src/core/tick_config.gd":
            tick_hits: list[tuple[int, str]] = []
            for lineno, line in enumerate(info.code_lines_no_strings, 1):
                kinds: list[str] = []
                if RE_RAW_HZ_FRACTION.search(line):
                    kinds.append("raw_hz_fraction")
                if RE_TICK_RATE_CONST_OR_REF.search(line):
                    kinds.append("tick_rate")
                if RE_RAW_TICKS_CONST.search(line):
                    kinds.append("raw_ticks_const")
                if RE_TICK_STRIDE_MULT.search(line):
                    kinds.append("tick_stride_mult")
                if rel.startswith(("src/sim/", "src/server/")):
                    if RE_PER_TICK_SMOOTHING.search(line):
                        kinds.append("per_tick_smoothing")
                    if has_per_tick_lerpf(line):
                        kinds.append("per_tick_lerpf")
                if RE_RAW_30HZ_RANGE.search(line):
                    kinds.append("raw_30hz_range")
                if kinds:
                    tick_hits.append((lineno, "+".join(kinds)))

            if tick_hits:
                observed_tick_counts[rel] = len(tick_hits)
                cap = legacy_tick_caps.get(rel, 0)
                if len(tick_hits) > cap:
                    sample = ", ".join(f"L{ln}:{k}" for ln, k in tick_hits[:6])
                    ratchet_breaches.append(
                        f"{rel}: tick couplings={len(tick_hits)} exceeds ratchet max={cap} ({sample})"
                    )

    # --- Ratchet tightening check (--ratchet-check) ---
    for rel, cap in sorted(max_lines_overrides.items()):
        if rel not in files:
            ratchet_tightenings.append(f"max_lines_overrides[{rel}]: file removed (delete override)")
        else:
            cur = files[rel].line_count
            if cur <= default_max_lines:
                ratchet_tightenings.append(
                    f"max_lines_overrides[{rel}]: shrunk to {cur} <= {default_max_lines} (remove override!)"
                )
            elif cur < cap:
                ratchet_tightenings.append(
                    f"max_lines_overrides[{rel}]: shrunk from {cap} to {cur} (-{cap - cur} lines; tighten cap!)"
                )

    for src_rel, dst_rel in sorted(legacy_layer_allow):
        if (src_rel, dst_rel) not in observed_legacy_layer:
            ratchet_tightenings.append(
                f"legacy_layer_couplings[{src_rel} -> {dst_rel}]: resolved (remove exemption!)"
            )

    for rel, cap in sorted(legacy_raw_input_caps.items()):
        cur = observed_raw_input_counts.get(rel, 0)
        if cur < cap:
            ratchet_tightenings.append(
                f"legacy_raw_input_sites[{rel}]: shrunk from {cap} to {cur} (tighten cap!)"
            )

    for rel, cap in sorted(legacy_role_chain_caps.items()):
        cur = observed_role_chain_counts.get(rel, 0)
        if cur < cap:
            ratchet_tightenings.append(
                f"legacy_role_chains[{rel}]: shrunk from {cap} to {cur} (tighten cap!)"
            )

    for rel, cap in sorted(legacy_tick_caps.items()):
        cur = observed_tick_counts.get(rel, 0)
        if cur < cap:
            ratchet_tightenings.append(
                f"legacy_tick_couplings[{rel}]: shrunk from {cap} to {cur} (tighten cap!)"
            )

    arch_violations_count = (
        len(layer_violations) + len(rpc_violations) + len(entity_tick_violations)
    )
    ok = (
        arch_violations_count == 0
        and len(cmd_clobbers) == 0
        and len(owner_conflicts) == 0
        and len(ratchet_breaches) == 0
    )

    return {
        "ok": ok,
        "scanned_files": len(files),
        "action_owner_present": action_owner_exists,
        "metrics": {
            "arch_violations": arch_violations_count,
            "layer_violations": len(layer_violations),
            "rpc_violations": len(rpc_violations),
            "entity_tick_violations": len(entity_tick_violations),
            "owner_conflicts": len(owner_conflicts),
            "cmd_clobbers": len(cmd_clobbers),
            "ratchet_breaches": len(ratchet_breaches),
        },
        "legacy": {
            "legacy_layer_couplings": len(observed_legacy_layer),
            "legacy_raw_input_sites": sum(observed_raw_input_counts.values()),
            "legacy_role_chains": sum(observed_role_chain_counts.values()),
            "legacy_tick_couplings": sum(observed_tick_counts.values()),
            "oversized_files": {
                rel: files[rel].line_count
                for rel in sorted(max_lines_overrides)
                if rel in files
            },
        },
        "violations": {
            "layer_violations": layer_violations,
            "rpc_violations": rpc_violations,
            "entity_tick_violations": entity_tick_violations,
            "owner_conflicts": owner_conflicts,
            "cmd_clobbers": cmd_clobbers,
            "ratchet_breaches": ratchet_breaches,
        },
        "ratchet_tightenings": ratchet_tightenings,
    }


def print_deps_report(deps: dict[str, Any]) -> None:
    cn = deps["class_name"] or "(no class_name)"
    print(f"TARGET: {deps['target']} (class_name: {cn})")
    print(f"\nDIRECT IMPORTS ({len(deps['direct_imports'])}):")
    if deps["direct_imports"]:
        for dst, reasons in deps["direct_imports"].items():
            print(f"  -> {dst} [{', '.join(reasons)}]")
    else:
        print("  (none)")
    if deps["resource_imports"]:
        print(f"\nRESOURCE IMPORTS ({len(deps['resource_imports'])}):")
        for res in deps["resource_imports"]:
            print(f"  -> res://{res}")
    print(f"\nDIRECT CALLERS ({len(deps['direct_callers'])}):")
    if deps["direct_callers"]:
        for src, reasons in deps["direct_callers"].items():
            print(f"  <- {src} [{', '.join(reasons)}]")
    else:
        print("  (none)")
    print(f"\nTRANSITIVELY AFFECTED FILES ({len(deps['transitively_affected'])}):")
    if deps["transitively_affected"]:
        for item in deps["transitively_affected"]:
            print(f"  [hop {item['hop']}] {item['file']}")
    else:
        print("  (none)")


def print_audit_report(report: dict[str, Any], show_ratchet_check: bool) -> None:
    m = report["metrics"]
    leg = report["legacy"]
    status = "PASS" if report["ok"] else "FAIL"
    print(
        f"ARCH_GATE: {status} | files={report['scanned_files']} | "
        f"arch_violations={m['arch_violations']} "
        f"(layer={m['layer_violations']}, rpc={m['rpc_violations']}, entity_tick={m['entity_tick_violations']}) | "
        f"owner_conflicts={m['owner_conflicts']} | cmd_clobbers={m['cmd_clobbers']} | "
        f"ratchet_breaches={m['ratchet_breaches']}"
    )
    print(
        f"LEGACY_RATCHET: layer_couplings={leg['legacy_layer_couplings']} | "
        f"role_chains={leg['legacy_role_chains']} | "
        f"tick_couplings={leg['legacy_tick_couplings']} | "
        f"raw_input_sites={leg['legacy_raw_input_sites']} | "
        f"oversized_files={len(leg['oversized_files'])}"
    )

    for category, items in report["violations"].items():
        if items:
            print(f"\n[{category.upper()}] ({len(items)}):")
            for item in items:
                print(f"  - {item}")

    if show_ratchet_check:
        tight = report["ratchet_tightenings"]
        if tight:
            print(f"\n[RATCHET_TIGHTENINGS_AVAILABLE] ({len(tight)}):")
            for item in tight:
                print(f"  * {item}")
        else:
            print("\n[RATCHET_CHECK] All ratchets are flush with current baseline (0 shrinkages).")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Godot 4 GDScript dependency scanner & architecture ratchet gate."
    )
    parser.add_argument(
        "--root",
        type=Path,
        default=Path(__file__).resolve().parent.parent,
        help="Repository root directory (default: parent of tools/).",
    )
    parser.add_argument(
        "--ratchet",
        type=Path,
        default=None,
        help="Path to architecture_ratchet.json (default: <root>/tools/architecture_ratchet.json).",
    )
    parser.add_argument(
        "--deps",
        metavar="PATH_OR_SYMBOL",
        help="Show direct imports, direct callers, and transitively affected GDScript files.",
    )
    parser.add_argument(
        "--ratchet-check",
        action="store_true",
        help="Report any ratcheted ceilings that have shrunk and can be tightened.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Emit machine-readable JSON output.",
    )
    parser.add_argument(
        "--summary",
        action="store_true",
        help="Emit compact one-line metric summary for dev_quality.sh.",
    )
    args = parser.parse_args(argv)
    root = args.root.resolve()
    ratchet_path = (
        args.ratchet.resolve()
        if args.ratchet is not None
        else root / "tools" / "architecture_ratchet.json"
    )

    if args.deps:
        files, class_to_file = scan_gd_files(root)
        target = resolve_dep_target(args.deps, files, class_to_file)
        if target is None:
            print(f"ERROR: Could not resolve GDScript file or class_name '{args.deps}'", file=sys.stderr)
            return 2
        deps = compute_deps(target, files)
        if args.json:
            print(json.dumps(deps, indent=2))
        else:
            print_deps_report(deps)
        return 0

    report = audit_repository(root, ratchet_path)
    if args.json:
        print(json.dumps(report, indent=2))
    elif args.summary:
        m = report["metrics"]
        leg = report["legacy"]
        print(
            f"arch_violations={m['arch_violations']} | "
            f"owner_conflicts={m['owner_conflicts']} | "
            f"cmd_clobbers={m['cmd_clobbers']} | "
            f"ratchet_breaches={m['ratchet_breaches']} | "
            f"legacy_etappe1(layer_couplings={leg['legacy_layer_couplings']}, "
            f"role_chains={leg['legacy_role_chains']}, "
            f"tick_couplings={leg['legacy_tick_couplings']}, "
            f"raw_input_sites={leg['legacy_raw_input_sites']}, "
            f"oversized_files={len(leg['oversized_files'])})"
        )
    else:
        print_audit_report(report, show_ratchet_check=args.ratchet_check)
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
