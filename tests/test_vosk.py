#!/usr/bin/env python3

import argparse
import json
import os
import wave
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MODEL = PROJECT_ROOT / "vosk-model-en-us-0.22"


def main():
    parser = argparse.ArgumentParser(
        description="Load the local Vosk model and optionally transcribe a WAV file."
    )
    parser.add_argument(
        "audio",
        nargs="?",
        type=Path,
        help="optional mono PCM WAV file to transcribe",
    )
    args = parser.parse_args()

    model_path = Path(os.environ.get("VOSK_MODEL_PATH", DEFAULT_MODEL))
    if not (model_path / "am" / "final.mdl").is_file():
        raise SystemExit(f"Vosk model not found or incomplete: {model_path}")

    from vosk import KaldiRecognizer, Model

    model = Model(str(model_path))
    print(f"Vosk model loaded: {model_path}")

    if args.audio is None:
        return
    if not args.audio.is_file():
        raise SystemExit(f"Audio file not found: {args.audio}")

    with wave.open(str(args.audio), "rb") as audio_file:
        if audio_file.getnchannels() != 1 or audio_file.getsampwidth() != 2:
            raise SystemExit("Use a mono, 16-bit PCM WAV file.")

        recognizer = KaldiRecognizer(model, audio_file.getframerate())
        segments = []
        while data := audio_file.readframes(4000):
            if recognizer.AcceptWaveform(data):
                text = json.loads(recognizer.Result()).get("text", "").strip()
                if text:
                    segments.append(text)

        final_text = json.loads(recognizer.FinalResult()).get("text", "").strip()
        if final_text:
            segments.append(final_text)

    print("Transcription:", " ".join(segments) or "(no speech recognized)")


if __name__ == "__main__":
    main()
