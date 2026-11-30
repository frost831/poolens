"""Export only explicitly named screenshots of the public anonymous UI. No app binaries."""
import json
import pathlib
import shutil
import sys

src, dst = map(pathlib.Path, sys.argv[1:])
names = {"portrait", "landscape-left", "landscape-right", "portrait-return", "keyboard-left", "keyboard-return", "keyboard-before-rotation", "account-right-draft", "account-return-draft", "gallery-picker", "gallery-manual-recovery", "failure-account", "failure-gallery", "failure-search"}
manifest = json.loads((src / "manifest.json").read_text())
names.update(["scanner-without-camera", "equipment-code-result"])
names.update(["one-photo-local-result", "warm-offline-code-answer", "cold-offline-retry", "cold-online-recovered"])
names.update(["cold-missing-retry","gallery-fixture-result-missing","gallery-synthetic-picker"])
for case in manifest:
    for item in case.get("attachments", []):
        name = item.get("suggestedHumanReadableName", "")
        match = next((n for n in names if name == f"public-qa-{n}.png" or name.startswith(f"public-qa-{n}_")), None)
        if not match:
            continue
        p = (src / item["exportedFileName"]).resolve()
        if p.parent != src.resolve() or p.read_bytes()[:8] != b"\x89PNG\r\n\x1a\n":
            raise ValueError("Unexpected screenshot encoding or path")
        shutil.copyfile(p, dst / (match + ".png"))
