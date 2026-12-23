#!/usr/bin/env python3
"""Print the exception and the crashing thread of Luna crash reports (.ips) newer than a marker file."""

import json
import sys
from pathlib import Path

REPORTS = Path.home() / "Library/Logs/DiagnosticReports"
MAX_FRAMES = 45


def summarize(path: Path) -> list[str]:
    text = path.read_text(errors="replace")
    body = json.loads(text.split("\n", 1)[1])
    exception = body.get("exception", {})
    lines = [
        f"=== {path.name}",
        f"exception: {exception.get('type')} {exception.get('signal')} {exception.get('subtype', '')}".rstrip(),
        f"termination: {body.get('termination', {}).get('indicator', '')}",
    ]
    for image, messages in (body.get("asi") or {}).items():
        lines += [f"message ({image}): {message}" for message in messages]
    images = body.get("usedImages", [])
    threads = body.get("threads", [])
    index = body.get("faultingThread", 0)
    frames = threads[index].get("frames", []) if index < len(threads) else []
    backtraces = [("last exception", body.get("lastExceptionBacktrace") or []), (f"thread {index}", frames)]
    for label, trace in backtraces:
        if trace:
            lines.append(f"--- {label}")
        for number, frame in enumerate(trace[:MAX_FRAMES]):
            image_index = frame.get("imageIndex", -1)
            image = images[image_index].get("name", "?") if 0 <= image_index < len(images) else "?"
            symbol = frame.get("symbol") or f"+{frame.get('imageOffset')}"
            source = f" ({frame['sourceFile']}:{frame.get('sourceLine')})" if frame.get("sourceFile") else ""
            lines.append(f"{number:3} {image}  {symbol}{source}")
    return lines


def main() -> int:
    marker = Path(sys.argv[1]).stat().st_mtime if len(sys.argv) > 1 else 0
    reports = sorted(p for p in REPORTS.glob("Luna-*.ips") if p.stat().st_mtime > marker)
    for path in reports:
        try:
            print("\n".join(summarize(path)))
        except (ValueError, IndexError, KeyError) as error:
            print(f"=== {path.name}: could not be read ({error})")
    print(f"{len(reports)} crash report(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
