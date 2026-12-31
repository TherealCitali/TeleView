#!/usr/bin/env python3
"""tg_preview — reference parser for Telegram's logged-out channel preview.

Fetches https://t.me/s/<username> and extracts the canonical Channel / Message
model used by the app. Stdlib-only. This is the *reference implementation*:
the Dart port in lib/ mirrors this logic exactly, and tests/validate_fixtures.py
asserts it against real saved HTML.

Usage:
  python3 tools/tg_preview.py telegram            # newest page -> JSON
  python3 tools/tg_preview.py durov --pages 2      # fetch 2 older pages
  python3 tools/tg_preview.py durov --query privacy
  python3 tools/tg_preview.py durov --before 564   # single older page

Respect Telegram's Terms of Service: low request rate, cache pages, do not
circumvent access controls, use only for content Telegram serves publicly.
"""
from __future__ import annotations

import argparse
import dataclasses
import json
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from html.parser import HTMLParser
from typing import Any, Optional

BASE = "https://t.me/s/"
USER_AGENT = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/124.0 Safari/537.36"
)
REQUEST_DELAY_SECONDS = 1.2  # polite pacing: one page at a time


# ---------------------------------------------------------------------------
# Canonical models (mirrored by lib/core/models/*.dart)
# ---------------------------------------------------------------------------

@dataclass
class Media:
    type: str  # photo | video | link_preview | document-ish
    preview_url: Optional[str] = None
    url: Optional[str] = None
    duration: Optional[str] = None
    note: Optional[str] = None


@dataclass
class Reaction:
    emoji: Optional[str]
    emoji_id: Optional[str]
    count: Optional[int]
    paid: bool = False


@dataclass
class Message:
    channel: str
    id: int
    url: str
    date_iso: str
    date_display: str
    text_html: str
    text_md: str
    views_display: Optional[str]
    views_approx: Optional[int]
    views_approximate: bool = True
    reactions: list[Reaction] = field(default_factory=list)
    media: list[Media] = field(default_factory=list)
    forward_from: Optional[str] = None
    post_author: Optional[str] = None


@dataclass
class Channel:
    username: str
    title: Optional[str]
    description: Optional[str]
    subscribers: Optional[str]
    avatar_url: Optional[str]
    verified: bool
    preview_available: bool


@dataclass
class FetchPage:
    channel: Channel
    messages: list[Message]
    next_before: Optional[int]
    has_more: bool


# ---------------------------------------------------------------------------
# Lightweight HTML element tree (stdlib html.parser)
# ---------------------------------------------------------------------------

class _Node:
    __slots__ = ("tag", "attrs", "children", "parent", "text_chunks")

    def __init__(self, tag: str, attrs: dict, parent: "_Node | None"):
        self.tag = tag
        self.attrs = attrs
        self.children: list[_Node] = []
        self.parent = parent
        self.text_chunks: list[str] = []

    def text(self) -> str:
        out = ["".join(self.text_chunks)]
        for c in self.children:
            out.append(c.text())
        return "".join(out)

    def first(self, selector: str) -> "_Node | None":
        return find_first(self, selector)

    def find_all(self, selector: str) -> list["_Node"]:
        return find_all(self, selector)


VOID_TAGS = {"area", "base", "br", "col", "embed", "hr", "img", "input",
             "link", "meta", "param", "source", "track", "wbr"}


