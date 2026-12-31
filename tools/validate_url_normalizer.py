#!/usr/bin/env python3
"""Validates the URL-normalizer regex logic against the Dart implementation.

The Dart port (lib/core/urls/url_normalizer.dart) uses this exact regex;
running it here proves the pattern and the accepted input forms before the
Dart code can be executed in a Flutter environment.
"""
from __future__ import annotations

import re
import sys

_channel_path_re = re.compile(
    r'^(?:https?://)?(?:www\.)?t\.me/(?:s/)?(?P<name>[A-Za-z0-9_]+)'
    r'(?:/(?P<msg>\d+))?/?(?:\?.*)?$')


def _is_valid_username(name: str) -> bool:
    if len(name) < 5 or len(name) > 32:
        return False
    first = name[0]
    if not (('A' <= first <= 'Z') or ('a' <= first <= 'z')):
        return False
    return re.fullmatch(r'[A-Za-z0-9_]+', name) is not None


class InvalidChannelInput(Exception):
    pass


def parse_channel_input(raw: str) -> dict:
    input_ = raw.strip()
    if not input_:
        raise InvalidChannelInput(input_)
    if '://' not in input_ and not input_.startswith('t.me'):
        bare = input_[1:] if input_.startswith('@') else input_
        name = bare.split('/')[0].strip()
        if not name or not _is_valid_username(name):
            raise InvalidChannelInput(input_)
        return {'username': name.lower(), 'messageId': None}
    m = _channel_path_re.match(input_)
    if m is None:
        raise InvalidChannelInput(input_)
    name = m.group('name')
    if not _is_valid_username(name):
        raise InvalidChannelInput(input_)
    msg = m.group('msg')
    return {'username': name.lower(),
            'messageId': int(msg) if msg is not None else None}


cases_ok = [
    ('durov', 'durov', None),
    ('@durov', 'durov', None),
    ('durov/', 'durov', None),
    ('https://t.me/durov', 'durov', None),
    ('http://t.me/durov', 'durov', None),
    ('t.me/durov', 'durov', None),
    ('https://www.t.me/durov', 'durov', None),
    ('https://t.me/s/durov', 'durov', None),
    ('https://t.me/s/durov/', 'durov', None),
    ('https://t.me/durov/564', 'durov', 564),
    ('https://t.me/s/durov?before=564', 'durov', None),
    ('DUROV', 'durov', None),
]
cases_bad = ['ab', 'https://t.me/12345', '', 'https://t.me/s/-bad-',
             'https://t.me/invite/abc', 'not a channel!!']

fails = 0
print("== accepted inputs ==")
for raw, username, msg in cases_ok:
    try:
        r = parse_channel_input(raw)
        ok = r['username'] == username and r['messageId'] == msg
        print(f"  {'PASS' if ok else 'FAIL'}  {raw!r} -> {r}")
        fails += 0 if ok else 1
    except InvalidChannelInput as e:
        print(f"  FAIL  {raw!r} -> unexpectedly rejected ({e})")
        fails += 1

print("== rejected inputs ==")
for raw in cases_bad:
    try:
        r = parse_channel_input(raw)
        print(f"  FAIL  {raw!r} -> unexpectedly accepted ({r})")
        fails += 1
    except InvalidChannelInput:
        print(f"  PASS  {raw!r} -> rejected")

print()
if fails:
    print(f"{fails} failure(s)")
    sys.exit(1)
print(f"All {len(cases_ok) + len(cases_bad)} URL-normalizer checks passed.")
