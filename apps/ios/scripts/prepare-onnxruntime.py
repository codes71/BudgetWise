#!/usr/bin/env python3
"""Install Microsoft's pinned native framework for the Xcode project."""
import fcntl
import hashlib
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path

VERSION = "1.24.2"
PACKAGE_SHA256 = "782564d3d68e87269ea1812cc94710ad06fe014faf093f01a6f89d0bd58719d3"
PACKAGE_URL = (
    f"https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/{VERSION}/"
    f"microsoft.ml.onnxruntime.{VERSION}.nupkg"
)
DEPENDENCIES = Path(__file__).resolve().parents[1] / ".native-dependencies"
DESTINATION = DEPENDENCIES / VERSION
FRAMEWORK = "onnxruntime.xcframework"


def framework_is_complete(directory):
    framework = directory / FRAMEWORK
    slices = ("ios-arm64", "ios-arm64_x86_64-simulator")
    required = ("Info.plist", "onnxruntime", "Headers/onnxruntime_c_api.h", "Headers/onnxruntime_cxx_api.h")
    return (framework / "Info.plist").is_file() and all(
        (framework / architecture / "onnxruntime.framework" / entry).is_file()
        for architecture in slices for entry in required
    )


def prepare():
    DEPENDENCIES.mkdir(exist_ok=True)
    with (DEPENDENCIES / "install.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        marker = DESTINATION / "package.sha256"
        if (
            marker.is_file()
            and marker.read_bytes().strip() == PACKAGE_SHA256.encode()
            and framework_is_complete(DESTINATION)
        ):
            return
        with tempfile.TemporaryDirectory(dir=DEPENDENCIES) as directory:
            temp = Path(directory)
            package = temp / "runtime.nupkg"
            subprocess.run(
                ["/usr/bin/curl", "--fail", "--silent", "--show-error", "--location",
                 "--proto", "=https", "--proto-redir", "=https", "--retry", "3",
                 "--output", str(package), PACKAGE_URL], check=True
            )
            digest = hashlib.sha256()
            with package.open("rb") as source:
                for block in iter(lambda: source.read(1024 * 1024), b""):
                    digest.update(block)
            if digest.hexdigest() != PACKAGE_SHA256:
                raise SystemExit("Microsoft.ML.OnnxRuntime package SHA-256 mismatch")
            archive = temp / "framework.zip"
            with zipfile.ZipFile(package) as outer, outer.open(f"runtimes/ios/native/{FRAMEWORK}.zip") as source:
                with archive.open("wb") as target:
                    shutil.copyfileobj(source, target)
            staging = temp / "staging"
            subprocess.run(["/usr/bin/ditto", "-x", "-k", str(archive), str(staging)], check=True)
            if not framework_is_complete(staging):
                raise SystemExit("Microsoft.ML.OnnxRuntime archive is missing required iOS framework files")
            (staging / "package.sha256").write_text(PACKAGE_SHA256 + "\n")
            if DESTINATION.exists():
                DESTINATION.rename(temp / "incomplete")
            staging.rename(DESTINATION)
            print(f"Prepared Microsoft ONNX Runtime {VERSION}")


if __name__ == "__main__":
    prepare()
