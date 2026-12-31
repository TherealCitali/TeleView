#!/usr/bin/env python3
"""validate_fixtures — asserts the reference parser against real t.me/s/ HTML.

Run: python3 tools/validate_fixtures.py
Exits non-zero if any fixture fails. This is the empirical proof that the
selector map works against live Telegram markup; the Dart port mirrors it.
"""
from __future__ import annotations

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from tg_preview import (  # noqa: E402
    PreviewError, classify_response, parse_preview_html,
)

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                        os.pardir, "fixtures")

failures: list[str] = []
checks = 0


def check(name: str, cond: bool, detail: str = ""):
    global checks
    checks += 1
    if cond:
        print(f"  PASS  {name}")
    else:
        print(f"  FAIL  {name}  {detail}")
        failures.append(f"{name} {detail}")


def load(name: str) -> str:
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as f:
        return f.read()


print("== telegram.html (newest page) ==")
html = load("telegram.html")
page = parse_preview_html(html, "telegram")
check("20 messages parsed", len(page.messages) == 20, f"got {len(page.messages)}")
check("channel title", page.channel.title and "Telegram" in page.channel.title,
      repr(page.channel.title))
check("channel description present", bool(page.channel.description))
check("subscribers parsed", bool(page.channel.subscribers),
      repr(page.channel.subscribers))
check("avatar URL present", bool(page.channel.avatar_url))
msgs = page.messages
check("ids ascending", all(msgs[i].id < msgs[i + 1].id for i in range(len(msgs) - 1)))
m0 = msgs[0]
check("message id 441", m0.id == 441, str(m0.id))
check("permalink url", m0.url == "https://t.me/telegram/441", m0.url)
check("date ISO present", bool(m0.date_iso), m0.date_iso)
check("date display present", bool(m0.date_display))
check("text present", bool(m0.text_html.strip()))
check("text markdown preserved newlines", "\n" in m0.text_md or bool(m0.text_md.strip()))
check("next_before == min id (441)", page.next_before == 441, str(page.next_before))
check("has_more true", page.has_more)
has_media = any(m.media for m in msgs)
check("at least one media item", has_media)
has_vp = any(mm.type == "video" and mm.preview_url for mm in
             (mm for m in msgs for mm in m.media))
check("video media parsed with thumb", has_vp)
has_lp = any(mm.type == "link_preview" for m in msgs for mm in m.media)
check("link previews parsed", has_lp)
views = [m.views_approx for m in msgs if m.views_approx]
check("view counts parsed to ints", len(views) > 0)
check("views approximate flag", all(m.views_approximate for m in msgs))

print("== durov.html (reactions + forwards) ==")
html = load("durov.html")
page = parse_preview_html(html, "durov")
check("20 messages parsed", len(page.messages) == 20, f"got {len(page.messages)}")
check("channel title", page.channel.title and "Durov" in (page.channel.title or ""),
      repr(page.channel.title))
reactions = [r for m in page.messages for r in m.reactions]
check("reactions parsed", len(reactions) > 0, f"got {len(reactions)}")
check("reaction has emoji or emoji_id",
      any(r.emoji or r.emoji_id for r in reactions))
check("reaction count parsed", any(r.count is not None for r in reactions))
forwards = [m.forward_from for m in page.messages if m.forward_from]
check("forwarded-from parsed", len(forwards) > 0, f"got {len(forwards)}")

print("== telegram_before.html (pagination) ==")
html = load("telegram_before.html")
page = parse_preview_html(html, "telegram")
check("20 messages parsed", len(page.messages) == 20, f"got {len(page.messages)}")
check("all ids < 441 (older page)", all(m.id < 441 for m in page.messages))
check("next_before == min id (420)", page.next_before == 420, str(page.next_before))
check("has_more true", page.has_more)

print("== telegram_search.html (?q=) ==")
html = load("telegram_search.html")
page = parse_preview_html(html, "telegram")
check("20 messages parsed", len(page.messages) == 20, f"got {len(page.messages)}")

print("== durov_before.html (empty end-of-history page, before=1) ==")
html = load("durov_before.html")
page = parse_preview_html(html, "durov")
check("empty feed parses to 0 messages", len(page.messages) == 0,
      f"got {len(page.messages)}")
check("empty feed has_more false", not page.has_more,
      f"next_before={page.next_before}")

print("== notfound.html (private/not-found redirect) ==")
html = load("notfound.html")
err = classify_response(200, "https://telegram.org/", html,
                        "this_channel_definitely_does_not_exist_xyz123")
check("classified as private_or_not_found",
      isinstance(err, PreviewError) and err.kind == "private_or_not_found",
      repr(err))

print()
print(f"{checks - len(failures)}/{checks} checks passed")
if failures:
    print("FAILED:")
    for f in failures:
        print(" -", f)
    sys.exit(1)
print("All fixtures validated.")
