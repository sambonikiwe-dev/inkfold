import base64, json, pathlib, subprocess
out = pathlib.Path("build/pictures")
for test in json.loads((out / "manifest.json").read_text()):
    for item in test.get("attachments", []):
        name = item["suggestedHumanReadableName"].split("_")[0]
        if not name.startswith(("light-", "dark-")):
            continue
        small = out / (name + ".jpg")
        subprocess.run(["sips", "-Z", "1600", "-s", "format", "jpeg", "-s", "formatOptions", "75", str(out / item["exportedFileName"]), "--out", str(small)], check=False, stdout=subprocess.DEVNULL)
        text = base64.b64encode(small.read_bytes()).decode()
        print("PICTURE-START", name)
        for start in range(0, len(text), 4000):
            print("PIC:" + text[start:start + 4000])
        print("PICTURE-END")
