"""Prints each failed test and its failure messages from xcresulttool's JSON."""
import json
import sys


def walk(node, path):
    name = node.get("name", "")
    kind = node.get("nodeType", "")
    here = path + [name] if name else path
    if kind == "Test Case" and node.get("result") == "Failed":
        print("FAILED:", " / ".join(here[-2:]))
        for child in node.get("children", []):
            if child.get("nodeType") == "Failure Message":
                print("   ", child.get("name", "").strip()[:4000])
    for child in node.get("children", []):
        walk(child, here)


data = json.load(sys.stdin)
for root in data.get("testNodes", []):
    walk(root, [])

import base64, os, pathlib, subprocess

out = pathlib.Path("build/pictures")
subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", "build/TestResults.xcresult",
                "--output-path", str(out), "--test-id", "ThemesPictures/testPictures()"], check=False)
manifest = json.loads((out / "manifest.json").read_text())
for test in manifest:
    for item in test.get("attachments", []):
        name = item["suggestedHumanReadableName"]
        if not name[0].isdigit():
            continue
        small = out / (name[:22] + ".jpg")
        subprocess.run(["sips", "-Z", "1500", "-s", "format", "jpeg", "-s", "formatOptions", "60",
                        str(out / item["exportedFileName"]), "--out", str(small)], check=False, stdout=subprocess.DEVNULL)
        text = base64.b64encode(small.read_bytes()).decode()
        print("PICTURE-START", name.split("_")[0])
        for start in range(0, len(text), 4000):
            print("PIC:" + text[start:start + 4000])
        print("PICTURE-END")
