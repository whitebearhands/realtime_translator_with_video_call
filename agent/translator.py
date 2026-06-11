"""실시간 번역 봇.

방(beauty-room)에 'translator-bot' 으로 들어가 화자의 오디오 트랙을 구독하고,
Azure Speech Translation 으로 한국어 음성 → 일본어 텍스트로 번역해
자막을 데이터 메시지(topic='subtitle')로 방에 publish 한다.
"""

import asyncio
import json
import os

import azure.cognitiveservices.speech as speechsdk
import httpx
from dotenv import load_dotenv
from livekit import rtc

load_dotenv()

TOKEN_SERVER = os.getenv("TOKEN_SERVER", "http://localhost:3000")
ROOM = os.getenv("ROOM", "beauty-room")
SOURCE_LANG = os.getenv("SOURCE_LANG", "ko-KR")
TARGET_LANG = os.getenv("TARGET_LANG", "ja")

# Azure 가 요구하는 오디오 포맷. LiveKit AudioStream 이 이 포맷으로 리샘플해준다.
SAMPLE_RATE = 16000
NUM_CHANNELS = 1


async def fetch_token() -> tuple[str, str]:
    """token-server 에서 봇용 접속 토큰을 받는다."""
    async with httpx.AsyncClient() as client:
        res = await client.get(
            f"{TOKEN_SERVER}/token",
            params={"room": ROOM, "identity": "translator-bot", "name": "번역봇"},
        )
        res.raise_for_status()
        data = res.json()
    return data["url"], data["token"]


def build_recognizer() -> tuple[
    speechsdk.translation.TranslationRecognizer,
    speechsdk.audio.PushAudioInputStream,
]:
    """Azure 번역 인식기와 오디오 입력 스트림을 만든다."""
    key = os.environ["AZURE_SPEECH_KEY"]
    region = os.environ["AZURE_SPEECH_REGION"]

    config = speechsdk.translation.SpeechTranslationConfig(
        subscription=key, region=region
    )
    config.speech_recognition_language = SOURCE_LANG
    config.add_target_language(TARGET_LANG)

    fmt = speechsdk.audio.AudioStreamFormat(
        samples_per_second=SAMPLE_RATE, bits_per_sample=16, channels=NUM_CHANNELS
    )
    push_stream = speechsdk.audio.PushAudioInputStream(fmt)
    audio_config = speechsdk.audio.AudioConfig(stream=push_stream)

    recognizer = speechsdk.translation.TranslationRecognizer(
        translation_config=config, audio_config=audio_config
    )
    return recognizer, push_stream


async def read_audio_into(
    track: rtc.Track, push_stream: speechsdk.audio.PushAudioInputStream
) -> None:
    """구독한 오디오 트랙 프레임을 16kHz/mono 로 받아 Azure 로 흘려보낸다."""
    audio_stream = rtc.AudioStream(
        track, sample_rate=SAMPLE_RATE, num_channels=NUM_CHANNELS
    )
    async for event in audio_stream:
        push_stream.write(bytes(event.frame.data))


async def main() -> None:
    url, token = await fetch_token()
    recognizer, push_stream = build_recognizer()
    room = rtc.Room()
    loop = asyncio.get_running_loop()

    def publish_subtitle(text: str, is_final: bool) -> None:
        payload = json.dumps(
            {"text": text, "isFinal": is_final, "lang": TARGET_LANG}
        ).encode("utf-8")
        # Azure 콜백은 다른 스레드에서 실행되므로 이벤트 루프로 넘긴다.
        asyncio.run_coroutine_threadsafe(
            room.local_participant.publish_data(payload, topic="subtitle"), loop
        )

    def on_recognizing(evt: speechsdk.translation.TranslationRecognitionEventArgs) -> None:
        text = evt.result.translations.get(TARGET_LANG, "")
        if text:
            print(f"[중간] {text}")
            publish_subtitle(text, False)

    def on_recognized(evt: speechsdk.translation.TranslationRecognitionEventArgs) -> None:
        text = evt.result.translations.get(TARGET_LANG, "")
        if text:
            print(f"[확정] {text}")
            publish_subtitle(text, True)

    recognizer.recognizing.connect(on_recognizing)
    recognizer.recognized.connect(on_recognized)
    recognizer.start_continuous_recognition_async()

    @room.on("track_subscribed")
    def _on_track_subscribed(
        track: rtc.Track,
        publication: rtc.RemoteTrackPublication,
        participant: rtc.RemoteParticipant,
    ) -> None:
        if track.kind == rtc.TrackKind.KIND_AUDIO:
            print(f"오디오 트랙 구독: {participant.identity}")
            asyncio.create_task(read_audio_into(track, push_stream))

    await room.connect(url, token)
    print(f"translator-bot 입장 완료 ({ROOM}). 화자 오디오 대기 중...")
    await asyncio.Event().wait()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        print("\n종료")
