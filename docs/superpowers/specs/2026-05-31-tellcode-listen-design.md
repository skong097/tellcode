# tellcode listen — 음성 입력(STT) 설계 문서 (spec)

> **작성일**: 2026-05-31
> **작성자**: 공국진 (gjkong) + 도비
> **프로젝트 루트**: `~/tellcode` (기존 tellcode CLI 확장)
> **상태**: 설계 승인 완료 → 구현 계획 단계

## 1. 목적 (Purpose)

사용자가 **타이핑 대신 말로** 도비(Claude Code)에게 입력할 수 있게 하는 음성 입력 레이어. 기존 `tellcode say`(출력)의 **대칭 짝**: `tellcode listen`(입력). 마이크로 말하면 로컬 whisper가 한국어로 받아써서, 그 텍스트가 대화에 도비의 입력으로 들어간다.

**통합 방식**: 이 세션의 `! <명령>` 기능(셸 명령 출력이 대화에 들어옴)을 이용한다. 사용자가 `! tellcode listen` 을 실행하면 → 녹음·변환된 전사 텍스트가 stdout으로 나오고 → 그게 곧 도비에게 전달되는 사용자 입력이 된다. 위태로운 자동 타이핑(xdotool 등) 없이 깔끔하게 붙는다.

**로컬 우선**: whisper medium을 RTX 4060 GPU에서 로컬 실행. 클라우드 API·네트워크 불필요 (프라이버시, 오프라인 동작).

## 2. 비목표 (Non-goals / YAGNI)

- ❌ 웜 데몬/상주 프로세스 (v1은 호출마다 모델 로드 — 단순. 느리면 추후 업그레이드)
- ❌ 터미널 프롬프트에 자동 타이핑/주입 (`! tellcode listen` 출력 경로만 사용)
- ❌ 실시간 스트리밍 받아쓰기 (한 발화 단위로 녹음→변환)
- ❌ 화자 분리/wake-word/상시 청취 (명시적 1회 실행)
- ❌ faster-whisper 도입 (순정 whisper로 시작, 필요 시 후속)

## 3. 상호작용 모델 (Interaction)

- **시작**: 사용자가 `! tellcode listen` 실행 → 즉시 녹음 시작 (stderr에 `🎙 듣는 중...` 표시).
- **종료**: **말이 끝나고 침묵 ~1.5초 감지 시 자동 종료** (RMS 기반 VAD). 최대 녹음 길이 상한(기본 30초)으로 안전장치.
- **결과**: 전사 텍스트를 stdout 한 줄(또는 문단)로 출력. stderr엔 진행 표시만(전사와 섞이지 않게).

## 4. 구성요소 (Components)

| 구성 | 역할 | 핵심 |
|---|---|---|
| `bin/tellcode` (`listen` 분기) | 진입점 | `listen` 서브커맨드 파싱 + `lib/tellcode_listen.py` 호출. `--file <wav>`(테스트/오프라인용) 지원. |
| `lib/tellcode_listen.py` | 녹음+변환 | `sounddevice`로 VAD 녹음 → whisper medium(GPU, ko) 변환 → stdout 출력. `--file` 시 녹음 생략하고 해당 wav 변환. |
| 설정(env) | 튜닝 | `TELLCODE_STT_MODEL`(medium) / `TELLCODE_STT_LANG`(ko) / `TELLCODE_STT_DEVICE`(마이크) / `TELLCODE_VAD_SILENCE_SEC`(1.5) / `TELLCODE_VAD_MAX_SEC`(30) / `TELLCODE_STT_RMS`(침묵 임계) |

## 5. 데이터 흐름 (Data flow)

```
! tellcode listen
  → bin/tellcode listen → python lib/tellcode_listen.py
  → 🎙 sounddevice 녹음 (16kHz mono); 매 프레임 RMS 측정
       · 발화 시작 후, RMS < 임계가 1.5초 지속되면 종료
       · 또는 최대 30초 도달 시 종료
  → whisper medium 로드(GPU; OOM 시 CPU 폴백) → transcribe(language=ko)
  → 전사 텍스트 stdout 출력
  → (대화에 사용자 입력으로 들어감 → 도비가 읽고 응답)
```

## 6. 에러 처리 (Error handling)

- **무음/발화 없음** → stdout에 `(인식된 음성 없음)` 출력, exit 0 (대화 흐름 방해 안 함).
- **마이크 사용 불가/장치 없음** → stderr 명확한 에러 + exit 1.
- **GPU OOM/CUDA 불가** → 경고 후 **CPU 폴백**으로 변환 (느리지만 동작). CPU도 실패 시 exit 1.
- **whisper 미설치** → 설치 안내 메시지 + exit 1.
- 진행/경고는 전부 **stderr**, 전사 결과만 **stdout** (혼선 방지).

## 7. 엔진 / 모델 (Engine)

- **whisper** (순정, 이미 설치). 기본 모델 `medium`, `language=ko`.
- GPU(RTX 4060 8GB) 우선, 실패 시 CPU. 모델은 **호출마다 로드**(v1, 단순).
- 녹음: `sounddevice` 16kHz mono float32. VAD = 단순 RMS 임계 + 침묵 지속시간.

## 8. 테스트 (Testing)

라이브 오디오는 수동 확인. 자동 테스트는 오디오 비의존 경로:
- `tellcode listen --file <wav>` 모드로 결정적 입력 제공.
  - **무음 wav**(0.5초 silence 생성) → 출력이 `(인식된 음성 없음)` 또는 빈 전사 처리 경로 검증.
- `listen` **인자 파싱** / `--help` / 알 수 없는 옵션 처리.
- 기존 오프라인 스위트(`tests/test_tellcode.sh`)에 위 항목 추가 — whisper 출력 자체의 정확한 문자열은 단정하지 않음(비결정적). 무음 wav는 `ffmpeg`로 생성.
- whisper 미설치 환경 모사는 생략(설치 가정), 대신 `--file` 무음 경로로 파이프라인 연결만 검증.

## 9. 프로젝트 레이아웃 (추가분)

```
~/tellcode/
├── bin/tellcode              # (수정) listen 서브커맨드 추가
├── lib/
│   └── tellcode_listen.py    # (신규) VAD 녹음 + whisper 변환
├── scripts/completion.bash   # (수정) listen + --file 자동완성
├── tests/test_tellcode.sh    # (수정) listen --file 무음/인자 테스트
├── docs/
│   ├── tellcode-call-rules.md   # (수정) 음성 입력 사용법(! tellcode listen) 추가
│   └── superpowers/specs/2026-05-31-tellcode-listen-design.md  # 본 문서
└── README.md                 # (수정) listen 사용법 + 의존성(whisper, sounddevice) 추가
```

## 10. 사용법 (요약)

```bash
! tellcode listen        # 말하면 받아써서 대화에 입력 (말 끝나면 자동 종료)
tellcode listen --file a.wav   # 파일 변환 (테스트/오프라인)
```
설정 예: `TELLCODE_STT_MODEL=small tellcode listen` (더 빠르게).
