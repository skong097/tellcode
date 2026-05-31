# tellcode listen (voice input / STT) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a `tellcode listen` subcommand that records the mic, auto-stops on silence (VAD), transcribes locally with whisper (medium, Korean, GPU), and prints the transcript to stdout — so `! tellcode listen` feeds the user's spoken words into the conversation.

**Architecture:** A Python helper `lib/tellcode_listen.py` does VAD recording (sounddevice, 16kHz mono, RMS-based silence detection) then whisper transcription (medium, language=ko, GPU→CPU fallback), printing the transcript to stdout and all progress/warnings to stderr. The existing bash `bin/tellcode` gains a `listen` branch that shells out to this helper and forwards args (including `--file <wav>` for offline/deterministic tests). v1 loads the model on every call (simple; no daemon).

**Tech Stack:** Bash, Python 3.12, whisper (installed), sounddevice (installed), ffmpeg (installed, used to synthesize a silent wav in tests).

---

## Conventions for git steps (user override)

The user handles ALL git themselves. **Do NOT run `git init/add/commit/push`.** Each "Commit" step is a **copy-paste block for the user to run** — present it, don't execute it.

## File Structure

| File | Responsibility |
|---|---|
| `lib/tellcode_listen.py` | (new) VAD record + whisper transcribe + print transcript. Supports `--file <wav>` to skip recording. |
| `bin/tellcode` | (modify) add `listen` subcommand → exec python helper, forward args; update `usage()` header. |
| `scripts/completion.bash` | (modify) add `listen` to subcommands + `--file` completion. |
| `tests/test_tellcode.sh` | (modify) add `listen --file <silent.wav>` empty-transcript path + arg-parse checks. |
| `docs/tellcode-call-rules.md` | (modify) document `! tellcode listen` usage. |
| `README.md` | (modify) listen usage + deps (whisper, sounddevice). |

---

## Task 1: Python helper — arg parsing + `--file` transcription skeleton

**Files:**
- Create: `~/tellcode/lib/tellcode_listen.py`
- Modify: `~/tellcode/tests/test_tellcode.sh`

Build the helper's non-audio path first (deterministic, testable): `--file <wav>` transcribes a file; the recording path comes in Task 2.

- [ ] **Step 1: Write the failing test**

In `~/tellcode/tests/test_tellcode.sh`, insert BEFORE the final `echo "---"` line:
```bash
# --- tellcode listen (STT) ---
# Generate a 0.5s silent wav with ffmpeg for deterministic offline tests.
SILENT="$TMP/silent.wav"
ffmpeg -f lavfi -i anullsrc=r=16000:cl=mono -t 0.5 -y "$SILENT" >/dev/null 2>&1

# listen --file on silence -> prints the "no speech" sentinel, exit 0
out="$("$BIN" listen --file "$SILENT" 2>/dev/null)"; rc=$?
check "listen silent file exits 0" "0" "$rc"
check "listen silent file -> no-speech sentinel" "(인식된 음성 없음)" "$out"

# listen --file on a missing file -> exit 1, error on stderr (not stdout)
out="$("$BIN" listen --file "$TMP/nope.wav" 2>/dev/null)"; rc=$?
check "listen missing file exits 1" "1" "$rc"
check "listen missing file -> empty stdout" "" "$out"
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
~/tellcode/tests/test_tellcode.sh
```
Expected: FAIL on the new `listen` checks (subcommand not implemented → `unknown command` exit 2).

- [ ] **Step 3: Create the Python helper**

Create `~/tellcode/lib/tellcode_listen.py`:
```python
#!/usr/bin/env python3
"""tellcode listen — record mic (VAD) and transcribe with whisper, or transcribe --file.

Transcript goes to stdout; all progress/warnings go to stderr.
"""
import argparse
import os
import sys

NO_SPEECH = "(인식된 음성 없음)"


def log(msg):
    print(msg, file=sys.stderr, flush=True)


def transcribe(audio, sample_rate):
    """audio: float32 mono numpy array at sample_rate. Returns transcript str ('' if none)."""
    import numpy as np  # noqa: F401  (whisper needs float32 @ 16kHz)
    import whisper
    model_name = os.environ.get("TELLCODE_STT_MODEL", "medium")
    lang = os.environ.get("TELLCODE_STT_LANG", "ko")
    device = "cuda"
    try:
        import torch
        if not torch.cuda.is_available():
            device = "cpu"
    except Exception:
        device = "cpu"
    try:
        log(f"tellcode: loading whisper '{model_name}' on {device} ...")
        model = whisper.load_model(model_name, device=device)
    except Exception as e:  # e.g. CUDA OOM -> CPU fallback
        log(f"tellcode: {device} load failed ({e}); falling back to CPU")
        model = whisper.load_model(model_name, device="cpu")
    result = model.transcribe(audio, language=lang, fp16=(device == "cuda"))
    return (result.get("text") or "").strip()


def load_wav(path):
    """Return (float32 mono @16k-ish array, sample_rate). Raises on missing/invalid."""
    import soundfile as sf
    data, sr = sf.read(path, dtype="float32")
    if getattr(data, "ndim", 1) > 1:
        data = data.mean(axis=1)
    return data, sr


def main(argv=None):
    p = argparse.ArgumentParser(prog="tellcode listen", add_help=True)
    p.add_argument("--file", help="transcribe this wav instead of recording")
    args = p.parse_args(argv)

    if args.file:
        if not os.path.isfile(args.file):
            log(f"tellcode: file not found: {args.file}")
            return 1
        try:
            audio, sr = load_wav(args.file)
        except Exception as e:
            log(f"tellcode: cannot read audio: {e}")
            return 1
    else:
        # Recording path implemented in Task 2.
        log("tellcode: recording not implemented yet")
        return 1

    try:
        text = transcribe(audio, sr)
    except Exception as e:
        log(f"tellcode: transcription failed: {e}")
        return 1

    print(text if text else NO_SPEECH)
    return 0


if __name__ == "__main__":
    sys.exit(main())
```

