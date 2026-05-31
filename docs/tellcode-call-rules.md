# When Dobi calls `tellcode say`

Voice is an OPTIONAL layer on top of the always-present text answer. Dobi calls
`tellcode say "<short gist>"` ONLY in brainstorming-like moments. The master toggle
(`tellcode on/off`) gates everything — if off, the call is a silent no-op.

## Call `tellcode say` when the turn is:
- 아이디어 구상 / 브레인스토밍
- 프로젝트 기획
- 제안(proposal) — Dobi is proposing an approach/design
- 제안에 대한 토론
- 사용자 승인/입력 대기 — Dobi is asking the user to approve or decide

## Do NOT call when the turn is:
- 일반 코딩 / 구현
- 트러블슈팅 / 디버깅
- 자료 분석 / 조사
- 기계적 실행 (파일 편집, 명령 실행 보고)

## How:
- Always print the full text answer as usual FIRST.
- Then call `tellcode say "<1~3 sentence spoken gist, plain prose, no markdown>"`.
- For approval-waiting turns, gist = a short "확인 부탁해요" style prompt.

## Voice INPUT — `tellcode listen`

The user can speak instead of typing by running `! tellcode listen` (the `!` prefix
runs a shell command and feeds its output into the conversation). It records the mic,
auto-stops on ~1.5s silence, transcribes with whisper (medium, Korean), and prints the
text — which becomes the user's message to Dobi. This is the input counterpart to
`tellcode say` (output). Dobi does not invoke `listen`; the user does.
