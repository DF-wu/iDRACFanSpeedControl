"""Check local links, heading anchors, and Bash examples in the project docs."""

from collections import Counter
from pathlib import Path
import re
import subprocess
import textwrap
from urllib.parse import unquote, urlsplit


ROOT = Path(__file__).resolve().parents[1]
FENCE = re.compile(r"^ {0,3}(\x60{3,}|~{3,})\s*(\S*)")
HEADING = re.compile(r"^ {0,3}#{1,6}\s+(.+?)\s*#*\s*$")
LINK = re.compile(r"\[[^\]\n]+\]\((?:<([^>\n]+)>|([^()\s]+))\)")


def read_markdown(path):
    prose, blocks = [], []
    fence, language, body = "", "", []
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        marker = FENCE.match(line)
        if fence:
            if marker and marker[1][0] == fence[0] and len(marker[1]) >= len(fence):
                if language in {"bash", "sh"}:
                    blocks.append((start, textwrap.dedent("\n".join(body))))
                fence = ""
            else:
                body.append(line)
        elif marker:
            fence, language = marker.groups()
            start, body = number, []
        else:
            prose.append((number, line))
    if fence:
        raise SystemExit(f"{path}:{start}: unclosed code fence")
    return prose, blocks


def anchors(prose):
    result = set()
    for _, line in prose:
        heading = HEADING.match(line)
        if heading:
            slug = re.sub(r"[^\w -]", "", heading[1].lower()).replace(" ", "-")
            candidate, occurrence = slug, 0
            while candidate in result:
                occurrence += 1
                candidate = f"{slug}-{occurrence}"
            result.add(candidate)
    return result


def main():
    documents = {
        path: read_markdown(path)
        for path in sorted([*ROOT.glob("*.md"), *(ROOT / "docs").rglob("*.md")])
    }
    counts, errors = Counter(), []
    for path, (prose, blocks) in documents.items():
        for number, line in prose:
            for match in LINK.finditer(line):
                destination = match[1] or match[2]
                link = urlsplit(destination)
                if link.scheme or link.netloc:
                    continue
                target = (path.parent / unquote(link.path)).resolve() if link.path else path
                if not target.exists():
                    errors.append(f"{path}:{number}: missing link target {destination}")
                elif target.suffix == ".md" and link.fragment:
                    target_prose = documents[target][0] if target in documents else read_markdown(target)[0]
                    if unquote(link.fragment) not in anchors(target_prose):
                        errors.append(f"{path}:{number}: missing heading in {destination}")
                counts["links"] += 1
        for number, example in blocks:
            result = subprocess.run(["bash", "-n"], input=example, text=True, capture_output=True)
            if result.returncode:
                errors.append(f"{path}:{number}: {result.stderr.strip()}")
            counts["examples"] += 1

    if errors:
        raise SystemExit("\n".join(errors))
    print(f"ok - {counts['links']} local links and {counts['examples']} shell examples")


if __name__ == "__main__":
    main()
