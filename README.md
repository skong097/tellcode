# tellcode

Optional voice layer for Dobi (Claude Code) responses. Speaks a short gist aloud
during brainstorming / proposal / approval moments. Text chat stays primary;
voice is additive and fully toggleable.

## Install (bootstrap)

Add to `~/.bashrc`:

    export PATH="$HOME/tellcode/bin:$PATH"
    [ -f "$HOME/tellcode/scripts/completion.bash" ] && source "$HOME/tellcode/scripts/completion.bash"

Then `source ~/.bashrc`.

## Usage

    tellcode on        # enable voice
    tellcode off       # disable (default)
    tellcode status    # show state
    tellcode say "..." # speak if enabled (silent no-op if off)
    tellcode test      # live audio check
    ! tellcode listen # speak instead of typing (auto-stops on silence)

## Config
- `TELLCODE_VOICE` (default `ko-KR-SunHiNeural`)
- `TELLCODE_RATE`  (default `+0%`)

## Requirements
- `edge-tts` (`pip install --user edge-tts`)
- `ffplay` (from ffmpeg)
- `whisper` + `sounddevice` (`pip install --user openai-whisper sounddevice`); `--file` and resampling use `ffmpeg`
- a working microphone; GPU optional (CPU fallback)

## Tests

    tests/test_tellcode.sh   # offline: toggle + say gating
