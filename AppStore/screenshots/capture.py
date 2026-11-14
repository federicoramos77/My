"""Capture all App Store fixtures on a dedicated iPhone simulator."""

import argparse
import json
import os
import plistlib
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import time
from uuid import uuid4

from PIL import Image


ROOT = Path(__file__).resolve().parent
BUNDLE_ID = "com.federicoramos.My.app"


def sim(*args, env=None, check=True):
    return subprocess.run(
        ["xcrun", "simctl", *args], capture_output=True, text=True,
        timeout=120, env=env, check=check,
    )


def capture_scene(udid, scene, receipt, destination, temporary):
    token = uuid4().hex
    sim("terminate", udid, BUNDLE_ID, check=False)
    sim(
        "launch", udid, BUNDLE_ID, "-AppStoreShot", scene,
        "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        env={**os.environ, "SIMCTL_CHILD_MY_SCREENSHOT_RUN": token},
    )
    expected = f"{token}:{scene}"
    deadline = time.monotonic() + 30
    while not receipt.is_file() or receipt.read_text(encoding="utf-8") != expected:
        if time.monotonic() >= deadline:
            raise RuntimeError(f"Scene did not become ready: {scene}")
        time.sleep(0.25)

    # Give asynchronous photo decoding and chat scroll positioning time to settle.
    time.sleep(2)
    previous = None
    for _ in range(14):
        sim("io", udid, "screenshot", str(temporary))
        with Image.open(temporary) as screenshot:
            if screenshot.width >= screenshot.height:
                raise RuntimeError("Set the iPhone simulator to portrait orientation")
            pixels = screenshot.tobytes()
        if pixels == previous:
            temporary.rename(destination)
            return
        previous = pixels
        time.sleep(0.5)
    raise RuntimeError(f"Simulator frames did not settle: {scene}")


def capture(udid, app, output):
    with (app / "Info.plist").open("rb") as handle:
        if plistlib.load(handle)["CFBundleIdentifier"] != BUNDLE_ID:
            raise ValueError(f"Expected a My build with bundle identifier {BUNDLE_ID}")
    devices = json.loads(sim("list", "devices", "booted", "--json").stdout)["devices"]
    if not any(
        device["udid"] == udid and device.get("deviceTypeIdentifier", "").startswith("com.apple.CoreSimulator.SimDeviceType.iPhone")
        for runtime in devices.values() for device in runtime
    ):
        raise ValueError("Specify the UDID of a booted iPhone simulator")
    if output.exists():
        raise FileExistsError(f"Choose a new output directory. {output} already exists.")

    sim("install", udid, str(app))
    container = Path(sim("get_app_container", udid, BUNDLE_ID, "data").stdout.strip())
    receipt = container / "Library" / "Caches" / "my-screenshot-ready"
    config = json.loads((ROOT / "store.json").read_text(encoding="utf-8"))
    output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output.parent) as folder:
        temporary = Path(folder) / "candidate.png"
        stage = Path(folder) / "raw"
        stage.mkdir()
        try:
            for screen in config["screens"]:
                filename = screen["source"]
                scene = Path(filename).stem.split("-", 1)[1]
                capture_scene(udid, scene, receipt, stage / filename, temporary)
                print(f"Captured {filename}", flush=True)
            stage.rename(output)
        finally:
            sim("terminate", udid, BUNDLE_ID, check=False)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--udid", required=True)
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    try:
        capture(args.udid, args.app, args.output)
    except subprocess.CalledProcessError as error:
        parser.exit(1, error.stderr or str(error))
    except (OSError, ValueError, RuntimeError, subprocess.TimeoutExpired) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
