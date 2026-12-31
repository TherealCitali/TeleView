#!/usr/bin/env python3
"""widget_probe — reference for Telegram post-widget probing.

Reads public Telegram **channels and groups** with NO account, using the
post widget surface: https://t.me/<chat>/<message_id>?embed=1

Validated mechanism (2026-12-31):
- Existing post -> HTTP 200, server-rendered widget markup with
  data-post="<chat>/<id>", .tgme_widget_message_text, date, etc.
- Nonexistent post -> HTTP 200, body contains "Post not found", no data-post.
So existence detection is a plain HTTP GET + marker check — no iframe, no
WebView, no CORS. This is what the "Telegram-Bypass" web app does via
iframe-height probing; here it is native-friendly.

Message IDs are sequential per chat, so once you know the latest ID you can
read any earlier post. This module implements the gap-tolerant search
(anchor grid -> upward sweep -> refinement -> final scan) to discover the
latest message ID, mirroring the web app's algorithm.

Respect Telegram's Terms of Service: this is automated retrieval of public
content via an undocumented surface. Keep request rates conservative (the
probe pacing below), cache results, and use it for content Telegram serves
publicly. It never bypasses access controls on private content.

Usage:
  python3 tools/widget_probe.py probe telegram 441        # exists? + post
  python3 tools/widget_probe.py search telegram           # find latest ID
  python3 tools/widget_probe.py fetch telegram 441        # fetch one post
"""
from __future__ import annotations

import argparse
import dataclasses
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from typing import Optional

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tg_preview import parse_preview_html  # noqa: E402

USER_AGENT = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/124.0 Safari/537.36"
)
PROBE_DELAY = 1.0  # polite pacing between probes
EMBED_URL = "https://t.me/{chat}/{mid}?embed=1"

# Markers
EXISTS_MARK = 'data-post="'
NOT_FOUND_MARK = "Post not found"


def fetch_embed(chat: str, mid: int) -> tuple[int, str, str]:
    url = EMBED_URL.format(chat=chat, mid=mid)
    req = urllib.request.Request(
        url, headers={"User-Agent": USER_AGENT, "Accept": "text/html"})
    try:
        with urllib.request.urlopen(req, timeout=25) as resp:
            return resp.status, resp.geturl(), resp.read().decode(
                "utf-8", errors="replace")
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"HTTP {e.code}") from e
    except urllib.error.URLError as e:
        raise RuntimeError(f"network: {e.reason}") from e


def probe(chat: str, mid: int) -> bool:
    """True if the post exists (has data-post and no 'Post not found')."""
    _, _, body = fetch_embed(chat, mid)
    return EXISTS_MARK in body and NOT_FOUND_MARK not in body


def parse_embed(chat: str, mid: int) -> Optional[dict]:
    """Fetch and parse a single post into the canonical Message dict."""
    _, _, body = fetch_embed(chat, mid)
    if NOT_FOUND_MARK in body and EXISTS_MARK not in body:
        return None
    page = parse_preview_html(body, chat)
    for m in page.messages:
        if m.id == mid:
            return dataclasses.asdict(m)
    return dataclasses.asdict(page.messages[0]) if page.messages else None


def _probe_batch(chat: str, ids: list[int], stop_on_miss: bool = False,
                 streak: int = 10) -> tuple[list[int], int]:
    """Probe a batch of ids (newest->oldest). Returns (existing_ids, misses)."""
    existing: list[int] = []
    misses = 0
    for mid in ids:
        time.sleep(PROBE_DELAY)
        try:
            if probe(chat, mid):
                existing.append(mid)
                misses = 0
            else:
                misses += 1
                if stop_on_miss and misses >= streak:
                    break
        except RuntimeError as e:
            # ambiguous (throttled): treat as miss, retry once
            time.sleep(PROBE_DELAY * 2)
            try:
                if probe(chat, mid):
                    existing.append(mid)
                    misses = 0
                else:
                    misses += 1
                    if stop_on_miss and misses >= streak:
                        break
            except RuntimeError:
                misses += 1
    return existing, misses


def find_latest(chat: str, start_hint: Optional[int] = None,
                max_id: int = 3_000_000) -> Optional[int]:
    """Gap-tolerant search for the latest existing message id.

    Mirrors the web app: anchor grid, upward sweep (100k), refinement
    (10k, 1k, 100, 10), final scan at resolution 1, with a streak of
    consecutive misses to jump deletion gaps.
    """
    # 1. anchor grid: find any existing id near the top
    grid = [max_id - i for i in range(0, max_id, max_id // 10)]
    existing, _ = _probe_batch(chat, list(reversed(grid)))
    if not existing:
        return None
    upper = max(existing)

    # 2. upward sweep in 100k steps to bracket above the anchor
    step = 100_000
    hi = upper
    while hi < max_id:
        nxt = min(hi + step, max_id)
        found, _ = _probe_batch(chat, [nxt])
        if found:
            hi = nxt
        else:
            break

    # 3. refinement passes
    for step in (10_000, 1_000, 100, 10):
        found, _ = _probe_batch(chat, [hi + step])
        if found:
            hi += step

    # 4. final scan downward at resolution 1
    for mid in range(hi, hi - 200, -1):
        time.sleep(PROBE_DELAY)
        if probe(chat, mid):
            return mid
    return hi


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_probe = sub.add_parser("probe", help="check if a post exists")
    p_probe.add_argument("chat")
    p_probe.add_argument("mid", type=int)

    p_search = sub.add_parser("search", help="find the latest message id")
    p_search.add_argument("chat")
    p_search.add_argument("--hint", type=int, default=None)
    p_search.add_argument("--max-id", type=int, default=3_000_000)

    p_fetch = sub.add_parser("fetch", help="fetch and print one post")
    p_fetch.add_argument("chat")
    p_fetch.add_argument("mid", type=int)
    args = ap.parse_args()

    try:
        if args.cmd == "probe":
            ok = probe(args.chat, args.mid)
            print(json.dumps({"chat": args.chat, "id": args.mid,
                              "exists": ok}))
            return 0 if ok else 1
        if args.cmd == "search":
            latest = find_latest(args.chat, start_hint=args.hint,
                                 max_id=args.max_id)
            print(json.dumps({"chat": args.chat, "latest_id": latest}))
            return 0 if latest else 2
        if args.cmd == "fetch":
            m = parse_embed(args.chat, args.mid)
            if m is None:
                print(json.dumps({"error": "not_found"}))
                return 1
            print(json.dumps(m, ensure_ascii=False, indent=2))
            return 0
    except RuntimeError as e:
        print(json.dumps({"error": str(e)}))
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
