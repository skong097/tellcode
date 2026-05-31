# tellcode — 설계 문서 (spec)

> **작성일**: 2026-05-31
> **작성자**: 공국진 (gjkong) + 도비
> **프로젝트 루트**: `~/tellcode`
> **상태**: 설계 승인 완료 → 구현 계획 단계

## 1. 목적 (Purpose)

도비(Claude Code)의 답변을 **음성으로 들려주는 옵션 레이어**. 항상이 아니라 **브레인스토밍 같은 순간** — 아이디어 구상·프로젝트 기획·제안·제안에 대한 토론, 그리고 **도비가 사용자 승인/입력을 기다릴 때** — 에만 음성이 나온다.

**핵심 원칙**: 텍스트 챗이 **기본이자 1차 출력**이고, 음성은 **순수 추가 옵션**이다. 음성이 텍스트를 대체하는 일은 절대 없다. 텍스트 답변은 항상 그대로 표시되고, 그 위에 음성이 선택적으로 얹힌다.

## 2. 비목표 (Non-goals / YAGNI)

- ❌ 매 답변 자동 낭독 (일반 코딩·트러블슈팅·자료 분석·기계적 실행 턴은 **음성 없음**)
- ❌ 텍스트 대신 음성만 출력 (음성은 절대 단독 채널이 아님)
- ❌ Stop hook / LLM 분류기로 "제안 턴인가"를 자동 판정 (토큰·지연 낭비, 정확도 불안)
- ❌ 답변 전체 markdown(표·코드블록·URL) 낭독

## 3. 발동 모델 (Trigger model)

의미 판단("지금이 제안/구상 턴인가")은 **도비만** 할 수 있으므로, **도비가 직접 `tellcode say` 를 호출**한다 (접근 A).

- **마스터 토글** — `tellcode on|off|status`. 기본값 **off**. 상태는 단일 state 파일에 영속.
- **발동 대상 턴** (토글 ON 시): 아이디어 구상 / 기획 / 제안 / 제안 토론 / **사용자 승인·입력 대기**.
- **비발동 턴**: 일반 코딩 / 트러블슈팅 / 자료 분석 / 기계적 실행 → 호출 안 함.
- 토글이 **off**면 `tellcode say` 는 **조용한 no-op** (exit 0). → 도비가 호출해도 사용자가 통째로 음소거 가능.

## 4. 무엇을 말하는가 (Spoken content)

전체 답변이 아니라, 도비가 직접 다듬은 **짧은 음성용 요지 1~3문장**을 `tellcode say` 인자로 넘긴다. (텍스트 답변은 평소대로 전부 표시됨 — 음성은 그 요지만.) 승인 대기 턴이면 "이 부분 확인 부탁해요" 식의 짧은 알림.

## 5. CLI 설계 — 단일 진입점 `tellcode`

두 바이너리 대신 **서브커맨드 구조** (프로젝트명과 일치, 자동완성 단순):

| 서브커맨드 | 역할 |
|---|---|
| `tellcode on` | 음성 토글 켜기 (state 파일에 enabled 기록) |
| `tellcode off` | 음성 토글 끄기 |
| `tellcode status` | 현재 on/off + 엔진/화자 표시 |
| `tellcode say "<텍스트>"` | 텍스트를 음성으로 (토글 off면 침묵 no-op). **도비가 호출하는 명령** |
| `tellcode test` | 샘플 문장으로 음성 동작 점검 |

## 6. 구성요소 (Components)

| 구성 | 역할 | 핵심 |
|---|---|---|
| `bin/tellcode` | 단일 CLI 디스패처 | 서브커맨드 파싱 + `-h/--help`. `say` 는 토글 게이트. |
| state 파일 | 토글 단일 진실원 | `~/.config/tellcode/enabled` (없으면 = off, 안전 기본값) |
| `scripts/completion.bash` | tab 자동완성 | `tellcode {on,off,status,say,test}` — `compgen -W` (CLAUDE.md 규칙) |
| `docs/tellcode-call-rules.md` + 메모리 | 도비 호출 규칙 | 도비가 *언제* `tellcode say` 를 부르는지 규칙 영속화 (세션 간 일관성) |

## 7. 데이터 흐름 (Data flow)

```
[사용자] tellcode on          → state 파일 enabled
[브레인스토밍 턴]
  도비 → 텍스트 답변 출력(평소대로, 항상)
       → tellcode say "<요지 1~3문장>"
         tellcode say: state 확인 → ON이면 edge-tts 합성 → ffplay 재생 → temp 정리
                                  → OFF이면 즉시 exit 0 (침묵)
[사용자] tellcode off         → 이후 모든 say 호출은 no-op
```

## 8. 엔진 / 음성 (Engine)

- **edge-tts** (이미 설치 7.2.7). 기본 한국어 화자 `ko-KR-SunHiNeural` (차분·자연). 환경변수 `TELLCODE_VOICE` / `TELLCODE_RATE` 로 교체.
- 합성 → temp mp3 → `ffplay -nodisp -autoexit`(설치 확인됨) 재생 → temp 삭제.
- 품질 우선 (제안/토론은 급하지 않음), 1~2초 지연 허용.

## 9. 에러 처리 (Error handling)

- **네트워크 없음**(edge-tts 실패) → stderr 한 줄 경고 후 종료. **대화 흐름은 절대 막지 않음** (음성 실패해도 텍스트는 이미 떴음).
- **재생기 없음** → 경고만.
- **state 파일 없음** → off 취급 (안전 기본값).
- 모든 실패는 비차단(non-blocking): 음성은 부가기능이므로 실패가 작업을 멈추면 안 됨.

## 10. 테스트 (Testing)

- `tellcode on/off/status` → state 파일 왕복 정확성.
- `tellcode say` (토글 off) → 무음 no-op, exit 0.
- `tellcode say` (토글 on) → 오디오 생성 (라이브 수동 확인).
- 네트워크 차단 시 → 비차단 경고 종료 (exit ≠ 0 이나 hang 없음).
- completion 동작 확인.
- `tests/test_tellcode.sh` 한 개로 토글 로직·no-op·인자 파싱 검증.

## 11. 프로젝트 레이아웃

```
~/tellcode/
├── bin/
│   └── tellcode          # 단일 CLI (on/off/status/say/test)
├── scripts/
│   └── completion.bash   # tab 자동완성 (CLAUDE.md 규칙)
├── tests/
│   └── test_tellcode.sh
├── docs/
│   ├── superpowers/specs/2026-05-31-tellcode-design.md  # 본 문서
│   └── tellcode-call-rules.md   # 도비 호출 규칙 (언제 say 부르나)
└── README.md             # 부트스트랩(PATH + completion source) 안내
```

**부트스트랩** (`~/.bashrc` 한 줄씩):
- `export PATH="$HOME/tellcode/bin:$PATH"`
- `[ -f "$HOME/tellcode/scripts/completion.bash" ] && source "$HOME/tellcode/scripts/completion.bash"`

## 12. 도비 호출 규칙 (별도 영속)

도비가 세션 간 일관되게 동작하도록, "언제 `tellcode say` 를 부르는가"를 `docs/tellcode-call-rules.md` + 사용자 메모리에 기록한다. 요지: *브레인스토밍/제안/구상/토론/승인대기 턴에만, 텍스트 답변과 함께, 짧은 요지를 인자로*.
