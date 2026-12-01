#!/usr/bin/env python3
"""Данные для Quickshell-попапа управления сетью (networkpopup).

Печатает один JSON-объект для NetworkPopup.qml:
    {"ok": bool, "wifi": bool, "wifi_enabled": bool,
     "status": "...", "items": [ {action,label,sub,icon,kind,...}, ... ]}

Список строится из nmcli. Машина может быть и на кабеле, и на Wi-Fi:
кабель показывается приоритетно, но Wi-Fi-сети всё равно попадают в меню.
"""
from __future__ import annotations

import json
import shutil
import subprocess

ICON_ETH = "\U000F0200"       # nf-md-ethernet
ICON_WIFI = "\U000F0928"      # nf-md-wifi
ICON_WIFI_OFF = "\U000F092B"  # nf-md-wifi_off
ICON_LOCK = "\U000F033E"      # nf-md-lock
ICON_GEAR = "\U000F0493"      # nf-md-cog


def nmcli(args: list[str], timeout: int = 4) -> str:
    try:
        proc = subprocess.run(
            ["nmcli", *args],
            capture_output=True,
            text=True,
            timeout=timeout,
        )
        return proc.stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def split_escaped(line: str) -> list[str]:
    """Разбить terse-строку nmcli по ':' с учётом экранирования '\\:'."""
    parts: list[str] = []
    current: list[str] = []
    i = 0
    while i < len(line):
        char = line[i]
        if char == "\\" and i + 1 < len(line):
            current.append(line[i + 1])
            i += 2
            continue
        if char == ":":
            parts.append("".join(current))
            current = []
            i += 1
            continue
        current.append(char)
        i += 1
    parts.append("".join(current))
    return parts


def terse(args: list[str]) -> list[list[str]]:
    output = nmcli(["-t", *args])
    rows: list[list[str]] = []
    for line in output.splitlines():
        if line:
            rows.append(split_escaped(line))
    return rows


def main() -> None:
    if not shutil.which("nmcli"):
        print(json.dumps({
            "ok": False,
            "wifi": False,
            "wifi_enabled": False,
            "status": "NetworkManager не установлен",
            "items": [{
                "action": "settings",
                "label": "Открыть настройки сети",
                "sub": "",
                "icon": ICON_GEAR,
                "kind": "settings",
            }],
        }, ensure_ascii=False))
        return

    devices = terse(["-f", "DEVICE,TYPE,STATE,CONNECTION", "device", "status"])
    active = terse(["-f", "NAME,TYPE,DEVICE", "connection", "show", "--active"])
    wifi_radio = nmcli(["radio", "wifi"]).strip()
    saved = {row[0] for row in terse(["-f", "NAME", "connection", "show"]) if row}

    has_wifi = any(len(row) >= 4 and row[1] == "wifi" for row in devices)
    wifi_enabled = wifi_radio == "enabled"

    eth_conn = next(
        (row for row in devices
         if len(row) >= 4 and row[1] == "ethernet" and row[2].startswith("connected")),
        None,
    )
    wifi_conn = next(
        (row for row in devices
         if len(row) >= 4 and row[1] == "wifi" and row[2].startswith("connected")),
        None,
    )

    if eth_conn:
        status = f"● {eth_conn[0]} — {eth_conn[3]}"
    elif wifi_conn:
        status = f"● {wifi_conn[0]} — {wifi_conn[3]}"
    else:
        status = "○ Нет активного подключения"

    items: list[dict] = []

    for name, kind, dev in active:
        if kind == "loopback":
            continue
        icon = ICON_ETH if kind == "ethernet" else (
            ICON_WIFI if kind == "wifi" else ICON_WIFI_OFF
        )
        items.append({
            "action": f"disconnect:{dev}",
            "label": f"Отключить: {name}",
            "sub": dev,
            "icon": icon,
            "kind": "connection",
        })

    if has_wifi:
        items.append({
            "action": "radio:off" if wifi_enabled else "radio:on",
            "label": "Выключить Wi-Fi" if wifi_enabled else "Включить Wi-Fi",
            "sub": "",
            "icon": ICON_WIFI if wifi_enabled else ICON_WIFI_OFF,
            "kind": "toggle",
        })

    if has_wifi and wifi_enabled:
        seen: set[str] = set()
        for row in terse(["-f", "IN-USE,SSID,SIGNAL,SECURITY", "device", "wifi", "list",
                          "--rescan", "no"]):
            if len(row) < 4:
                continue
            in_use, ssid, signal, security = row[0], row[1], row[2], row[3]
            if not ssid or ssid in seen:
                continue
            seen.add(ssid)
            secured = bool(security) and security not in ("--", "")
            sub = f"{signal}%"
            if secured:
                sub += " " + ICON_LOCK
            items.append({
                "action": f"connect:{ssid}",
                "label": ssid,
                "sub": sub,
                "icon": ICON_WIFI,
                "kind": "wifi",
                "secured": secured,
                "saved": ssid in saved,
                "in_use": in_use == "*",
            })
        items.append({
            "action": "hidden",
            "label": "Скрытая сеть…",
            "sub": "",
            "icon": ICON_WIFI_OFF,
            "kind": "hidden",
        })

    items.append({
        "action": "settings",
        "label": "Настройки сети",
        "sub": "",
        "icon": ICON_GEAR,
        "kind": "settings",
    })

    print(json.dumps({
        "ok": True,
        "wifi": has_wifi,
        "wifi_enabled": wifi_enabled,
        "status": status,
        "items": items,
    }, ensure_ascii=False))


if __name__ == "__main__":
    main()
