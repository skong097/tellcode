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


def transcribe(audio):
    """Transcribe with whisper. `audio` is either a 16kHz float32 mono numpy array
    (live mic) or a path string to an audio file (whisper resamples it via ffmpeg).
    Returns transcript str ('' if none)."""
    try:
        import whisper
    except ImportError:
        log("tellcode: whisper not installed. Run: pip install --user openai-whisper")
        raise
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
    except Exception as e:
        log(f"tellcode: {device} load failed ({e}); falling back to CPU")
        device = "cpu"  # keep fp16 in sync with the actual device
        model = whisper.load_model(model_name, device="cpu")
    result = model.transcribe(audio, language=lang, fp16=(device == "cuda"))
    return (result.get("text") or "").strip()


def record_vad():
    """Record mono 16kHz until ~silence_sec of silence after speech, or max_sec.
    Returns (float32 array, 16000)."""
    import numpy as np
    import sounddevice as sd

    sr = 16000
    silence_sec = float(os.environ.get("TELLCODE_VAD_SILENCE_SEC", "1.5"))
    max_sec = float(os.environ.get("TELLCODE_VAD_MAX_SEC", "30"))
    rms_thresh = float(os.environ.get("TELLCODE_STT_RMS", "0.012"))
    device = os.environ.get("TELLCODE_STT_DEVICE")
    block = int(sr * 0.1)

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


def main(argv=None):
    p = argparse.ArgumentParser(prog="tellcode listen", add_help=True)
    p.add_argument("--file", help="transcribe this wav instead of recording")
    args = p.parse_args(argv)

    if args.file:
        if not os.path.isfile(args.file):
            log(f"tellcode: file not found: {args.file}")
            return 1
        audio = args.file  # pass the path to whisper; it resamples non-16kHz files
    else:
        try:
            audio, _sr = record_vad()
        except Exception as e:
            log(f"tellcode: recording failed: {e}")
            return 1
        if len(audio) == 0:
            print(NO_SPEECH)
            return 0

    try:
        text = transcribe(audio)
    except ImportError:
        return 1  # transcribe() already logged install guidance
    except Exception as e:
        log(f"tellcode: transcription failed: {e}")
        return 1

    print(text if text else NO_SPEECH)
    return 0


if __name__ == "__main__":
    sys.exit(main())
