from __future__ import annotations

from typing import TYPE_CHECKING

import pytest

from apollo_dev.device import adb_adapter
from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    import pathlib


class TestAdbDriver:
    def test_should_say_when_the_apk_was_never_built(
        self, tmp_path: pathlib.Path
    ) -> None:
        driver = adb_adapter.AdbDriver("adb")

        with pytest.raises(stack_domain.InvalidArgumentError, match="Build it first"):
            driver.install("emulator-5558", tmp_path / "missing.apk", should_grant=True)

    def test_should_refuse_to_save_into_a_folder_that_does_not_exist(
        self, tmp_path: pathlib.Path
    ) -> None:
        driver = adb_adapter.AdbDriver("adb")
        output = tmp_path / "missing" / "home"

        with pytest.raises(stack_domain.InvalidArgumentError, match="No folder"):
            driver.screenshot("emulator-5558", output)
        with pytest.raises(stack_domain.InvalidArgumentError, match="No folder"):
            driver.record("emulator-5558", output, 5)
