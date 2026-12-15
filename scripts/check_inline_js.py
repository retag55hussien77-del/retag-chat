#!/usr/bin/env python3
"""Extract inline JavaScript from HTML files and ask Node.js to syntax-check it."""
from html.parser import HTMLParser
from pathlib import Path
import subprocess
import sys
import tempfile

class ScriptExtractor(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_script = False
        self.external = False
        self.parts = []
        self.current = []

    def handle_starttag(self, tag, attrs):
        if tag.lower() == "script":
            self.in_script = True
            self.external = any(k.lower() == "src" for k, _ in attrs)
            self.current = []

    def handle_data(self, data):
        if self.in_script and not self.external:
            self.current.append(data)

    def handle_endtag(self, tag):
        if tag.lower() == "script" and self.in_script:
            if not self.external:
                self.parts.append("".join(self.current))
            self.in_script = False
            self.external = False
            self.current = []

def main():
    files = sorted(Path(".").glob("*.html"))
    if not files:
        print("No root HTML files found.")
        return 0

    failures = []
    checked = 0
    with tempfile.TemporaryDirectory() as tmp:
        for html_file in files:
            parser = ScriptExtractor()
            parser.feed(html_file.read_text(encoding="utf-8"))
            for index, source in enumerate(parser.parts, start=1):
                if not source.strip():
                    continue
                checked += 1
                js_file = Path(tmp) / f"{html_file.stem}-{index}.js"
                js_file.write_text(source, encoding="utf-8")
                result = subprocess.run(
                    ["node", "--check", str(js_file)],
                    text=True,
                    capture_output=True,
                )
                if result.returncode:
                    failures.append((html_file, index, result.stderr.strip()))

    if failures:
        for filename, index, error in failures:
            print(f"FAIL: {filename} inline script #{index}\n{error}")
        return 1

    print(f"PASS: syntax checked {checked} inline script(s) across {len(files)} HTML file(s).")
    return 0

if __name__ == "__main__":
    sys.exit(main())
