"""Runs inside the VM. Gives it a made-up microphone and speaker.

The microphone hears what is played into it.
"""
# ruff: noqa: INP001 -- the VM gets this file alone

from __future__ import annotations

import ctypes
import hashlib
import pathlib
import subprocess
import sys
import tempfile
import time

_DRIVERS = pathlib.Path("/Library/Audio/Plug-Ins/HAL")
_PACKAGES = {
    "BlackHole2ch": "57b540f27a3e29c37e310e01bee0fdfab76733087e47f997ef9dccf851400dcf",
    "BlackHole16ch": "57254e2f76cd40db7f3f715238b1a2cb2bd08819d38abf4087f2944f71a3641a",
}
_PACKAGE_URL = "https://existential.audio/downloads/{}-0.7.1.pkg"
MICROPHONE = "BlackHole2ch_UID"
SPEAKER = "BlackHole16ch_UID"
_START_SECONDS = 30.0
_FRAMEWORK = "/System/Library/Frameworks/{0}.framework/{0}"
_UTF8 = 0x08000100
_SYSTEM = 1

_Number = ctypes.c_uint32


class _Address(ctypes.Structure):
    _fields_ = (("selector", _Number), ("scope", _Number), ("element", _Number))


def _address(selector: str, scope: str = "glob") -> _Address:
    codes = (int.from_bytes(code.encode(), "big") for code in (selector, scope))
    return _Address(*codes, 0)


class _CoreAudio:
    def __init__(self) -> None:
        self._audio = ctypes.CDLL(_FRAMEWORK.format("CoreAudio"))
        self._foundation = ctypes.CDLL(_FRAMEWORK.format("CoreFoundation"))
        self._foundation.CFStringCreateWithCString.restype = ctypes.c_void_p
        self._foundation.CFStringCreateWithCString.argtypes = [
            ctypes.c_void_p,
            ctypes.c_char_p,
            _Number,
        ]

    def find(self, uid: str) -> int | None:
        name = ctypes.c_void_p(
            self._foundation.CFStringCreateWithCString(None, uid.encode(), _UTF8)
        )
        device = _Number()
        size = _Number(ctypes.sizeof(device))
        self._audio.AudioObjectGetPropertyData(
            _SYSTEM,
            ctypes.byref(_address("uidd")),
            ctypes.sizeof(name),
            ctypes.byref(name),
            ctypes.byref(size),
            ctypes.byref(device),
        )
        return device.value or None

    def microphones(self) -> set[int]:
        address = _address("dev#")
        size = self._size(_SYSTEM, address)
        devices = (_Number * (size.value // ctypes.sizeof(_Number)))()
        self._read(address, size, devices)
        inputs = _address("stm#", "inpt")
        return {device for device in devices if self._size(device, inputs).value}

    def make_default(self, selector: str, device: int) -> None:
        address = _address(selector)
        current = _Number()
        self._read(address, _Number(ctypes.sizeof(current)), current)
        # Setting it again could interrupt an app that records.
        if current.value == device:
            return
        chosen = _Number(device)
        status = self._audio.AudioObjectSetPropertyData(
            _SYSTEM,
            ctypes.byref(address),
            0,
            None,
            ctypes.sizeof(chosen),
            ctypes.byref(chosen),
        )
        if status != 0:
            sys.exit(f"macOS refused the sound device ({status}).")

    def _size(self, device: int, address: _Address) -> ctypes.c_uint32:
        size = _Number()
        self._audio.AudioObjectGetPropertyDataSize(
            device, ctypes.byref(address), 0, None, ctypes.byref(size)
        )
        return size

    def _read(
        self,
        address: _Address,
        size: ctypes.c_uint32,
        value: ctypes.c_uint32 | ctypes.Array[ctypes.c_uint32],
    ) -> None:
        self._audio.AudioObjectGetPropertyData(
            _SYSTEM,
            ctypes.byref(address),
            0,
            None,
            ctypes.byref(size),
            ctypes.byref(value),
        )


def refusal(
    *, is_vm: bool, microphones: set[int], made_up: set[int | None]
) -> str | None:
    if not is_vm:
        return "This only runs inside a VM."
    if microphones - made_up:
        return "This VM hears your real microphone. Run 'mac down' and 'mac up' first."
    return None


def _is_vm() -> bool:
    answer = ctypes.c_int32()
    size = ctypes.c_size_t(ctypes.sizeof(answer))
    status = ctypes.CDLL(None).sysctlbyname(
        b"kern.hv_vmm_present", ctypes.byref(answer), ctypes.byref(size), None, 0
    )
    return bool(status == 0 and answer.value == 1)


def _install(name: str, checksum: str) -> None:
    with tempfile.TemporaryDirectory() as folder:
        package = pathlib.Path(folder) / f"{name}.pkg"
        # The site turns Python's own downloader away.
        _run("curl", "-fsSL", "-m", "60", "-o", package, _PACKAGE_URL.format(name))
        if hashlib.sha256(package.read_bytes()).hexdigest() != checksum:
            sys.exit(f"{name} is not the expected download.")
        _run("sudo", "-n", "installer", "-pkg", package, "-target", "/")


def _run(*argv: str | pathlib.Path) -> None:
    completed = subprocess.run(  # noqa: S603 -- argv is built above, without a shell
        argv, check=False, stdout=subprocess.DEVNULL
    )
    if completed.returncode != 0:
        sys.exit(f"{argv[0]} failed.")


def _wait_for(audio: _CoreAudio, uid: str) -> int:
    deadline = time.monotonic() + _START_SECONDS
    while time.monotonic() < deadline:
        device = audio.find(uid)
        if device is not None:
            return device
        time.sleep(0.5)
    return sys.exit(f"The sound device {uid} did not appear.")


def main() -> None:
    audio = _CoreAudio()
    made_up = set(map(audio.find, (MICROPHONE, SPEAKER)))
    reason = refusal(is_vm=_is_vm(), microphones=audio.microphones(), made_up=made_up)
    if reason is not None:
        sys.exit(reason)
    missing = [name for name in _PACKAGES if not (_DRIVERS / f"{name}.driver").exists()]
    for name in missing:
        _install(name, _PACKAGES[name])
    if missing:
        _run("sudo", "-n", "killall", "coreaudiod")
    audio.make_default("dIn ", _wait_for(audio, MICROPHONE))
    speaker = _wait_for(audio, SPEAKER)
    for selector in ("dOut", "sOut"):
        audio.make_default(selector, speaker)


if __name__ == "__main__":
    main()
