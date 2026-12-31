# TG Viewer — account-free public Telegram channel viewer

An Android app (Flutter) that browses **public Telegram channels with no
Telegram account, no phone number, and no API key**. It reads Telegram's
logged-out public preview (`https://t.me/s/<username>`) — the same content a
browser shows when you open a channel link without Telegram — and presents it
as a clean-room, Telegram-style feed (posts, media, reactions, search,
pagination, offline cache).

An **MTProto mode** (your own Telegram account, `api_id`/`api_hash` + session)
adds public **groups** like `@LunarTuneGC` (read without joining), exact view
counts, comments, and preview-disabled channels. It is opt-in, read-only, and
never joins or messages anything. The account-free `t.me/s/` source remains
the default for public channels.

> **Scope:** public broadcast channels only, account-free. Public groups,
> private channels/groups, bots, and user profiles have no anonymous feed —
> there is no legitimate way to read them without an account.

## Status

**M0 (foundation) is done and validated** against real live Telegram markup:

- `tools/tg_preview.py` — reference parser (stdlib-only Python). **33/33**
  checks pass against captured `t.me/s/` HTML (`tools/validate_fixtures.py`).
- `lib/` — the Dart port (models, URL normalizer, parser, `ChatSource`
  interface, `WebPreviewSource`, typed errors), mirroring the validated
  logic for direct use in the Flutter app.
- `tools/validate_url_normalizer.py` — **18/18** input-form checks.
- `tools/mtproto_group_reader.py` — runnable PoC: reads a public group's
  history with your own MTProto session (Telethon), proving groups like
  `@LunarTuneGC` are viewable without joining.
- `tools/bot_archive.py` — self-hosted archive bot: a tracking bot added to
  the group stores every message locally (SQLite) and serves a local HTTP
  API. This is the **durable path** that keeps tracking the group after
  your account is deleted (needs a keeper account + bot token).
- `tools/widget_probe.py` — account-free reader for channels **and groups**
  via Telegram post widgets (`t.me/<chat>/<id>?embed=1`): existence probing
  + gap-tolerant latest-ID search. Validated live — the zero-account way to
  view a group like `@LunarTuneGC`.

**Primary mode:** `WidgetSource` — account-free, no hosting, reads channels
**and groups** (like `@LunarTuneGC`) on demand via Telegram post widgets.
`MTProtoSource` (live/full-fidelity with an account) and `BotArchiveSource`
(durable automated archive, needs an always-on host) are optional.

**Next (priority order):** M1b `WidgetSource` integration, M2 Android UI,
M4b group UX, M1/M3 polish; MTProto and BotArchive as optional follow-ups.
See `PLAN.md`.

## How it works

```
t.me/s/<username>  (+ ?before=<id> pagination, ?q=<search>)
      │  HTTP GET, polite pacing (~1 req/s), descriptive User-Agent
      ▼
WebPreviewSource  →  classifyResponse (typed errors: private_or_not_found,
     │                rate_limited, no_preview, network)
      ▼
PreviewParser  →  Channel / Message canonical model
      ▼
UI (feed, post detail, media lightbox, reactions, search)
```

Key markup facts (undocumented and fragile — centralized in
`lib/core/parser/selectors.dart` + `tools/tg_preview.py SELECTORS`):

- ~20 posts/page; older pages via `?before=<smallest message id>` (ids have
  gaps — never subtract a fixed offset).
- Message widgets: any element with class containing `tgme_widget_message`
  and a `data-post="channel/id"` attribute (variants include
  `tgme_widget_message_centered`).
- Views/reaction counts are rounded strings (`1.91M`, `39.4K`) — always
  approximate.
- Custom reactions: `<tg-emoji emoji-id="...">` + rounded count text.
- Media CDN URLs carry expiring tokens — resolve at view time.
- Nonexistent/private previews **redirect to `telegram.org`** — that is how
  `private_or_not_found` is detected.

## Project layout

```
PLAN.md                      full plan, decisions, milestones, legal notes
pubspec.yaml                 Flutter/Dart package
lib/core/models/             Channel, Message, Media, Reaction, FetchPage
lib/core/urls/               URL/input normalization (@name, t.me/..., posts)
lib/core/parser/             selectors, PreviewParser, text utilities
lib/core/http/               PreviewHttpClient (pacing, retries, timeout)
lib/core/sources/            ChatSource interface, WebPreviewSource, cache
lib/core/errors/             typed PreviewError
test/                        Dart unit tests (mirror the Python validators)
tools/tg_preview.py          stdlib-only reference parser + CLI
tools/validate_fixtures.py   empirical assertions on real markup (33 checks)
tools/validate_url_normalizer.py  input-form assertions (18 checks)
fixtures/                    captured t.me/s/ HTML (real, from 2026-12-31)
```

## Local verification (no Flutter needed)

```bash
python3 tools/validate_fixtures.py        # 33/33 parser checks
python3 tools/validate_url_normalizer.py  # 18/18 URL checks
python3 tools/tg_preview.py durov         # live fetch -> JSON (~1 req/s)
python3 tools/tg_preview.py durov --pages 2
python3 tools/tg_preview.py durov --query privacy
```

## Running the Dart tests (needs Flutter)

```bash
flutter pub get
flutter test        # runs test/preview_parser_test.dart + url_normalizer_test.dart
```

## Legal & ethics

This is an unofficial project, not affiliated with or endorsed by Telegram.
Telegram's Terms of Service prohibit data scraping and restrict bulk reuse of
user-generated content; `t.me/s/` is an undocumented web surface, not a
licensed API. Use this as a **personal, low-volume viewer** — read what a
logged-out browser sees. Cache modestly, respect deletion requests, do not
circumvent access controls, and do not archive or republish content in bulk.
The clean-room UI avoids GPL copyleft; any MTProto library added in phase 4
must be license-checked at that time.
