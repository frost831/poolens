"""Fail closed on an unexpected device archive; print/persist no credentials."""
import hashlib
import json
import os
import pathlib
import plistlib
import re
import subprocess
import sys


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def sha(p):
    h = hashlib.sha256()
    with p.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def plist(p):
    with p.open("rb") as f:
        return plistlib.load(f)


def uuid(path):
    out = subprocess.check_output(["xcrun", "dwarfdump", "--uuid", str(path)], text=True, timeout=30)
    ids = re.findall(r"^UUID: ([0-9A-Fa-f-]{36}) \(arm64\) ", out, re.M)
    require(len(ids) == 1 and len(out.splitlines()) == 1, "expected one arm64 slice")
    return ids[0].upper()


def inspect(archive, version, build):
    require(archive.is_dir() and archive.resolve() == archive, "archive not a plain absolute directory")
    files = list(archive.rglob("*"))
    require(all(not p.is_symlink() for p in files), "unexpected symlink; inspect before import")
    props = plist(archive / "Info.plist")["ApplicationProperties"]
    app = archive / "Products/Applications/SplashLens.app"
    require(props["ApplicationPath"] == "Applications/SplashLens.app", "wrong archive product")
    info = plist(app / "Info.plist")
    for k, v in (("CFBundleIdentifier", "com.splashlens.app"), ("CFBundleShortVersionString", version), ("CFBundleVersion", build)):
        require(info[k] == v and props[k] == v, "archive/app identity mismatch: " + k)
    require(info["UIDeviceFamily"] == [1] and info["CFBundleSupportedPlatforms"] == ["iPhoneOS"], "not an iPhone device application")
    require(info.get("CFBundleExecutable") == "SplashLens" and info.get("DTPlatformName") == "iphoneos", "unexpected platform/executable")
    require((app / "Assets.car").stat().st_size > 0, "missing compiled assets")
    require(any((app / "Base.lproj/LaunchScreen.storyboardc").rglob("*.nib")), "missing compiled launch screen")
    require(not any(p.name in {"embedded.mobileprovision", "_CodeSignature"} for p in files), "signed or provisioned input")
    require(not any(p.suffix in {".appex", ".dylib"} or (p.suffix == ".app" and p != app) for p in files), "unexpected extension, nested app or SwiftSupport requirement")
    for key in ["NSCameraUsageDescription", "NSPhotoLibraryUsageDescription"]:
        require(isinstance(info.get(key), str) and info[key].strip(), "missing purpose string: " + key)
    binfile = app / "SplashLens"
    syms = archive / "dSYMs/SplashLens.app.dSYM/Contents/Resources/DWARF/SplashLens"
    app_id = uuid(binfile)
    require(uuid(syms) == app_id, "debug symbols do not match the executable")
    return {"bundle": info["CFBundleIdentifier"], "version": version, "build": build,
            "sdk": info.get("DTSDKName"), "xcodeBuild": info.get("DTXcodeBuild"), "uuid": app_id,
            "executableSha256": sha(binfile), "dwarfSha256": sha(syms),
            "privacyManifestPaths": sorted(str(p.relative_to(app)) for p in app.rglob("PrivacyInfo.xcprivacy")),
            "frameworks": sorted(str(p.relative_to(app)) for p in app.rglob("*.framework")),
            "totalBytes": sum(p.stat().st_size for p in files if p.is_file()),
            "fileHashes": {str(p.relative_to(archive)): sha(p) for p in sorted(files) if p.is_file()}}


if __name__ == "__main__":
    archive, source, destination = sys.argv[1:]
    require(source == "df26c0751f1ce9b934d2fa8cca8e2e8573f9cde7", "unapproved source")
    result = inspect(pathlib.Path(archive), "1.0.12", "20")
    require(result["privacyManifestPaths"] == ["PrivacyInfo.xcprivacy"], "missing or unexpected app privacy manifest")
    bundled = plist(pathlib.Path(archive) / "Products/Applications/SplashLens.app/PrivacyInfo.xcprivacy")
    require(bundled == plist(pathlib.Path("ios/SplashLens/PrivacyInfo.xcprivacy")), "privacy manifest does not match reviewed source")
    with open(destination, "x") as f:
        json.dump({"source": source, "unsigned": True, **result}, f, indent=2)
        f.write("\n")
