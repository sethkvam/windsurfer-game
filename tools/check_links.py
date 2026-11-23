#!/usr/bin/env python3
"""Reports relative Markdown links that point at no tracked or staged file.

    tools/check_links.py          check every tracked .md file
    tools/check_links.py FILE...  check only these files

External links (scheme:) and same-file anchors are skipped; a link's own
#anchor is ignored. Exits 1 when a link is broken.
"""
import os
import re
import subprocess
import sys

ROOT = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True, check=True).stdout.strip()
LINK = re.compile(r"!?\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
FENCE = re.compile(r"^\s*(```|~~~)")


def tracked_files() -> set[str]:
    out = subprocess.run(["git", "-C", ROOT, "ls-files", "--cached", "--others", "--exclude-standard"],
                         capture_output=True, text=True, check=True).stdout
    return {line for line in out.splitlines() if os.path.exists(os.path.join(ROOT, line))}


def links_in(text: str):
    in_fence = False
    for number, line in enumerate(text.splitlines(), 1):
        if FENCE.match(line):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        for match in LINK.finditer(re.sub(r"`[^`]*`", "", line)):
            yield number, match.group(1)


def main() -> int:
    files = tracked_files()
    directories = {os.path.dirname(path) for path in files}
    while "" not in directories and directories:
        directories |= {os.path.dirname(d) for d in directories}
    targets = sys.argv[1:] or sorted(path for path in files if path.endswith(".md"))
    broken = 0
    for source in targets:
        source = os.path.relpath(os.path.abspath(source), ROOT) if os.path.isabs(source) else source
        with open(os.path.join(ROOT, source), encoding="utf-8") as handle:
            text = handle.read()
        for number, link in links_in(text):
            if re.match(r"^[a-z][a-z0-9+.-]*:", link, re.I) or link.startswith("#"):
                continue
            path = link.split("#", 1)[0].split("?", 1)[0]
            resolved = os.path.normpath(os.path.join(os.path.dirname(source), path))
            if resolved in files or resolved.rstrip("/") in directories:
                continue
            print(f"{source}:{number}: broken link {link}")
            broken += 1
    if broken:
        print(f"{broken} broken link(s)", file=sys.stderr)
        return 1
    print(f"links ok in {len(targets)} file(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
