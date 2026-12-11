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
