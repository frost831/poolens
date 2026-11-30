"""Record public hosted shell inputs separately from the compiled iOS source."""
import hashlib
import json
import subprocess
from html.parser import HTMLParser
from urllib.parse import urlsplit

ORIGIN = "https://app.splashlens.com"

def fetch(path):
    return subprocess.run(["curl", "--silent", "--show-error", "--fail", "--proto",
                           "=https", "--max-time", "20", ORIGIN + path],
                          capture_output=True, check=True).stdout

class Scripts(HTMLParser):
    def __init__(self):
        super().__init__()
        self.app = []
    def handle_starttag(self, tag, attrs):
        src = dict(attrs).get("src") or ""
        if tag == "script" and src.startswith("/js/app.js?") and urlsplit(src).path == "/js/app.js":
            self.app.append(src)

html = fetch("/?store=ios")
parser = Scripts()
parser.feed(html.decode("utf-8"))
if len(parser.app) != 1:
    raise SystemExit("Expected one versioned same-origin app script")
script = fetch(parser.app[0])
worker = fetch("/sw.js")
if b"function openSplashLensAccount(" not in script or b"addEventListener(" not in worker:
    raise SystemExit("Unexpected hosted payload")
print(json.dumps({"htmlSha256": hashlib.sha256(html).hexdigest(), "script": parser.app[0],
                  "scriptSha256": hashlib.sha256(script).hexdigest(),
                  "workerSha256": hashlib.sha256(worker).hexdigest()}, indent=2))