- [ ] **Step 4: Wire `listen` into `bin/tellcode`**

In `~/tellcode/bin/tellcode`, add this function ABOVE `usage()`:
```bash
# Voice input: record+transcribe (or --file). Delegates to the python helper.
cmd_listen() {
  local here helper
  here="$(cd "$(dirname "$0")/.." && pwd)"
  helper="$here/lib/tellcode_listen.py"
  [ -f "$helper" ] || { echo "tellcode: helper not found: $helper" >&2; exit 1; }
  python3 "$helper" "$@"
}
```

Then replace the whole `main()` with this version (the `listen` branch forwards the
already-shifted remaining args, e.g. `--file x.wav`, to the helper):
```bash
main() {
  local sub="${1:-}"; shift || true
  case "$sub" in
    on)     cmd_on ;;
    off)    cmd_off ;;
    status) cmd_status "${1:-}" ;;
    say)    cmd_say "${1:-}" ;;
    test)   cmd_test ;;
    listen) cmd_listen "$@" ;;
    -h|--help|"") usage; exit 0 ;;
    *) echo "tellcode: unknown command '$sub'" >&2; usage >&2; exit 2 ;;
  esac
}
main "$@"
```

And update the header comment (line 8 area) to document listen — change the usage comment block to include:
```bash
#   listen [--file W] record mic + transcribe (whisper), or transcribe wav W
```
Insert that line after the `#   test ...` line. Then bump the `usage()` sed range to include it: change `sed -n '2,8p'` to `sed -n '2,9p'` (one more comment line — verify the new last comment line is line 9 and `set -uo pipefail` is line 10).

- [ ] **Step 5: Run test to verify it passes**

Run:
```bash
~/tellcode/tests/test_tellcode.sh
```
Expected: `PASS=13 FAIL=0` (9 prior + 4 new listen checks), exit 0.

If `soundfile` is missing it will surface as a transcription/read error — install with `pip install --user soundfile` and re-run.

- [ ] **Step 6: Commit (user runs this)**

```bash
cd ~/tellcode && git add -A && git commit -m "feat: tellcode listen --file transcription path + python helper"
```

---

## Task 2: VAD recording path

**Files:**
- Modify: `~/tellcode/lib/tellcode_listen.py`

Implement the mic recording branch with RMS-based silence auto-stop. This path is verified manually (live mic), not by automated tests.

- [ ] **Step 1: Implement `record_vad()` and use it**

In `~/tellcode/lib/tellcode_listen.py`, add this function ABOVE `main()`:
```python
def record_vad():
    """Record mono 16kHz until ~silence_sec of silence after speech, or max_sec.
    Returns (float32 array, 16000)."""
    import numpy as np
    import sounddevice as sd

    sr = 16000
    silence_sec = float(os.environ.get("TELLCODE_VAD_SILENCE_SEC", "1.5"))
    max_sec = float(os.environ.get("TELLCODE_VAD_MAX_SEC", "30"))
    rms_thresh = float(os.environ.get("TELLCODE_STT_RMS", "0.012"))
    device = os.environ.get("TELLCODE_STT_DEVICE")  # None -> default mic
    block = int(sr * 0.1)  # 100ms frames

    frames = []
    spoke = False
    silent_run = 0.0
    elapsed = 0.0
    log("🎙  듣는 중... (말이 끝나면 자동 종료)")
    with sd.InputStream(samplerate=sr, channels=1, dtype="float32",
                        blocksize=block, device=device) as stream:
        while elapsed < max_sec:
            buf, _ = stream.read(block)
            mono = buf[:, 0]
            frames.append(mono.copy())
            elapsed += len(mono) / sr
            rms = float(np.sqrt(np.mean(mono ** 2)) if len(mono) else 0.0)
            if rms >= rms_thresh:
                spoke = True
                silent_run = 0.0
            elif spoke:
                silent_run += len(mono) / sr
                if silent_run >= silence_sec:
                    break
    if not frames:
        return np.zeros(0, dtype="float32"), sr
    return np.concatenate(frames), sr
```