class _TreeBuilder(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.root = _Node("root", {}, None)
        self.stack = [self.root]

    def handle_starttag(self, tag, attrs):
        node = _Node(tag, {k: (v if v is not None else "") for k, v in attrs}, self.stack[-1])
        self.stack[-1].children.append(node)
        if tag not in VOID_TAGS:
            self.stack.append(node)

    def handle_startendtag(self, tag, attrs):
        node = _Node(tag, {k: (v if v is not None else "") for k, v in attrs}, self.stack[-1])
        self.stack[-1].children.append(node)

    def handle_endtag(self, tag):
        for i in range(len(self.stack) - 1, 0, -1):
            if self.stack[i].tag == tag:
                del self.stack[i:]
                return

    def handle_data(self, data):
        self.stack[-1].text_chunks.append(data)


def _parse_attrs(attr_str: str) -> dict:
    return {}


TAGS = {"a", "abbr", "address", "article", "aside", "audio", "b", "base", "bdi",
        "bdo", "blockquote", "br", "button", "canvas", "caption", "cite", "code",
        "col", "colgroup", "data", "datalist", "dd", "del", "details", "dfn",
        "dialog", "div", "dl", "dt", "em", "embed", "fieldset", "figcaption",
        "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "head",
        "header", "hr", "html", "i", "iframe", "img", "input", "ins", "kbd",
        "label", "legend", "li", "link", "main", "map", "mark", "menu", "meta",
        "meter", "nav", "noscript", "object", "ol", "optgroup", "option", "output",
        "p", "picture", "pre", "progress", "q", "rp", "rt", "ruby", "s", "samp",
        "script", "search", "section", "select", "slot", "small", "source", "span",
        "strong", "style", "sub", "summary", "sup", "table", "tbody", "td",
        "template", "textarea", "tfoot", "th", "thead", "time", "title", "tr",
        "track", "tg-emoji", "u", "ul", "var", "video", "wbr"}


def _matches(node: _Node, selector: str) -> bool:
    """Selector convention:
    - '.cls' or 'cls'       -> class match (bare word not a known tag)
    - 'tag'                 -> tag match
    - 'tag.cls' / '.a.b'    -> tag + all classes
    """
    if "." in selector:
        parts = selector.split(".")
        tag = parts[0]
        classes = parts[1:]
        if tag and node.tag != tag:
            return False
        node_classes = node.attrs.get("class", "").split()
        return all(c in node_classes for c in classes)
    if selector in TAGS:
        return node.tag == selector
    return selector in node.attrs.get("class", "").split()


def find_all(root: _Node, selector: str) -> list[_Node]:
    out: list[_Node] = []

    def walk(n: _Node):
        if n is root:
            pass
        elif _matches(n, selector):
            out.append(n)
        for c in n.children:
            walk(c)

    walk(root)
    return out


def find_first(root: _Node, selector: str) -> _Node | None:
    found = find_all(root, selector)
    return found[0] if found else None


# ---------------------------------------------------------------------------
# Selector map (mirrored by lib/core/parser/selectors.dart)
# Telegram's preview markup is undocumented; keep these centralized so a
# markup change is a one-file fix plus a drift test.
# ---------------------------------------------------------------------------

SELECTORS = {
    "message": "tgme_widget_message",
    "data_post": "data-post",
    "message_text": "tgme_widget_message_text",
    "message_date": "tgme_widget_message_date",
    "message_views": "tgme_widget_message_views",
    "message_photo": "tgme_widget_message_photo",
    "message_photo_wrap": "tgme_widget_message_photo_wrap",
    "message_video_player": "tgme_widget_message_video_player",
    "message_video": "tgme_widget_message_video",
    "message_link_preview": "tgme_widget_message_link_preview",
    "message_forward_from": "tgme_widget_message_from_author",
    "message_author": "tgme_widget_message_owner_name",
    "reaction": "tgme_reaction",
    "reaction_count": "tgme_reaction_count",
    "more_link": "tme_messages_more",
    "channel_info": "tgme_channel_info",
    "channel_title": "tgme_channel_info_header_title",
    "channel_username": "tgme_channel_info_header_username",
    "channel_description": "tgme_channel_info_description",
    "channel_counters": "tgme_channel_info_counters",
    "channel_header": "tgme_channel_info_header",
}


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def strip_tags(html: str) -> str:
    """Remove HTML tags, keep text; <br> and block boundaries -> newline."""
    html = re.sub(r"<br\s*/?>", "\n", html, flags=re.I)
    html = re.sub(r"</(p|div|span|a|i|b|strong|em|u)>", "\n", html, flags=re.I)
    html = re.sub(r"<[^>]+>", "", html)
    html = html.replace("&nbsp;", " ").replace("&amp;", "&") \
        .replace("&lt;", "<").replace("&gt;", ">").replace("&#39;", "'") \
        .replace('&quot;', '"')
    html = re.sub(r"[ \t]+", " ", html)
    html = re.sub(r"\n{3,}", "\n\n", html)
    return html.strip()


def html_to_markdown(html: str) -> str:
    """Best-effort HTML -> markdown: preserve links, bold, code-ish."""
    # links first
    html = re.sub(
        r'<a[^>]*href="([^"]+)"[^>]*>(.*?)</a>',
        lambda m: f"[{strip_tags(m.group(2))}]({m.group(1)})",
        html, flags=re.I | re.S)
    html = re.sub(r"<br\s*/?>", "\n", html, flags=re.I)
    html = re.sub(r"</?(p|div|span|i|b|strong|em|u)[^>]*>", "", html, flags=re.I)
    html = re.sub(r"<[^>]+>", "", html)
    html = html.replace("&nbsp;", " ").replace("&amp;", "&") \
        .replace("&lt;", "<").replace("&gt;", ">") \
        .replace("&#39;", "'").replace('&quot;', '"')
    html = re.sub(r"[ \t]+", " ", html)
    return html.strip()


_VIEW_RE = re.compile(r"^([\d.,]+)\s*([KM]?)$")


def parse_views(text: str) -> tuple[Optional[int], bool]:
    """'1.91M' -> (1910000, True approximate). Returns (None, True) if unparseable."""
    if not text:
        return None, True
    m = _VIEW_RE.match(text.strip())
    if not m:
        return None, True
    mult = {"": 1, "K": 1_000, "M": 1_000_000}.get(m.group(2), 1)
    try:
        n = float(m.group(1).replace(",", ""))
    except ValueError:
        return None, True
    return int(n * mult), True


def _extract_media(node: _Node, message_url: str) -> list[Media]:
    media: list[Media] = []
    player = node.first("a.tgme_widget_message_video_player") or \
        node.first("video.tgme_widget_message_video_player")
    video = node.first("video.tgme_widget_message_video")
    if player is not None or video is not None:
        src = None
        if video is not None:
            src = video.attrs.get("src")
        if not src and player is not None:
            v = find_first(player, "video")
            if v is not None:
                src = v.attrs.get("src")
        thumb = None
        thumb_node = node.first("i.tgme_widget_message_video_thumb")
        if thumb_node is not None:
            style = thumb_node.attrs.get("style", "")
            m = re.search(r"url\('?([^')]+)'?\)", style)
            if m:
                thumb = m.group(1)
        media.append(Media(
            type="video",
            preview_url=thumb,
            url=src,
            note="video player" if player is not None else "video file",
        ))
    photo = node.first("i.tgme_widget_message_photo")
    if photo is not None:
        img = find_first(photo, "img")
        url = img.attrs.get("src") if img is not None else None
        style = photo.attrs.get("style", "")
        if not url:
            m = re.search(r"url\('?([^')]+)'?\)", style)
            if m:
                url = m.group(1)
        if url:
            media.append(Media(type="photo", preview_url=url))
    link_preview = node.first("a.tgme_widget_message_link_preview")
    if link_preview is not None:
        href = link_preview.attrs.get("href")
        title_node = link_preview.first("div.link_preview_title")
        desc_node = link_preview.first("div.link_preview_description")
        site_node = link_preview.first("div.link_preview_site_name")
        media.append(Media(
            type="link_preview",
            preview_url=None,
            url=href,
            note=(strip_tags(title_node.text()) if title_node is not None else None)
            or None,
        ))
    return media


def _extract_reactions(node: _Node) -> list[Reaction]:
    out: list[Reaction] = []
    for r in find_all(node, "tgme_reaction"):
        emoji = None
        emoji_id = None
        # custom emoji: <tg-emoji emoji-id="...">
        te = r.first("tg-emoji")
        if te is not None:
            emoji_id = te.attrs.get("emoji-id") or None
        # unicode emoji may be in a nested icon element
        icon = r.first("i.tgme_reaction_icon") or r.first("i")
        if icon is not None:
            emoji = strip_tags(icon.text()) or None
        if not emoji and not emoji_id:
            # bare unicode emoji as the reaction's own text
            raw = strip_tags(r.text())
            if raw and not re.fullmatch(r"[\d.,]+\s*[KM]?", raw):
                emoji = raw
        count = None
        cnt_node = r.first("span.tgme_reaction_count")
        if cnt_node is not None:
            count, _ = parse_views(strip_tags(cnt_node.text()))
        else:
            # count may be the reaction's own trailing text (e.g. "39.4K")
            raw = strip_tags(r.text())
            parsed, _ = parse_views(raw)
            if parsed is not None and raw != emoji:
                count = parsed
        out.append(Reaction(emoji=emoji, emoji_id=emoji_id, count=count,
                            paid="tgme_reaction_paid" in r.attrs.get("class", "")))
    return out


def find_message_widgets(root: _Node) -> list[_Node]:
    """Message widgets carry data-post and a class containing
    'tgme_widget_message' — variants exist (tgme_widget_message,
    tgme_widget_message_centered, ...)."""
    out: list[_Node] = []

    def walk(n: _Node):
        for c in n.children:
            cls = c.attrs.get("class", "").split()
            if any(x.startswith("tgme_widget_message") for x in cls) \
                    and "data-post" in c.attrs:
                out.append(c)
            walk(c)

    walk(root)
    return out


def parse_preview_html(html: str, channel: str) -> FetchPage:
    tree = _TreeBuilder()
    tree.feed(html)
    tree.close()
    root = tree.root

    # ---- channel metadata ----
    info = find_first(root, "tgme_channel_info")
    title = desc = subs = avatar = None
    verified = False
    if info is not None:
        t = find_first(info, "tgme_channel_info_header_title")
        title = strip_tags(t.text()) if t is not None else None
        u = find_first(info, "tgme_channel_info_header_username")
        # username already known from URL
        d = find_first(info, "tgme_channel_info_description")
        desc = strip_tags(d.text()) if d is not None else None
        counters = find_first(info, "tgme_channel_info_counters")
        if counters is not None:
            for c in find_all(counters, "tgme_channel_info_counter"):
                value_node = find_first(c, "counter_value")
                type_node = find_first(c, "counter_type")
                if value_node is None or type_node is None:
                    continue
                txt = f"{strip_tags(value_node.text())} {strip_tags(type_node.text())}"
                if "subscriber" in strip_tags(type_node.text()).lower():
                    subs = txt
                    break
        img = find_first(info, "img")
        if img is not None:
            avatar = img.attrs.get("src")
        lab = find_first(info, "tgme_channel_info_header_labels")
        if lab is not None and "verified" in lab.attrs.get("class", "").lower():
            verified = True

    # ---- messages ----
    messages: list[Message] = []
    widgets = find_message_widgets(root)
    for w in widgets:
        post = w.attrs.get("data-post", "")
        if "/" not in post:
            continue
        _, mid = post.rsplit("/", 1)
        try:
            mid_int = int(mid)
        except ValueError:
            continue
        url = f"https://t.me/{channel}/{mid}"
        date_iso, date_display = "", ""
        dnode = w.first("tgme_widget_message_date")
        if dnode is not None:
            t = dnode.first("time")
            if t is not None:
                date_iso = t.attrs.get("datetime", "")
                date_display = strip_tags(t.text())
        text_html = ""
        tnode = w.first("tgme_widget_message_text")
        if tnode is not None:
            text_html = _node_inner_html(tnode)
        views_display = None
        views_approx = None
        vnode = w.first("tgme_widget_message_views")
        if vnode is not None:
            views_display = strip_tags(vnode.text())
            views_approx, _ = parse_views(views_display or "")
        media = _extract_media(w, url)
        reactions = _extract_reactions(w)
        fwd = w.first("tgme_widget_message_from_author")
        forward_from = strip_tags(fwd.text()) if fwd is not None else None
        author = w.first("tgme_widget_message_owner_name")
        post_author = strip_tags(author.text()) if author is not None else None
        messages.append(Message(
            channel=channel, id=mid_int, url=url,
            date_iso=date_iso, date_display=date_display,
            text_html=text_html, text_md=html_to_markdown(text_html),
            views_display=views_display, views_approx=views_approx,
            reactions=reactions, media=media,
            forward_from=forward_from, post_author=post_author,
        ))

    # ---- next page ----
    next_before = None
    more = find_first(root, "tme_messages_more")
    if more is not None:
        before = more.attrs.get("data-before")
        if before and before.isdigit():
            next_before = int(before)
    if next_before is None and messages:
        next_before = min(m.id for m in messages)
    has_more = next_before is not None

    ch = Channel(
        username=channel, title=title, description=desc,
        subscribers=subs, avatar_url=avatar, verified=verified,
        preview_available=bool(messages) or info is not None,
    )
    return FetchPage(channel=ch, messages=messages,
                     next_before=next_before, has_more=has_more)


def _node_inner_html(node: _Node) -> str:
    """Serialize inner HTML of a node, preserving <br> and links."""
    parts: list[str] = []
    for c in node.children:
        parts.append(_serialize(c))
    return "".join(parts)


def _serialize(node: _Node) -> str:
    if node.tag == "br":
        return "<br>"
    attrs = ""
    for k, v in node.attrs.items():
        if k in ("class", "style", "href", "src", "data-emoji-id"):
            attrs += f' {k}="{v}"'
    inner = "".join(_serialize(c) for c in node.children) + "".join(node.text_chunks)
    return f"<{node.tag}{attrs}>{inner}</{node.tag}>"


# ---------------------------------------------------------------------------
# Fetching + typed errors
# ---------------------------------------------------------------------------

class PreviewError(Exception):
    def __init__(self, kind: str, detail: str):
        self.kind = kind  # no_preview | private_or_not_found | rate_limited | network | markup_drift
        self.detail = detail
        super().__init__(f"{kind}: {detail}")


def fetch_page(channel: str, before: Optional[int] = None,
               query: Optional[str] = None) -> tuple[int, str, str]:
    params = {}
    if before is not None:
        params["before"] = str(before)
    if query:
        params["q"] = query
    url = BASE + urllib.parse.quote(channel)
    if params:
        url += "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT,
                                               "Accept": "text/html"})
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            final = resp.geturl()
            body = resp.read().decode("utf-8", errors="replace")
            return resp.status, final, body
    except urllib.error.HTTPError as e:
        raise PreviewError("rate_limited" if e.code == 429 else "network",
                           f"HTTP {e.code}") from e
    except urllib.error.URLError as e:
        raise PreviewError("network", str(e.reason)) from e


