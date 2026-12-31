#!/usr/bin/env python3
"""bot_archive — self-hosted Telegram bot that archives a group's messages
to a local database so you can keep tracking it after your account is gone.

How it works
------------
1. You (still an admin of the group) add this bot to LunarTuneGC.
2. The bot polls Telegram for updates and stores every message it sees in
   a local SQLite database — on your own machine, not in Telegram.
3. The bot keeps working after your personal account is deleted, because
   the bot is its own entity. It only needs the account that owns it
   (the "keeper" account) to stay alive.

The bot is dedicated to this purpose, so by default it archives every chat
it is a member of. Set TRACK_CHATS to restrict to specific chat ids.

Usage
-----
    export BOT_TOKEN=123456:ABC...        # from BotFather (keeper account)
    python3 tools/bot_archive.py          # poll + serve HTTP on :8765

Endpoints (for the app / local viewer)
--------------------------------------
    GET /health
    GET /api/chats                        -> tracked chats, newest first
    GET /api/chats/<chat_id>/messages?before=<id>&limit=20
    GET /api/chats/<chat_id>/message?id=<id>

Notes / caveats
---------------
- The bot sees messages only from the moment it is added — nothing before.
- If the group enables "privacy mode", the bot only sees messages
  addressed to it; keep privacy mode off for full archiving.
- The bot's keeper account must stay active (Telegram inactivity deletion).
- The group's current owner can still remove the bot; make it an admin so
  only the owner can evict it.

This is a read-only archive: it never sends messages to the group.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sqlite3
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TELEGRAM_API = "https://api.telegram.org/bot{token}/{method}"
DEFAULT_PORT = 8765
POLL_TIMEOUT = 25  # long-poll seconds

MEDIA_KEYS = ("photo", "video", "document", "audio", "voice", "sticker",
              "video_note", "animation", "poll", "dice")


# ---------------------------------------------------------------------------
# Storage
# ---------------------------------------------------------------------------

class ArchiveDB:
    """SQLite-backed archive of bot-received messages."""

    def __init__(self, path: str):
        self._lock = threading.Lock()
        self.conn = sqlite3.connect(path, check_same_thread=False)
        self.conn.row_factory = sqlite3.Row
        self._init_schema()

    def _init_schema(self):
        self.conn.executescript("""
            CREATE TABLE IF NOT EXISTS messages (
                chat_id       INTEGER NOT NULL,
                message_id    INTEGER NOT NULL,
                date_utc      INTEGER NOT NULL,
                chat_title    TEXT,
                sender_id     INTEGER,
                sender_name   TEXT,
                text          TEXT,
                media_type    TEXT,
                raw_json      TEXT,
                PRIMARY KEY (chat_id, message_id)
            );
            CREATE INDEX IF NOT EXISTS idx_messages_chat_date
                ON messages (chat_id, date_utc DESC, message_id DESC);
            CREATE TABLE IF NOT EXISTS chats (
                chat_id INTEGER PRIMARY KEY, title TEXT, last_seen INTEGER
            );
            CREATE TABLE IF NOT EXISTS meta (
                key TEXT PRIMARY KEY, value TEXT
            );
        """)
        self.conn.commit()

    # ---- writes ----
    def add_update(self, update: dict) -> int:
        """Extract and store any message-bearing update. Returns number stored."""
        with self._lock:
            return self._add_update(update)

    def _add_update(self, update: dict) -> int:
        stored = 0
        for kind in ("message", "edited_message", "channel_post",
                     "edited_channel_post"):
            msg = update.get(kind)
            if not isinstance(msg, dict):
                continue
            row = self._extract_message(msg)
            if row is None:
                continue
            self.conn.execute(
                "INSERT OR IGNORE INTO messages VALUES (?,?,?,?,?,?,?,?,?)",
                row,
            )
            stored += 1
        # remember the chat title for chats we have seen
        for kind in ("message", "channel_post", "my_chat_member"):
            msg = update.get(kind)
            if isinstance(msg, dict):
                chat = msg.get("chat") or {}
                cid, title = chat.get("id"), chat.get("title")
                if cid is not None and title:
                    self.conn.execute(
                        "INSERT OR REPLACE INTO chats (chat_id, title, last_seen) "
                        "VALUES (?,?,?)", (cid, title, int(time.time())))
        self.conn.commit()
        return stored

    def _extract_message(self, msg: dict):
        chat = msg.get("chat") or {}
        cid = chat.get("id")
        mid = msg.get("message_id")
        if cid is None or mid is None:
            return None
        date = msg.get("date") or 0
        sender = msg.get("from") or {}
        sender_name = None
        if sender:
            parts = [sender.get(k) for k in
                     ("first_name", "last_name", "username") if sender.get(k)]
            sender_name = " ".join(parts) or None
        text = msg.get("text") or msg.get("caption") or None
        media_type = next((k for k in MEDIA_KEYS if msg.get(k)), None)
        return (
            cid, mid, date, chat.get("title"),
            sender.get("id"), sender_name, text, media_type,
            json.dumps(msg, ensure_ascii=False),
        )

    def set_offset(self, offset: int):
        with self._lock:
            self.conn.execute("INSERT OR REPLACE INTO meta VALUES ('offset', ?)",
                              (str(offset),))
            self.conn.commit()

    def get_offset(self) -> int:
        with self._lock:
            row = self.conn.execute(
                "SELECT value FROM meta WHERE key='offset'").fetchone()
            return int(row["value"]) if row else 0

    # ---- reads ----
    def list_chats(self) -> list[dict]:
        with self._lock:
            return self._list_chats()

    def _list_chats(self) -> list[dict]:
        rows = self.conn.execute(
            "SELECT c.chat_id, c.title, "
            "  (SELECT COUNT(*) FROM messages m WHERE m.chat_id=c.chat_id) AS count, "
            "  (SELECT MAX(message_id) FROM messages m WHERE m.chat_id=c.chat_id) "
            "    AS last_message_id "
            "FROM chats c ORDER BY c.chat_id").fetchall()
        return [dict(r) for r in rows]

    def list_messages(self, chat_id: int, before: int | None = None,
                      limit: int = 20) -> tuple[list[dict], int | None]:
        """Newest-first page. Returns (messages, next_before)."""
        with self._lock:
            return self._list_messages(chat_id, before, limit)

    def _list_messages(self, chat_id: int, before: int | None,
                      limit: int) -> tuple[list[dict], int | None]:
        if before is None:
            rows = self.conn.execute(
                "SELECT * FROM messages WHERE chat_id=? "
                "ORDER BY message_id DESC LIMIT ?", (chat_id, limit)).fetchall()
        else:
            rows = self.conn.execute(
                "SELECT * FROM messages WHERE chat_id=? AND message_id < ? "
                "ORDER BY message_id DESC LIMIT ?", (chat_id, before, limit)).fetchall()
        msgs = [self._row_to_dict(r) for r in rows]
        next_before = min((m["message_id"] for m in msgs), default=None)
        has_more = self._has_more(chat_id, next_before)
        return msgs, (next_before if has_more else None)

    def _has_more(self, chat_id: int, before: int | None) -> bool:
        if before is None:
            return False
        row = self.conn.execute(
            "SELECT 1 FROM messages WHERE chat_id=? AND message_id < ? LIMIT 1",
            (chat_id, before)).fetchone()
        return row is not None

    def get_message(self, chat_id: int, message_id: int) -> dict | None:
        with self._lock:
            row = self.conn.execute(
                "SELECT * FROM messages WHERE chat_id=? AND message_id=?",
                (chat_id, message_id)).fetchone()
            return self._row_to_dict(row) if row else None

    @staticmethod
    def _row_to_dict(row: sqlite3.Row) -> dict:
        d = dict(row)
        d["date_iso"] = (datetime.fromtimestamp(d["date_utc"], tz=timezone.utc)
                         .isoformat()) if d["date_utc"] else None
        d.pop("raw_json", None)
        return d


# ---------------------------------------------------------------------------
# Telegram polling
# ---------------------------------------------------------------------------

class BotPoller:
    def __init__(self, token: str, db: ArchiveDB, track_chats: set[int] | None,
                 log=print):
        self.token = token
        self.db = db
        self.track = track_chats
        self.log = log
        self._stop = threading.Event()

    def _call(self, method: str, params: dict) -> dict:
        url = TELEGRAM_API.format(token=self.token, method=method)
        data = urllib.parse.urlencode(params).encode()
        req = urllib.request.Request(url, data=data, method="POST",
                                     headers={"Content-Type":
                                              "application/x-www-form-urlencoded"})
        with urllib.request.urlopen(req, timeout=POLL_TIMEOUT + 10) as resp:
            return json.loads(resp.read().decode())

    def poll_once(self) -> int:
        """One getUpdates call; stores matching updates. Returns count stored."""
        offset = self.db.get_offset()
        result = self._call("getUpdates", {
            "offset": offset,
            "timeout": POLL_TIMEOUT,
            "allowed_updates": json.dumps(
                ["message", "edited_message", "channel_post",
                 "edited_channel_post", "my_chat_member"]),
        })
        if not result.get("ok"):
            self.log(f"[poll] getUpdates failed: {result}")
            return 0
        stored_total = 0
        for upd in result.get("result", []):
            # filter by tracked chats if configured
            if self.track is not None:
                chat = (upd.get("message") or upd.get("channel_post")
                        or {}).get("chat") or {}
                if chat.get("id") not in self.track:
                    self.db.set_offset(upd["update_id"] + 1)
                    continue
            stored_total += self.db.add_update(upd)
            self.db.set_offset(upd["update_id"] + 1)
        return stored_total

    def run(self):
        self.log("[poll] archive bot started; long-polling Telegram...")
        while not self._stop.is_set():
            try:
                n = self.poll_once()
                if n:
                    self.log(f"[poll] archived {n} message(s)")
            except urllib.error.HTTPError as e:
                self.log(f"[poll] HTTP {e.code}: {e.reason} — backing off")
                time.sleep(5)
            except Exception as e:  # noqa: BLE001 — keep the loop alive
                self.log(f"[poll] error: {e} — backing off")
                time.sleep(5)

    def stop(self):
        self._stop.set()


# ---------------------------------------------------------------------------
# HTTP API for the app / local viewer
# ---------------------------------------------------------------------------

def make_handler(db: ArchiveDB):
    class Handler(BaseHTTPRequestHandler):
        def _json(self, obj, status=200):
            body = json.dumps(obj, ensure_ascii=False).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):  # noqa: N802
            parsed = urllib.parse.urlparse(self.path)
            parts = [p for p in parsed.path.split("/") if p]
            try:
                if parts == ["health"]:
                    return self._json({"ok": True})
                if parts == ["api", "chats"]:
                    return self._json({"chats": db.list_chats()})
                if len(parts) == 4 and parts[:2] == ["api", "chats"] \
                        and parts[3] == "messages":
                    cid = int(parts[2])
                    q = urllib.parse.parse_qs(parsed.query)
                    before = int(q["before"][0]) if q.get("before") else None
                    limit = int(q.get("limit", ["20"])[0])
                    msgs, nb = db.list_messages(cid, before=before, limit=limit)
                    return self._json({"messages": msgs,
                                       "next_before": nb,
                                       "has_more": nb is not None})
                if len(parts) == 4 and parts[:2] == ["api", "chats"] \
                        and parts[3] == "message":
                    cid = int(parts[2])
                    q = urllib.parse.parse_qs(parsed.query)
                    mid = int(q["id"][0])
                    m = db.get_message(cid, mid)
                    if m is None:
                        return self._json({"error": "not_found"}, 404)
                    return self._json({"message": m})
            except (ValueError, KeyError):
                return self._json({"error": "bad_request"}, 400)
            return self._json({"error": "not_found"}, 404)

        def log_message(self, fmt, *args):  # quieter logs
            pass

    return Handler


def serve(db: ArchiveDB, port: int):
    server = ThreadingHTTPServer(("0.0.0.0", port), make_handler(db))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--token", default=os.environ.get("BOT_TOKEN", ""),
                    help="bot token from BotFather (or BOT_TOKEN env)")
    ap.add_argument("--db", default=os.environ.get("BOT_ARCHIVE_DB",
                                                   "bot_archive.db"))
    ap.add_argument("--port", type=int, default=int(os.environ.get(
        "BOT_ARCHIVE_PORT", DEFAULT_PORT)))
    ap.add_argument("--track", default=os.environ.get("TRACK_CHATS", ""),
                    help="comma-separated chat ids to track (default: all)")
    ap.add_argument("--no-poll", action="store_true",
                    help="serve HTTP only (for testing / read-only view)")
    args = ap.parse_args()

    if not args.token:
        print("Set BOT_TOKEN (from BotFather) or pass --token.", file=__import__("sys").stderr)
        return 2

    track = None
    if args.track:
        track = {int(x) for x in args.track.split(",") if x.strip()}

    db = ArchiveDB(args.db)
    print(f"[archive] database: {args.db}")
    server = serve(db, args.port)
    print(f"[archive] HTTP API on http://0.0.0.0:{args.port} "
          f"(/api/chats, /api/chats/<id>/messages)")

    if args.no_poll:
        print("[archive] --no-poll: serving only, not polling Telegram.")
        try:
            while True:
                time.sleep(3600)
        except KeyboardInterrupt:
            pass
        return 0

    poller = BotPoller(args.token, db, track)
    try:
        poller.run()
    except KeyboardInterrupt:
        poller.stop()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
