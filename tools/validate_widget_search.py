#!/usr/bin/env python3
"""validate_widget_search — validates the gap-tolerant latest-ID search
algorithm against simulated chats, using a mock probe (no network).

The same algorithm is ported to Dart in lib/core/sources/widget_source.dart;
this proves it converges on the true latest ID across deletion gaps before
the Dart code is exercised in a Flutter environment.

Run: python3 tools/validate_widget_search.py
"""
from __future__ import annotations

import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import widget_probe  # noqa: E402

failures: list[str] = []
checks = 0


def check(name, cond, detail=""):
    global checks
    checks += 1
    if cond:
        print(f"  PASS  {name}")
    else:
        print(f"  FAIL  {name}  {detail}")
        failures.append(name)


def run_search(existing_ids: set[int], max_id: int = 3_000_000):
    """Run find_latest with a mock probe over the given existing ids."""
    calls = {"count": 0}

    def mock_probe(chat: str, mid: int) -> bool:
        calls["count"] += 1
        return mid in existing_ids

    widget_probe.probe = mock_probe
    widget_probe.PROBE_DELAY = 0  # no sleeping offline
    result = widget_probe.find_latest("mockchat", max_id=max_id)
    return result, calls["count"]


# Use realistic ID scales: latest near a grid point (1.5M is a grid point
# of the 10-point grid over [0, 3M]).
LATEST = 1_500_000

print("== scenario 1: contiguous recent posts, latest = 1.5M ==")
ids = set(range(LATEST - 20, LATEST + 1))
latest, n = run_search(ids)
check("finds latest 1.5M", latest == LATEST, f"got {latest} (probes={n})")

print("== scenario 2: deletion gap below the latest ==")
ids = set(range(LATEST - 100, LATEST - 50)) | set(range(LATEST - 20, LATEST + 1))
latest, n = run_search(ids)
check("jumps gap, finds latest 1.5M", latest == LATEST, f"got {latest} (probes={n})")

print("== scenario 3: isolated latest (large gap below it) ==")
ids = set(range(LATEST - 1000, LATEST - 990)) | {LATEST}
latest, n = run_search(ids)
check("finds isolated latest 1.5M", latest == LATEST, f"got {latest} (probes={n})")

print("== scenario 4: latest slightly above the anchor (within final scan) ==")
ids = set(range(LATEST - 20, LATEST + 1)) | {LATEST + 5}
latest, n = run_search(ids)
check("final scan finds latest+5", latest == LATEST + 5, f"got {latest} (probes={n})")

print("== scenario 5: empty chat (no posts) ==")
latest, n = run_search(set())
check("returns None for empty chat", latest is None, f"got {latest}")

print("== scenario 6: single post ==")
latest, n = run_search({LATEST})
check("finds single post 1.5M", latest == LATEST, f"got {latest} (probes={n})")

print()
print(f"{checks - len(failures)}/{checks} checks passed")
if failures:
    print("FAILED:", failures)
    sys.exit(1)
print("Widget search algorithm validated.")
