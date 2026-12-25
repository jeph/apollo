from __future__ import annotations

from typing import TYPE_CHECKING

import pytest

from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Iterator

    import sqlalchemy


@pytest.fixture
def engine(tmp_path: pathlib.Path) -> Iterator[sqlalchemy.Engine]:
    engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "apollo.db")
    try:
        sqlalchemy_db.initialize_schema(engine, now_ms=lambda: 0)
        yield engine
    finally:
        engine.dispose()
