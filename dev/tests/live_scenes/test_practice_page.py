from __future__ import annotations

import httpx

from apollo_dev.live_scenes import practice_page


def test_should_keep_what_the_page_reports_in_order_until_told_to_forget() -> None:
    click = {"what": "click", "on": "first"}
    typed = {"what": "typed", "text": "Grüße 👋🏽"}
    with practice_page.PracticePage() as page:
        url = f"http://127.0.0.1:{page.port}"

        shown = httpx.get(f"{url}/linked")
        httpx.post(f"{url}/reports", json=click)
        httpx.post(f"{url}/reports", json=typed)
        reported = page.reports()
        page.forget()

        assert "Practice page" in shown.text
        assert reported == (click, typed)
        assert page.reports() == ()
