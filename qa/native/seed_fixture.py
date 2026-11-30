"""One known public PNG, one QA-only add-only Photos client, one throwaway iPhone."""
import hashlib
import os
from pathlib import Path
import plistlib
import shutil
import subprocess as sp
import time

def seed(device, tmp, checked_install):
    if not (os.getenv("GITHUB_REPOSITORY") == "frost831/poolens" and
            os.getenv("RUNNER_ENVIRONMENT") == "github-hosted" and
            os.getenv("CASE") == "gallery" and device == os.environ["COLD"]):
        raise RuntimeError("not the isolated public-fixture CI device")
    def call(*args, timeout=60):
        return sp.check_output([str(x) for x in args], timeout=timeout).decode().strip()
    fixture=Path("ios/Assets.xcassets/AppIcon.appiconset/Icon-20@2x.png")
    if hashlib.sha256(fixture.read_bytes()).hexdigest()!="99f824c6e41d565b9305a67629817d5b4c14667c160b996c4c9c0eb6f9684800":
        raise RuntimeError("unexpected public test photo")
    identifier="com.splashlens.qa.fixturewriter"
    package=tmp/"FixtureWriter.app"
    package.mkdir()
    shutil.copyfile(fixture,package/"public-fixture.png")
    (package/"Info.plist").write_bytes(plistlib.dumps(dict(CFBundleIdentifier=identifier,
        CFBundleExecutable="FixtureWriter",CFBundleName="Field Tools QA Fixture",CFBundlePackageType="APPL",
        CFBundleInfoDictionaryVersion="6.0",CFBundleVersion="1",CFBundleShortVersionString="1.0",
        CFBundleSupportedPlatforms=["iPhoneSimulator"],UIDeviceFamily=[1],LSRequiresIPhoneOS=True,
        MinimumOSVersion="17.0", NSPhotoLibraryAddUsageDescription="Add one public test icon on this disposable simulator.")))
    sdk=call("xcrun","--sdk","iphonesimulator","--show-sdk-path")
    call("xcrun","--sdk","iphonesimulator","clang","-target","arm64-apple-ios17.0-simulator",
         "-isysroot",sdk,"-fobjc-arc","qa/native/FixtureWriter.m","-framework","UIKit","-framework","Photos",
         "-framework","Foundation","-o",package/"FixtureWriter")
    call("codesign","--sign","-","--timestamp=none",package)
    checked_install(device,package,identifier)
    data=Path(call("xcrun","simctl","get_app_container",device,identifier,"data")).resolve(strict=True)
    if device not in data.parts or data.parent.name!="Application":
        raise RuntimeError("unexpected disposable helper container")
    marker=data/"tmp"/"add-only-result"
    if marker.exists(): raise RuntimeError("reused fixture helper")
    call("xcrun","simctl","privacy",device,"grant","photos-add",identifier)
    call("xcrun","simctl","launch",device,identifier)
    for _ in range(90):
        if marker.is_file():
            if marker.read_bytes()!=b"inserted": raise RuntimeError("Photos did not commit the fixture")
            return
        time.sleep(1)
    raise RuntimeError("no Photos completion receipt from disposable helper")
