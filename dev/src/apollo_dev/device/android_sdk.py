from __future__ import annotations

import dataclasses
import pathlib
import platform
from typing import TYPE_CHECKING

from apollo_dev.device import domain
from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    from collections.abc import Mapping

_SDK_VARIABLES = ("ANDROID_HOME", "ANDROID_SDK_ROOT")
_SDK_FOLDERS = ("Library/Android/sdk", "Android/Sdk")
_JAVA_HOMES = (
    "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home",
    "/Applications/Android Studio.app/Contents/jbr/Contents/Home",
)
_RUNNING_FOLDER = "avd/running"
_IMAGE_TAGS = ("google_apis_playstore", "google_apis")


@dataclasses.dataclass(frozen=True)
class AndroidSdk:
    root: pathlib.Path
    avd_home: pathlib.Path
    running_folder: pathlib.Path
    java_home: str | None

    @property
    def adb(self) -> str:
        return str(self.root / "platform-tools" / "adb")

    @property
    def emulator(self) -> str:
        return str(self.root / "emulator" / "emulator")

    @property
    def avdmanager(self) -> str:
        return str(self.root / "cmdline-tools" / "latest" / "bin" / "avdmanager")

    def running_file(self, pid: int) -> pathlib.Path:
        return self.running_folder / f"pid_{pid}.ini"

    def system_image(self, android: str) -> str:
        abi = "arm64-v8a" if platform.machine() in {"arm64", "aarch64"} else "x86_64"
        images = self.root / "system-images"
        versions = sorted(folder.name for folder in images.glob("android-*"))
        for version in versions:
            name = version.removeprefix("android-")
            if name != android and name.partition(".")[0] != android:
                continue
            for tag in _IMAGE_TAGS:
                if (images / version / tag / abi).is_dir():
                    return f"system-images;{version};{tag};{abi}"
        installed = ", ".join(name.removeprefix("android-") for name in versions)
        msg = (
            f"No Android {android} system image is installed for {abi}. "
            f"Installed: {installed or 'none'}. Add one with sdkmanager "
            f"'system-images;android-{android};{_IMAGE_TAGS[0]};{abi}'."
        )
        raise stack_domain.InvalidArgumentError(msg)


def locate(environ: Mapping[str, str], home: pathlib.Path) -> AndroidSdk:
    configured = [environ[name] for name in _SDK_VARIABLES if environ.get(name, "")]
    candidates = [
        *(pathlib.Path(path) for path in configured),
        *(home / folder for folder in _SDK_FOLDERS),
    ]
    root = next((path for path in candidates if path.is_dir()), None)
    if root is None:
        msg = "No Android SDK found. Set ANDROID_HOME to its folder."
        raise domain.DeviceError(msg)
    avd_home = environ.get("ANDROID_AVD_HOME", "")
    caches = environ.get("XDG_RUNTIME_DIR", "")
    java_homes = (environ.get("JAVA_HOME", ""), *_JAVA_HOMES)
    return AndroidSdk(
        root=root,
        avd_home=pathlib.Path(avd_home) if avd_home else home / ".android" / "avd",
        running_folder=(
            pathlib.Path(caches) if caches else home / "Library/Caches/TemporaryItems"
        )
        / _RUNNING_FOLDER,
        java_home=next(
            (path for path in java_homes if path and pathlib.Path(path).is_dir()),
            None,
        ),
    )
