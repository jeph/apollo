from __future__ import annotations

import asyncio
import importlib
from typing import TYPE_CHECKING, TypedDict, Unpack

from apollo_plugin.inbox import domain

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping, Sequence


class _SenderOptions(TypedDict, total=False):
    force_document: bool
    notify: bool


class StandaloneInboxSender:
    def __init__(self, save: Callable[[str], domain.InboxCard]) -> None:
        self._save = save

    async def __call__(
        self,
        platform_config: object,
        chat_id: str,
        message: str,
        *,
        thread_id: str | None = None,
        media_files: Sequence[tuple[str, bool]] | None = None,
        **_options: Unpack[_SenderOptions],
    ) -> dict[str, object]:
        del platform_config
        if chat_id != domain.INBOX_CHAT_ID or thread_id is not None:
            return {"error": "Apollo standalone delivery requires the home inbox"}
        if media_files is not None and media_files:
            return {"error": "Apollo inbox does not support attachments"}
        if not message.strip():
            return {"error": "Apollo inbox requires nonblank text"}
        try:
            card = await asyncio.to_thread(self._save, message)
        except (OSError, domain.InboxUnavailableError):
            return {"error": "Could not save the Apollo inbox message"}
        return {"success": True, "message_id": str(card.card_id)}


def without_card_quote(content: str, card: domain.InboxCard) -> str:
    reply_context = importlib.import_module("gateway.inbound_reply_context")
    pointer = reply_context.reply_pointer(card.raw_content or card.content)
    return content.removeprefix(f"{pointer}\n\n")


def _cron_job_id(metadata: Mapping[str, object] | None) -> str | None:
    job_id = metadata.get("job_id") if metadata is not None else None
    return job_id if isinstance(job_id, str) and job_id.strip() else None


def cron_title(metadata: Mapping[str, object] | None) -> str | None:
    job_id = _cron_job_id(metadata)
    if job_id is None:
        return None
    try:
        jobs = importlib.import_module("cron.jobs")
        job = jobs.get_job(job_id)
    except (ImportError, OSError, RuntimeError):
        return None
    name: object = job.get("name") if job is not None else None
    if not isinstance(name, str):
        return None
    return str.strip(name) or None


def unwrap_cron_response(content: str, metadata: Mapping[str, object] | None) -> str:
    job_id = _cron_job_id(metadata)
    prefix = "Cronjob Response: "
    if job_id is None or not content.startswith(prefix):
        return content
    marker = f"\n(job_id: {job_id})\n-------------\n\n"
    marker_start = content.find(marker, len(prefix))
    if marker_start == -1:
        return content
    name = content[len(prefix) : marker_start]
    footer = (
        "\n\nTo stop or manage this job, send me a new message "
        f'(e.g. "stop reminder {name}").'
    )
    body_start = marker_start + len(marker)
    if not content.endswith(footer, body_start):
        return content
    return content[body_start : -len(footer)]
