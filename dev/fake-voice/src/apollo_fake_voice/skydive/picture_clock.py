from __future__ import annotations

from typing import TYPE_CHECKING, cast, override

from aiortc import mediastreams, rtcrtpreceiver, rtp

if TYPE_CHECKING:
    from aiortc import jitterbuffer, rtcrtpparameters

_RTP_TIMES = 1 << 32
_MS_PER_SECOND = 1_000


def dated(receiver: rtcrtpreceiver.RTCRtpReceiver) -> DatedReceiver:
    """Change a receiver afterwards, because aiortc always creates its own."""
    receiver.__class__ = DatedReceiver
    return cast("DatedReceiver", receiver)


def ntp_ms(rtp_time: int, report: rtp.RtcpSenderInfo) -> int:
    ahead = (rtp_time - report.rtp_timestamp) % _RTP_TIMES
    since_report = ahead - _RTP_TIMES if ahead >= _RTP_TIMES // 2 else ahead
    since_report_ms = since_report * _MS_PER_SECOND / mediastreams.VIDEO_CLOCK_RATE
    return (report.ntp_timestamp * _MS_PER_SECOND >> 32) + round(since_report_ms)


class DatedReceiver(rtcrtpreceiver.RTCRtpReceiver):
    """Tells when a picture was taken by the sender's clock, as Skydive does.

    aiortc reads the sender's reports but doesn't pass them on.
    """

    _first_rtp_time = 0
    _report: rtp.RtcpSenderInfo | None = None

    def taken_ntp_ms(self, pts: int) -> int | None:
        if self._report is None:
            return None
        return ntp_ms(pts + self._first_rtp_time, self._report)

    @override
    async def _handle_rtcp_packet(self, packet: rtp.AnyRtcpPacket) -> None:
        if isinstance(packet, rtp.RtcpSrPacket):
            self._report = packet.sender_info
        await super()._handle_rtcp_packet(packet)

    @override
    async def _handle_encoded_frames(
        self,
        codec: rtcrtpparameters.RTCRtpCodecParameters,
        media_ssrc: int,
        encoded_frames: list[jitterbuffer.JitterFrame],
        pli_flag: bool,
    ) -> None:
        # Android's WebRTC pads the stream to measure the connection. A frame of
        # nothing but padding would tell the decoder that the video is over.
        frames = [frame for frame in encoded_frames if frame.data]
        rtp_times = [frame.timestamp for frame in frames]
        await super()._handle_encoded_frames(
            codec, media_ssrc, frames, pli_flag=pli_flag
        )
        for rtp_time, frame in zip(rtp_times, frames, strict=True):
            if frame.timestamp != rtp_time:
                self._first_rtp_time = rtp_time - frame.timestamp