- [ ] **Step 2: Replace the not-implemented recording branch**

In `main()`, replace:
```python
    else:
        # Recording path implemented in Task 2.
        log("tellcode: recording not implemented yet")
        return 1
```
with:
```python
    else:
        try:
            audio, sr = record_vad()
        except Exception as e:
            log(f"tellcode: recording failed: {e}")
            return 1
        if len(audio) == 0:
            print(NO_SPEECH)
            return 0
```

- [ ] **Step 3: Confirm offline tests still pass (no regression)**

Run:
```bash
~/tellcode/tests/test_tellcode.sh
```
Expected: `PASS=13 FAIL=0` (recording path not exercised by tests; `--file` path unchanged).

- [ ] **Step 4: Live mic check (manual, requires mic + GPU/CPU)**

Run:
```bash
~/tellcode/bin/tellcode listen
```
Speak a Korean sentence, then stop talking. Expected: after ~1.5s silence it stops, loads whisper, and prints your sentence as text. (First run downloads the medium model ~1.5GB.) If no mic, expect a clear stderr error — note it.

- [ ] **Step 5: Commit (user runs this)**

```bash
cd ~/tellcode && git add -A && git commit -m "feat: VAD mic recording for tellcode listen"
```

---

## Task 3: Completion + docs

**Files:**
- Modify: `~/tellcode/scripts/completion.bash`
- Modify: `~/tellcode/docs/tellcode-call-rules.md`
- Modify: `~/tellcode/README.md`

- [ ] **Step 1: Update completion**

In `~/tellcode/scripts/completion.bash`, replace the first-word `compgen -W` line:
```bash
    COMPREPLY=( $(compgen -W "on off status say test --help" -- "$cur") )
```
with:
```bash
    COMPREPLY=( $(compgen -W "on off status say test listen --help" -- "$cur") )
```
And replace the `case "$prev" in` block with:
```bash
  case "$prev" in
    status) COMPREPLY=( $(compgen -W "--quiet" -- "$cur") );;
    listen) COMPREPLY=( $(compgen -W "--file" -- "$cur") );;
    --file) COMPREPLY=( $(compgen -f -- "$cur") );;
    *) COMPREPLY=();;
  esac
```

- [ ] **Step 2: Verify completion loads**

Run:
```bash
bash -c 'source ~/tellcode/scripts/completion.bash && complete -p tellcode'
```
Expected: prints the `complete -F _tellcode ...` registration with no error.

- [ ] **Step 3: Document voice input in call-rules**

Append to `~/tellcode/docs/tellcode-call-rules.md`:
```markdown

## Voice INPUT — `tellcode listen`

The user can speak instead of typing by running `! tellcode listen` (the `!` prefix
runs a shell command and feeds its output into the conversation). It records the mic,
auto-stops on ~1.5s silence, transcribes with whisper (medium, Korean), and prints the
text — which becomes the user's message to Dobi. This is the input counterpart to
`tellcode say` (output). Dobi does not invoke `listen`; the user does.
```

- [ ] **Step 4: Document in README**

In `~/tellcode/README.md`, add under Usage:
```markdown
    ! tellcode listen # speak instead of typing (auto-stops on silence)
```
And add to Requirements:
```markdown
- `whisper` + `sounddevice` + `soundfile` (`pip install --user openai-whisper sounddevice soundfile`)
- a working microphone; GPU optional (CPU fallback)
```

- [ ] **Step 5: Commit (user runs this)**

```bash
cd ~/tellcode && git add -A && git commit -m "docs: tellcode listen completion + usage"
```

---

## Task 4: Final verification

- [ ] **Step 1: Full offline suite green**

Run:
```bash
~/tellcode/tests/test_tellcode.sh
```
Expected: `PASS=13 FAIL=0`, exit 0.

- [ ] **Step 2: End-to-end offline smoke (`--file`)**

Run:
```bash
T="$(mktemp -d)"; ffmpeg -f lavfi -i anullsrc=r=16000:cl=mono -t 0.5 -y "$T/s.wav" >/dev/null 2>&1
~/tellcode/bin/tellcode listen --file "$T/s.wav"; echo "rc=$?"
```
Expected: prints `(인식된 음성 없음)`, `rc=0`.

- [ ] **Step 3: Live voice round-trip (manual)**

Run:
```bash
~/tellcode/bin/tellcode listen
```
Speak, stop, confirm the transcript prints. Then confirm the intended real usage works: in the Claude Code prompt type `! tellcode listen`, speak, and verify the transcript lands in the conversation.

- [ ] **Step 4: Final commit (user runs this)**

```bash
cd ~/tellcode && git add -A && git commit -m "chore: tellcode listen (voice input) complete"
```
