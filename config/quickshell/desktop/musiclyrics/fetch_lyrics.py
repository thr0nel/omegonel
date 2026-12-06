#!/usr/bin/env python3
"""Текст текущего трека для оверлея Quickshell.

Использование:
    fetch_lyrics.py "ARTIST" "TITLE" [DURATION_SECONDS]

Печатает один JSON-объект:
    {"status":"ok","source":"lrclib","synced":true,"instrumental":false,
     "lines":[[12.34,"строка"], ...],"plainLines":["строка", ...]}
    {"status":"notfound"}
    {"status":"error","message":"..."}

Источник — LRCLIB (https://lrclib.net): бесплатный API с LRC-текстами,
синхронизированными по времени. Результаты кэшируются в
~/.cache/qs-music-lyrics, чтобы при повторном включении трека не ждать сеть.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import sys
import time
import unicodedata
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

API = "https://lrclib.net/api"
USER_AGENT = "qs-music-lyrics/1.0 (Quickshell lyrics overlay)"
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "qs-music-lyrics"

# [mm:ss.xx] — обычная метка времени LRC.
TS_RE = re.compile(r"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]")
# <mm:ss.xx> — метки отдельных слов в расширенном LRC.
WORD_RE = re.compile(r"<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>")


def norm(value: str) -> str:
    value = unicodedata.normalize("NFKD", value or "").casefold()
    return re.sub(r"\s+", " ", value).strip()


def request_json(url: str, deadline: float):
    """GET JSON с общим дедлайном на весь поиск."""
    timeout = max(1.0, min(8.0, deadline - time.monotonic()))
    try:
        req = Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
        with urlopen(req, timeout=timeout) as response:
            return json.loads(response.read().decode("utf-8", "replace"))
    except (HTTPError, OSError, ValueError):
        return None


def timestamp_seconds(match: re.Match) -> float:
    minutes = int(match.group(1))
    seconds = int(match.group(2))
    fraction = match.group(3) or "0"
    return minutes * 60 + seconds + int(fraction) / (10 ** len(fraction))


def parse_lrc(text: str) -> list[list]:
    """LRC -> [[секунды, строка], ...] по возрастанию времени."""
    entries = []
    for raw in text.splitlines():
        stamps = list(TS_RE.finditer(raw))
        if not stamps:
            continue
        line = WORD_RE.sub("", TS_RE.sub("", raw)).strip()
        if not line:
            continue
        for match in stamps:
            entries.append([timestamp_seconds(match), line])

    entries.sort(key=lambda item: item[0])
    result = []
    seen = set()
    for seconds, line in entries:
        key = (round(seconds, 2), line)
        if key in seen:
            continue
        seen.add(key)
        result.append([round(seconds, 2), line])
    return result


def split_plain(text: str) -> list[str]:
    """Обычный текст -> короткие строки, удобные для плашки."""
    chunks = []
    for raw in (text or "").splitlines():
        line = re.sub(r"[ \t]+", " ", raw).strip()
        if not line:
            continue
        if len(line) <= 96:
            chunks.append(line)
            continue
        current = ""
        for word in line.split():
            if not current:
                current = word
            elif len(current) + 1 + len(word) <= 96:
                current += " " + word
            else:
                chunks.append(current)
                current = word
        if current:
            chunks.append(current)
    return chunks


def score(item: dict, artist: str, title: str, duration: float) -> float:
    item_title = norm(item.get("trackName") or item.get("name") or "")
    wanted_title = norm(title)
    if not item_title or not wanted_title:
        return -1000
    if item_title == wanted_title:
        value = 50.0
    elif wanted_title in item_title or item_title in wanted_title:
        value = 25.0
    else:
        return -1000

    item_artist = norm(item.get("artistName") or "")
    wanted_artist = norm(artist)
    if wanted_artist and item_artist:
        if item_artist == wanted_artist:
            value += 30
        elif wanted_artist in item_artist or item_artist in wanted_artist:
            value += 18
        else:
            parts = [p.strip() for p in re.split(r"[,&/]|feat\.?|ft\.?", wanted_artist) if p.strip()]
            if any(part in item_artist for part in parts):
                value += 10

    item_duration = item.get("duration")
    if duration and item_duration:
        diff = abs(float(item_duration) - duration)
        if diff <= 2:
            value += 35
        elif diff <= 6:
            value += 22
        elif diff <= 12:
            value += 10
        elif diff <= 25:
            value += 0
        else:
            value -= 25

    if item.get("syncedLyrics"):
        value += 12
    elif item.get("plainLyrics"):
        value += 4
    return value


def pick(results, artist: str, title: str, duration: float):
    best = None
    best_score = 0.0
    for item in results or []:
        if not isinstance(item, dict):
            continue
        value = score(item, artist, title, duration)
        if value > best_score:
            best, best_score = item, value
    return best if best_score >= 70 else None


def build(item: dict, source: str) -> dict:
    synced_text = item.get("syncedLyrics") or ""
    plain_text = item.get("plainLyrics") or ""
    lines = parse_lrc(synced_text)
    plain_lines = split_plain(plain_text)

    if item.get("instrumental"):
        return {
            "status": "ok",
            "source": source,
            "synced": False,
            "instrumental": True,
            "lines": [],
            "plainLines": [],
            "artist": item.get("artistName") or "",
            "title": item.get("trackName") or "",
        }
    if lines:
        return {
            "status": "ok",
            "source": source,
            "synced": True,
            "instrumental": False,
            "lines": lines,
            "plainLines": plain_lines,
            "artist": item.get("artistName") or "",
            "title": item.get("trackName") or "",
        }
    if plain_lines:
        return {
            "status": "ok",
            "source": source,
            "synced": False,
            "instrumental": False,
            "lines": [],
            "plainLines": plain_lines,
            "artist": item.get("artistName") or "",
            "title": item.get("trackName") or "",
        }
    return {"status": "notfound"}


def lookup(artist: str, title: str, duration: float) -> dict:
    deadline = time.monotonic() + 15.0

    # 1. Точное совпадение: быстрый и самый надёжный путь.
    if artist:
        params = {"artist_name": artist, "track_name": title}
        if duration:
            params["duration"] = int(round(duration))
        item = request_json(f"{API}/get?" + urlencode(params), deadline)
        if isinstance(item, dict) and item.get("id"):
            if item.get("syncedLyrics") or item.get("plainLyrics") or item.get("instrumental"):
                return build(item, "lrclib")

    primary_artist = re.split(r"[,&/]|feat\.?|ft\.?", artist or "")[0].strip()
    searches = [
        {"artist_name": artist, "track_name": title},
        {"q": f"{artist} {title}".strip()},
    ]
    if primary_artist and norm(primary_artist) != norm(artist):
        searches.append({"artist_name": primary_artist, "track_name": title})

    for params in searches:
        if time.monotonic() > deadline:
            break
        results = request_json(f"{API}/search?" + urlencode(params), deadline)
        if isinstance(results, list):
            best = pick(results, artist, title, duration)
            if best:
                return build(best, "lrclib")

    # 3. Последняя попытка — только по названию (каверы, переименования).
    if time.monotonic() < deadline:
        results = request_json(f"{API}/search?" + urlencode({"q": title}), deadline)
        if isinstance(results, list):
            best = pick(results, artist, title, duration)
            if best:
                return build(best, "lrclib")

    return {"status": "notfound"}


def cache_path(artist: str, title: str, duration: float) -> Path:
    raw = f"{norm(artist)}|{norm(title)}|{int(round(duration or 0))}"
    digest = hashlib.sha1(raw.encode("utf-8")).hexdigest()
    return CACHE_DIR / f"{digest}.json"


def main() -> int:
    args = sys.argv[1:]
    if len(args) < 2:
        print(json.dumps({"status": "error", "message": "usage: fetch_lyrics.py ARTIST TITLE [DURATION]"}, ensure_ascii=False))
        return 1

    artist = args[0].strip()
    title = args[1].strip()
    try:
        duration = float(args[2]) if len(args) > 2 else 0.0
    except ValueError:
        duration = 0.0

    if not title or title.lower() in {"unknown", "unknown title"}:
        print(json.dumps({"status": "notfound"}, ensure_ascii=False))
        return 0

    cached = cache_path(artist, title, duration)
    if cached.exists():
        try:
            data = json.loads(cached.read_text(encoding="utf-8"))
            print(json.dumps(data, ensure_ascii=False))
            return 0
        except (OSError, ValueError):
            pass

    try:
        result = lookup(artist, title, duration)
    except Exception as error:  # никакой сбой сети не должен ронять оверлей
        print(json.dumps({"status": "error", "message": str(error)}, ensure_ascii=False))
        return 0

    if result.get("status") == "ok":
        try:
            CACHE_DIR.mkdir(parents=True, exist_ok=True)
            tmp = cached.with_suffix(".tmp")
            tmp.write_text(json.dumps(result, ensure_ascii=False), encoding="utf-8")
            tmp.replace(cached)
        except OSError:
            pass

    print(json.dumps(result, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
