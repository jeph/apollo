from __future__ import annotations

from typing import TYPE_CHECKING

import pytest

from apollo_plugin.chat import attachments, hermes_media

if TYPE_CHECKING:
    import pathlib


class TestMediaDeltaFilter:
    @pytest.mark.parametrize(
        ("text", "expected"),
        [
            ("SOCIAL MEDIA: trends", "SOCIAL MEDIA: trends"),
            ("MULTIMEDIA:/example", "MULTIMEDIA:/example"),
            (
                'See this\nMEDIA: "file:///tmp/test.png"\nAll done',
                "See this\n\nAll done",
            ),
            ("MEDIA:../one.pdf\nMEDIA:~/two.md\nDone", "\n\nDone"),
        ],
    )
    def test_should_hide_only_file_directives_across_chunk_boundaries(
        self, text: str, expected: str
    ) -> None:
        for split in range(len(text) + 1):
            stream = hermes_media.MediaDeltaFilter()
            assert stream(text[:split]) + stream(text[split:]) == expected
        assert "".join(map(hermes_media.MediaDeltaFilter(), text)) == expected


class TestVoiceMessages:
    def test_should_transcribe_only_a_single_uncaptioned_recording(self) -> None:
        recording = attachments.Upload("voice-123456.m4a", "audio/mp4", b"clip")
        song = attachments.Upload("song.m4a", "audio/mp4", b"clip")
        document = attachments.Upload("notes.txt", "text/plain", b"notes")

        assert hermes_media.is_voice_message((recording,), "")
        assert not hermes_media.is_voice_message((song,), "")
        assert not hermes_media.is_voice_message((recording,), "Please edit this")
        assert not hermes_media.is_voice_message((recording, document), "")


class TestOutboundMedia:
    def test_should_snapshot_the_validated_file_and_keep_only_the_display_name(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        path = tmp_path / "original.txt"
        path.write_bytes(b"available offline")
        upload = hermes_media.read_delivery(
            "/workspace/original.txt",
            "Résumé.txt",
            validate_path=lambda _: str(path),
            private_dir=tmp_path / "private",
        )
        path.unlink()
        assert upload == attachments.Upload(
            "Résumé.txt", "text/plain", b"available offline"
        )

    def test_should_refuse_policy_denials_and_private_plugin_files(
        self, tmp_path: pathlib.Path
    ) -> None:
        private_dir = tmp_path / "private"
        private_dir.mkdir()
        path = private_dir / "apollo.db"
        path.write_bytes(b"private")
        with pytest.raises(ValueError, match="cannot be delivered"):
            hermes_media.read_delivery(
                str(path),
                None,
                validate_path=lambda _: None,
                private_dir=tmp_path / "other",
            )
        with pytest.raises(ValueError, match="cannot be delivered"):
            hermes_media.read_delivery(
                str(path), "document.txt", validate_path=str, private_dir=private_dir
            )

    def test_should_refuse_private_plugin_files_reached_through_another_path(
        self, tmp_path: pathlib.Path
    ) -> None:
        private_dir = tmp_path / "private"
        nested = private_dir / "nested"
        nested.mkdir(parents=True)
        (nested / "secrets.json").write_bytes(b"private")
        alias = tmp_path / "alias"
        alias.symlink_to(private_dir, target_is_directory=True)

        with pytest.raises(ValueError, match="cannot be delivered"):
            hermes_media.read_delivery(
                str(alias / "nested" / "secrets.json"),
                None,
                validate_path=str,
                private_dir=private_dir,
            )

    def test_should_refuse_private_plugin_files_spelled_in_another_case(
        self, tmp_path: pathlib.Path
    ) -> None:
        private_dir = tmp_path / "private"
        private_dir.mkdir()
        (private_dir / "secrets.json").write_bytes(b"private")
        respelled = tmp_path / "PRIVATE" / "secrets.json"
        if not respelled.exists():
            pytest.skip("needs a case-insensitive file system")

        with pytest.raises(ValueError, match="cannot be delivered"):
            hermes_media.read_delivery(
                str(respelled), None, validate_path=str, private_dir=private_dir
            )

    def test_should_deliver_files_stored_beside_the_private_directory(
        self, tmp_path: pathlib.Path
    ) -> None:
        private_dir = tmp_path / "private"
        private_dir.mkdir()
        path = tmp_path / "private-notes.txt"
        path.write_bytes(b"notes")

        upload = hermes_media.read_delivery(
            str(path), None, validate_path=str, private_dir=private_dir
        )

        assert upload == attachments.Upload("private-notes.txt", "text/plain", b"notes")

    @pytest.mark.parametrize("size", [0, attachments.MAX_BYTES + 1])
    def test_should_refuse_invalid_file_sizes(
        self, tmp_path: pathlib.Path, size: int
    ) -> None:
        path = tmp_path / "document.bin"
        with path.open("wb") as file:
            file.truncate(size)
        with pytest.raises(ValueError, match="file or size"):
            hermes_media.read_delivery(
                str(path), None, validate_path=str, private_dir=tmp_path / "private"
            )

    def test_should_enforce_message_limits_across_separate_file_deliveries(
        self,
    ) -> None:
        last = attachments.Upload("last.txt", "text/plain", b"x")
        existing = attachments.Attachment(
            "old", "other.bin", "application/octet-stream", attachments.MAX_BYTES - 1
        )
        small = attachments.Attachment("tiny", "small.txt", "text/plain", 1)
        assert attachments.fits_message((last,), (existing,))
        assert not attachments.fits_message((last, last), (existing,))
        full = (small,) * attachments.MAX_COUNT
        assert attachments.fits_message((last,), full[:-1])
        assert not attachments.fits_message((last,), full)
