from __future__ import annotations

from typing import TYPE_CHECKING

import pydantic

from apollo_dev.pip import cost_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Iterable, Sequence

_REPORT = pydantic.TypeAdapter(cost_domain.Report)


def load(path: pathlib.Path) -> cost_domain.Report:
    try:
        return _REPORT.validate_json(path.read_bytes())
    except (OSError, pydantic.ValidationError) as error:
        msg = f"{str(path)!r} has no costs of Pip: {error}"
        raise cost_domain.NotComparableError(msg) from error


def save(report: cost_domain.Report, path: pathlib.Path) -> None:
    path.write_bytes(_REPORT.dump_json(report, indent=2) + b"\n")


def costs(report: cost_domain.Report) -> str:
    rows = [
        (
            situation,
            *(
                _spread(cost_domain.spread(samples, metric))
                for metric in cost_domain.METRICS
            ),
            f"{max(sample.host_load for sample in samples):.0f}",
        )
        for situation, samples in report.situations.items()
    ]
    titles = [metric.title for metric in cost_domain.METRICS]
    return "\n".join((*_table([("", *titles, "highest load"), *rows]), "", _trust()))


def changes(comparisons: Sequence[cost_domain.Comparison]) -> str:
    rows = [
        (
            item.situation,
            item.metric.title,
            _spread(item.before),
            _spread(item.after),
            item.verdict,
        )
        for item in comparisons
        if item.before is not None or item.after is not None
    ]
    counts = ", ".join(
        f"{sum(row[-1] == verdict for row in rows)} {verdict}"
        for verdict in ("equal", "worse", "better", "unclear")
    )
    header = ("", "", "before", "after", "")
    return "\n".join((*_table([header, *rows]), "", counts, "", _trust()))


def _spread(spread: cost_domain.Spread | None) -> str:
    if spread is None:
        return "-"
    return f"{spread.median:.4g} ({spread.low:.4g} to {spread.high:.4g})"


def _table(rows: Sequence[Sequence[str]]) -> Iterable[str]:
    widths = [max(map(len, column)) for column in zip(*rows, strict=True)]
    for row in rows:
        cells = (cell.ljust(width) for cell, width in zip(row, widths, strict=True))
        yield "  ".join(cells).rstrip()


def _trust() -> str:
    return "\n".join(
        (
            "Median (lowest to highest). On an emulator these are:",
            *(f"  {metric.title}: {metric.trust}." for metric in cost_domain.METRICS),
            "An emulator says nothing about the battery.",
        )
    )
