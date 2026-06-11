# Beauty — 실시간 번역 영상통화 POC

한국어로 말하면(앱) 일본어 자막으로 보여주는(웹) 실시간 번역 영상통화 테스트.

- **token-server/** — LiveKit 접속 토큰 발급 (Node.js)
- **client/** — Flutter. 모바일=송출자, 웹=시청자+자막
- **agent/** — Python. Azure Speech Translation 번역 봇 (M3~)

자세한 기획은 [PLAN.md](PLAN.md) 참고.

---

## M1·M2 실행 (생짜 영상통화)

### 1. 토큰 서버
```powershell
cd token-server
copy .env.example .env       # .env 에 LiveKit URL / API Key / Secret 입력
npm install                  # (이미 설치됨)
npm start                    # http://localhost:3000
```
LiveKit Cloud 콘솔(https://cloud.livekit.io)의 프로젝트에서 `URL`, `API Key`, `API Secret` 을 복사해 `.env` 에 넣으세요.

### 2. 웹 시청자 (Chrome)
```powershell
cd client
flutter run -d chrome
```
→ "입장" 버튼 클릭. localhost 토큰 서버로 자동 연결됩니다.

### 3. 모바일 송출자
- **Android 에뮬레이터**: `flutter run` → 토큰서버는 자동으로 `10.0.2.2:3000` 사용.
- **실제 단말**: PC의 LAN IP 로 토큰서버를 가리켜야 함:
  ```powershell
  flutter run --dart-define=TOKEN_SERVER=http://<PC의-LAN-IP>:3000
  ```
  (단말과 PC가 같은 Wi‑Fi 에 있어야 하고, 방화벽에서 3000 포트 허용 필요)

### 확인 포인트
같은 방(`beauty-room`)에 앱과 웹이 들어가면, **웹 화면에 앱 카메라 영상이 뜨고 소리가 들리면 M1 성공.** 자막은 아직 없음(M4에서 추가).

> 참고: 웹에서 카메라/마이크는 `localhost` 또는 `https` 에서만 권한 허용됩니다. `flutter run -d chrome` 은 localhost 라 정상 동작합니다.

---

## M3·M4 실행 (실시간 번역 자막)

번역봇이 방에 들어가 한국어 음성을 일본어 자막으로 변환해 웹에 전송합니다.

```powershell
cd agent
copy .env.example .env       # AZURE_SPEECH_KEY / AZURE_SPEECH_REGION 입력
# (가상환경은 이미 .venv 에 설치됨)
.venv\Scripts\python.exe translator.py
```

Azure Portal → Speech service 리소스에서 `KEY` 와 `Region`(예: `koreacentral`)을 복사해 `.env` 에 넣으세요.

### 전체 테스트 순서
1. `token-server` 실행 (M2)
2. `agent` 실행 → "translator-bot 입장 완료" 로그 확인
3. 웹 시청자 입장 (M1)
4. 모바일 송출자에서 통화 시작 후 **한국어로 말하기**
5. → 웹 화면 하단에 **일본어 자막**이 뜨면 성공. agent 콘솔에는 `[중간]`/`[확정]` 번역문이 찍힙니다.

### 동작 원리
- 영상/음성은 LiveKit(WebRTC)로 앱 → 웹 전송.
- agent 는 화자 오디오만 구독 → LiveKit `AudioStream` 이 16kHz/mono 로 리샘플 → Azure `TranslationRecognizer` 로 ko→ja 번역.
- 번역문은 데이터 메시지(`topic='subtitle'`)로 방에 publish → 웹이 수신해 자막 오버레이로 표시.

### 번역 방향 바꾸기
런타임 UI 는 아직 없음. 방향은 설정으로 고정:
- `agent/.env` 의 `SOURCE_LANG`(예: `ko-KR`) / `TARGET_LANG`(예: `ja`, `en`) 수정 후 **agent 재시작**.
- 웹 상단 제목은 `client/lib/viewer_page.dart` 에 하드코딩(표시용).

---

## 번역 정확도 / 빠른 발화 대응

**증상:** 조금 빠르게 말하면 엉뚱한 번역이 잠깐 끼어든다.

**원인:** Azure 는 말하는 도중에도 계속 **중간 결과(`recognizing`)** 를 내보낸다.
이는 아직 끝나지 않은 음성을 번역한 *추측*이라 불안정하다. 빠르게 말하면 문장이
끊기는 침묵 지점이 늦게 와서, 확정(`recognized`) 전까지 중간 추측이 길게 깜빡인다.
한국어 STT 가 빠른 발화를 덜 정확히 듣는 것도 겹친다.

```
"오늘 회의는..."  → [중간] "Today's meeting cancer"   (엉뚱한 추측)
"...세 시입니다"   → [확정] "Today's meeting is at 3."  (교정됨)
```

**개선책 (효과 순):**

- **A. 자막 안정화 (클라이언트, 효과 큼·쉬움)** — **확정 자막만** 크게 표시하고
  중간 결과는 숨기거나 아주 옅게. 엉뚱한 중간 추측이 화면에 안 떠 체감 정확도↑.
  (트레이드오프: 자막이 0.5~1초 늦게 뜸)
- **B. 세그먼테이션 튜닝 (Agent, 효과 중간)** — Azure
  `Speech_SegmentationSilenceTimeoutMs` 를 짧게(예 500→300ms) 주면 문장이 더 자주
  확정돼 긴 run-on 추측이 줄어든다. 빠른 발화자에 특히 유효.
- **C. 도메인 어휘 힌트 (Agent, 특정 단어가 자주 틀릴 때)** — Azure phrase list 로
  고유명사/전문 용어를 등록해 인식 정확도를 높인다.

> 권장: **A + B** 병행. A 로 엉뚱한 중간 번역을 화면에서 치우고, B 로 확정을 더
> 빨리 받게 하면 빠르게 말해도 깔끔하다. (현재 코드엔 미적용 — 향후 개선 항목)

---

## 양방향(Bidirectional)으로 확장하려면

현재는 **단방향**(앱 화자 → 웹 시청자 자막)이다. 둘 다 말하고 둘 다 상대 자막을
보려면 — 자세한 설계는 [PLAN.md](PLAN.md) **§8** 참고 — 핵심만:

1. **양쪽 모두 publish**: 웹도 카메라+마이크 송출하는 대칭 피어로. `kIsWeb` UI 분기 제거.
2. **참가자별 발화 언어 선언**: 입장 시 토큰 metadata 또는 데이터 메시지로 (예: A=ko-KR, B=ja-JP).
3. **Agent 멀티 recognizer**: 화자마다 `TranslationRecognizer` 를 두고
   `source=화자언어 / target=상대언어` 로 운영. participant 연결/해제 이벤트로 생성·정리.
4. **자막 라우팅**: `publish_data(..., destination_identities=[상대_identity], topic='subtitle')`
   로 **상대에게만** 전송(화자 본인에겐 표시 안 함).
5. **N명 확장**: 화자당 STT 1회 + `add_target_language()` 다중 target 후 수신자 언어별 라우팅.
