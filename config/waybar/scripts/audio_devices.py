#!/usr/bin/env python3
"""Устройства вывода звука для Quickshell-центра управления.

Печатает JSON:
    {"ok": bool, "default": "sink-name",
     "items": [{"name": "...", "label": "...", "active": true}, ...]}
"""
from __future__ import annotations

import json
import shutil
import subprocess

ICON_SPEAKER = "\U000F057E"


def run(args: list[str], timeout: int = 4) -> str:
    try:
        proc = subprocess.run(
            args,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
        return proc.stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def main() -> None:
    if not shutil.which("pactl"):
        print(json.dumps({
            "ok": False,
            "default": "",
            "items": [],
        }, ensure_ascii=False))
        return

    default_sink = run(["pactl", "get-default-sink"]).strip()
    raw = run(["pactl", "-f", "json", "list", "sinks"])
    items: list[dict] = []

    try:
        sinks = json.loads(raw)
    except json.JSONDecodeError:
        sinks = []

    for sink in sinks:
        name = sink.get("name", "")
        if not name:
            continue
        label = sink.get("description") or name
        items.append({
            "name": name,
            "label": label,
            "active": name == default_sink,
            "icon": ICON_SPEAKER,
        })

    # Старые версии pactl без JSON: разбираем короткий список.
    if not items:
        for line in run(["pactl", "list", "short", "sinks"]).splitlines():
            parts = line.split("\t")
            if len(parts) < 2:
                continue
            name = parts[1]
            items.append({
                "name": name,
                "label": name,
                "active": name == default_sink,
                "icon": ICON_SPEAKER,
            })

    print(json.dumps({
        "ok": True,
        "default": default_sink,
        "items": items,
    }, ensure_ascii=False))


if __name__ == "__main__":
    main()
