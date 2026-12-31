#!/usr/bin/env python3
"""mtproto_group_reader — proof of concept: read a public group/channel
history with your own Telegram account via MTProto (Telethon).

This proves the core claim for the app's MTProto mode: with a logged-in
user session you can read a public group's history WITHOUT joining it.

Requirements:
    pip install telethon
    Get api_id + api_hash from https://my.telegram.org (App configuration).

Usage (first run — interactive login):
    export TG_API_ID=123456 TG_API_HASH=yourhash
    python3 tools/mtproto_group_reader.py LunarTuneGC

Subsequent runs reuse the saved session file (auth key) and skip login.
The session file is password-equivalent — keep it private, never commit it.

Read-only by design: this only fetches history. It never sends messages.
Keep request rates conservative to protect the account (Telegram restricts
automated use of user sessions).
"""
from __future__ import annotations

import argparse
import json
import os
import sys

try:
    from telethon import TelegramClient
    from telethon.errors import SessionPasswordNeededError
    from telethon.tl.functions.contacts import ResolveUsername
    from telethon.tl.functions.messages import GetHistory
    from telethon.tl.types import (
        InputPeerChannel, InputPeerChat, InputPeerUser,
    )
except ImportError:
    print("Install Telethon first: pip install telethon", file=sys.stderr)
    sys.exit(1)

SESSION = "mtproto_session"  # local session file; keep private


def ensure_login(client: TelegramClient, phone: str | None) -> None:
    """Log in if needed: interactive phone+code (and 2FA password) flow.
    For the app, the QR flow (auth.exportLoginToken) will be preferred —
    see the plan. This PoC uses the classic flow."""
    if client.is_connected() and client.get_me(silent=True):
        return
    print("Logging in (interactive).")
    client.start(phone=phone)
    print("Logged in. Session saved to %s" % SESSION)


def resolve_peer(client: TelegramClient, username: str):
    """Resolve a @username to an InputPeer (user / chat / channel)."""
    result = client(ResolveUsername(username))
    for entity in result.users + result.chats + result.broadcasts:
        if entity.username == username:
            if hasattr(entity, "access_hash"):
                peer_id = entity.id
                access_hash = entity.access_hash
                if hasattr(entity, "megagroup") and entity.megagroup:
                    return InputPeerChannel(entity.id, entity.access_hash)
                if hasattr(entity, "broadcast") and entity.broadcast:
                    return InputPeerChannel(entity.id, entity.access_hash)
                # basic group
                return InputPeerChat(entity.id)
            return InputPeerUser(entity.id, entity.access_hash)
    raise SystemExit(f"Could not resolve @{username}")


def read_history(client: TelegramClient, username: str, limit: int = 20) -> dict:
    peer = resolve_peer(client, username)
    msgs = client(GetHistory(peer=peer, offset_id=0, offset_date=0, limit=limit))
    out = {
        "username": username,
        "count": len(msgs.messages),
        "messages": [],
    }
    for m in msgs.messages:
        out["messages"].append({
            "id": m.id,
            "date": m.date.isoformat(),
            "text": (m.text or "")[:2000],
            "views": getattr(m, "views", None),
            "media": m.media is not None,
        })
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("username", help="group/channel username, e.g. LunarTuneGC")
    ap.add_argument("--limit", type=int, default=20)
    ap.add_argument("--phone", default=None,
                    help="phone number (international format) for first login")
    ap.add_argument("--json", dest="json_out", default=None)
    args = ap.parse_args()

    api_id = int(os.environ.get("TG_API_ID", "0"))
    api_hash = os.environ.get("TG_API_HASH", "")
    if not api_id or not api_hash:
        print("Set TG_API_ID and TG_API_HASH env vars "
              "(from my.telegram.org → App configuration).", file=sys.stderr)
        return 2

    client = TelegramClient(SESSION, api_id, api_hash)
    with client:
        try:
            ensure_login(client, args.phone)
        except SessionPasswordNeededError:
            # 2FA enabled: prompt for the password (SRP check happens
            # inside client.start via telethon's password prompt).
            pw = input("Enter 2FA password: ")
            client.sign_in(password=pw)
        result = read_history(client, args.username, args.limit)

    text = json.dumps(result, ensure_ascii=False, indent=2)
    if args.json_out:
        with open(args.json_out, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"wrote {args.json_out}: {result['count']} message(s) "
              f"from @{result['username']} (read without joining)")
    else:
        print(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