def classify_response(status: int, final: str, body: str,
                      channel: str) -> None | PreviewError:
    """Return None if `body` is a usable preview page, else a typed error."""
    if "telegram.org" in final and "/s/" not in final:
        return PreviewError("private_or_not_found",
                            f"redirected to {final} (no public preview)")
    if status == 429:
        return PreviewError("rate_limited", "HTTP 429 Too Many Requests")
    if "tgme_widget_message" not in body and "tgme_channel_info" not in body:
        if "log in" in body.lower() or "sign in" in body.lower():
            return PreviewError("no_preview", "login wall encountered")
        return PreviewError("no_preview", "no preview markup found")
    return None


def fetch_channel_pages(channel: str, pages: int = 1,
                        before: Optional[int] = None,
                        query: Optional[str] = None) -> list[FetchPage]:
    """Fetch `pages` pages of a channel, newest first, with polite pacing."""
    all_pages: list[FetchPage] = []
    cur_before = before
    for i in range(pages):
        if i > 0:
            time.sleep(REQUEST_DELAY_SECONDS)
        status, final, body = fetch_page(channel, before=cur_before, query=query)
        err = classify_response(status, final, body, channel)
        if err is not None:
            raise err
        page = parse_preview_html(body, channel)
        all_pages.append(page)
        cur_before = page.next_before
        if not page.has_more:
            break
    return all_pages


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("channel", help="channel username, e.g. telegram")
    ap.add_argument("--pages", type=int, default=1, help="how many older pages to fetch")
    ap.add_argument("--before", type=int, default=None, help="fetch page before this message id")
    ap.add_argument("--query", default=None, help="in-channel search query (?q=)")
    ap.add_argument("--json", dest="json_out", default=None, help="write JSON to this file")
    args = ap.parse_args(argv)

    try:
        pages = fetch_channel_pages(args.channel, pages=args.pages,
                                    before=args.before, query=args.query)
    except PreviewError as e:
        print(json.dumps({"error": e.kind, "detail": e.detail}), file=sys.stderr)
        return 2

    result = {
        "channel": dataclasses.asdict(pages[0].channel),
        "pages": [
            {
                "messages": [dataclasses.asdict(m) for m in p.messages],
                "next_before": p.next_before,
                "has_more": p.has_more,
            }
            for p in pages
        ],
    }
    text = json.dumps(result, ensure_ascii=False, indent=2)
    if args.json_out:
        with open(args.json_out, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"wrote {args.json_out} ({len(result['pages'])} page(s), "
              f"{sum(len(p['messages']) for p in result['pages'])} messages)")
    else:
        print(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
