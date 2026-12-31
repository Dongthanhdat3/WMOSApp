"""Run from the product directory after signing the actual application."""
from pathlib import Path
from tempfile import TemporaryDirectory
from subprocess import run
import os
import plistlib
import sys

root = Path(__file__).resolve().parent
name = sys.argv[1]
app = Path.cwd() / (name + ".app")
info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
assert info['CFBundleName'] == name
identity = os.environ.get('CP_SIGN_IDENTITY', '-') if name == "Sixtwo Stash" else '-'
def command(*args):
    run(args, check=True)

with TemporaryDirectory(prefix="Sixtwo-") as tmp:
    # Only Finder's icon caption is blank. The executable, bundle, volume,
    # system dialogs and installed app retain meaningful names.
    wrapper = Path(tmp) / "\u2800.app"
    contents = wrapper / "Contents"
    for folder in ("MacOS","Resources","Helpers"):
        (contents / folder).mkdir(parents=True)
    metadata = {key: info[key] for key in ("CFBundleVersion", "CFBundleShortVersionString",
                "CFBundleIconFile", "CFBundlePackageType", "LSMinimumSystemVersion")}
    metadata.update(CFBundleIdentifier=info["CFBundleIdentifier"] + ".install",
                    CFBundleName="Cài đặt " + name, CFBundleDisplayName="Cài đặt " + name,
                    CFBundleExecutable="Install", LSUIElement=True, NSHighResolutionCapable=True)
    (contents / "Info.plist").write_bytes(plistlib.dumps(metadata))
    command("swiftc", "-parse-as-library", "-swift-version", "5", "-O",
            "-target","arm64-apple-macosx26.0", root / "Install.swift", "-o", contents / "MacOS/Install")
    command("ditto", app, contents / "Helpers" / app.name)
    icon = app / "Contents/Resources" / info["CFBundleIconFile"]
    command("ditto", icon, contents / "Resources" / icon.name)
    command("codesign", "--force", "--sign", identity, wrapper)
    command("codesign", "--verify", "--deep", "--strict", wrapper)
    background = {"Sixtwo Stash": "KeyStash.png", "Sixtwo Launch": "KeyLaunch.png"}[name]
    os.environ.update(SIXTWO_WRAPPER=str(wrapper), SIXTWO_ICON=str(icon), SIXTWO_BG=str(root / background))
    dmg = Path(tmp) / (name + ".dmg")
    # Finder's background alias can resolve against a mounted older release
    # with the same volume name and .background.tiff path.
    volume = f"{name} {info['CFBundleShortVersionString']}"
    command("dmgbuild", "-s", root / "dmg.py", volume, dmg)
    command("hdiutil", "verify", dmg)
    command("ditto", dmg, Path.cwd() / dmg.name)
