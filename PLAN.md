# 실시간 번역 영상통화 — 기획서

## 1. 목표
- **앱(모바일, Flutter)**: 카메라+마이크 영상통화 송출.
- **웹(Flutter Web)**: 앱의 영상/음성을 수신·재생하면서, 말하는 내용을 **실시간 번역 자막**으로 표시.
- 우선 1:1 단방향 번역(앱 화자 → 웹 시청자) POC부터.

## 2. 확정 스택
| 영역 | 선택 | 이유 |
|------|------|------|
| 미디어 전송 | **LiveKit** (Cloud 무료 티어 또는 self-host) | Flutter/Web SDK 우수, 서버 Agent 프레임워크 |
| STT + 번역 | **Azure Speech Service** | 음성→번역텍스트 단일 스트리밍 API, 저지연 |
| 웹 | **Flutter Web** | 앱과 코드 재사용 |
| 번역 처리 위치 | **서버(LiveKit Agent)** | API 키 클라이언트 비노출, 견고 |

## 3. 아키텍처

```
[Flutter 앱]                [LiveKit 서버]              [Flutter Web]
 카메라+마이크 ──(WebRTC)──► Room ──(WebRTC)────────────► 영상/음성 재생
                              │  ▲                          ▲
                              │  │ (오디오 트랙 구독)        │ (자막 텍스트 수신)
                              ▼  │                          │
                      [번역 Agent (Python)]                 │
                       Azure Speech Translation             │
                       → 번역 텍스트 ──(Transcription/Data)─┘

[Token 서버 (Node 또는 Python)]
 - 앱/웹에 LiveKit 접속 토큰 발급 (API Secret 보관)
 - Azure 키는 Agent만 사용
```

**핵심 설계 결정**
- 영상/음성은 WebRTC로 흐르고, **자막은 텍스트로 별도 전송**(LiveKit Transcription API 또는 Data Message). 영상에 자막을 굽지 않음 → 저지연 + 웹에서 자유 렌더링.
- 번역 Agent는 Room에 "봇 참가자"로 들어가 화자의 오디오 트랙만 구독.

## 4. 컴포넌트 (4개)
1. **token-server** — LiveKit 접속 토큰 발급. (Node.js/Express 권장, 작음)
2. **app** (Flutter 모바일) — `livekit_client`로 카메라+마이크 publish.
3. **web** (Flutter Web) — Room 구독, 영상 재생 + 자막 오버레이 렌더링.
4. **agent** (Python) — `livekit-agents` + Azure Speech SDK. 오디오 프레임 → 16kHz mono 리샘플 → Azure `TranslationRecognizer` PushStream → 번역 결과를 Room에 publish.

## 5. 핵심 기술 리스크
- **오디오 포맷 정합**: LiveKit `rtc.AudioFrame` → Azure가 요구하는 16kHz/mono/16-bit PCM 리샘플링. (Agent의 핵심 난이도)
- **partial vs final 결과**: Azure는 중간(recognizing) / 확정(recognized) 이벤트를 줌. 자막은 중간결과로 빠르게 갱신, 확정시 고정.
- **지연(latency)**: 미디어 + STT + 번역 합산. 목표 1.5~2.5초 이내 체감.
- **언어 설정**: 화자 원본어(source) + 시청자 목표어(target) 선택 UI.

## 6. 마일스톤
- **M1 — 생짜 영상통화**: app publish → web subscribe, 자막 없이 영상/음성만. (LiveKit 검증)
- **M2 — Token 서버**: 클라이언트가 토큰 받아 접속.
- **M3 — Agent STT**: Agent가 오디오 받아 Azure로 인식, 로그에 번역문 출력.
- **M4 — 자막 렌더링**: Agent가 번역문을 Room에 publish, 웹이 오버레이로 표시.
- **M5 — 폴리시**: partial/final 처리, 언어 선택 UI, 지연 튜닝.

## 7. 사전 준비물 (계정/키)
- LiveKit Cloud 계정 (API Key/Secret) — 또는 Docker로 self-host.
- Azure Speech 리소스 (Key + Region).
- Flutter SDK, Node.js, Python 3.10+.

## 8. 양방향(Bidirectional) 번역 확장 설계

현재 POC 는 **단방향**(앱 화자 ko → 웹 시청자 자막)이다. 둘 다 말하고 둘 다
상대 발화를 자기 언어 자막으로 보는 **양방향**으로 가려면 아래가 필요하다.

**(1) 양쪽 모두 풀 통화 참가자**
지금은 웹 시청자가 publish 를 안 한다. 양방향에선 양쪽 모두 카메라+마이크를
publish 하고 서로 구독하는 **대칭 피어**가 된다. → `kIsWeb` UI 분기를 없애고
양쪽 동일한 "통화 화면"(상대 영상 위 자막 오버레이 + 본인 PiP).

**(2) 참가자별 "말하는 언어" 선언**
각 참가자가 입장 시 자신의 발화 언어를 지정한다(토큰 metadata 또는 입장 직후
데이터 메시지). 예: A=`ko-KR`, B=`ja-JP`. → 미뤄둔 **언어 선택 UI** 와 직결.

**(3) Agent: 화자마다 recognizer 분리**
Agent 가 각 화자의 오디오 트랙을 따로 구독해, 화자별로 `TranslationRecognizer`
인스턴스를 운영한다.
- A 오디오 → recognizer(source=`ko-KR`, target=상대 B 언어=`ja`)
- B 오디오 → recognizer(source=`ja-JP`, target=상대 A 언어=`ko`)
즉 화자 수만큼 `AudioStream` + recognizer. participant connected/disconnected
이벤트로 생성·정리하고, **참가자→언어 매핑 테이블**을 유지한다.

**(4) 자막 라우팅 — 화자 본인 말고 상대에게만**
번역 자막은 말한 사람이 아니라 **상대방에게만** 보여야 한다.
- 권장: `publish_data(payload, destination_identities=[상대_identity], topic='subtitle')`
  — Agent 가 수신자를 지정해 보냄. 클라는 받은 걸 그대로 표시.
- 대안: 브로드캐스트 + 페이로드에 `{speaker, text}`; 클라는 `speaker != 본인`일
  때만 표시. (구현 단순하나 불필요한 트래픽)

**(5) 언어 감지: 수동 vs 자동**
- 수동(권장, POC): 입장 시 언어 선택. 단순/저지연.
- 자동: Azure 연속 언어 감지(continuous LID)로 source 자동 추정 가능하나
  지연·복잡도가 올라간다.

**(6) N명(>2) 확장**
화자당 STT 는 1회만 하고, `add_target_language()` 로 **여러 target 을 동시에** 받은
뒤 수신자 언어별로 라우팅하면 효율적이다(화자×수신자 조합 폭발 회피).

> 규모: (1)(2)(4) 클라이언트 + (3) Agent 멀티 recognizer 로, 대략 반나절~1일.
