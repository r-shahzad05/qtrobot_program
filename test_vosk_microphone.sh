#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
python_bin="${PYTHON_BIN:-}"
vosk_model_path="${VOSK_MODEL_PATH:-${project_root}/vosk-model-en-us-0.22}"
audio_device="${AUDIO_DEVICE:-default}"
record_seconds="${RECORD_SECONDS:-6}"
wav_path=""
save_wav_path=""

usage() {
    cat <<'EOF'
Usage: ./test_vosk_microphone.sh [--wav FILE | --save-wav FILE]

Record from the default ALSA input for six seconds, then load the Vosk model
and transcribe the recording. Speak while the recording is in progress.

Options:
  --wav FILE   Test an existing WAV instead of recording from a microphone.
  --save-wav FILE
               Save the microphone recording at FILE instead of deleting it.
  -h, --help   Show this help.

Environment:
  PYTHON_BIN       Python interpreter to use (default: .venv/bin/python,
                   falling back to python3)
  VOSK_MODEL_PATH  Vosk model directory
  AUDIO_DEVICE     ALSA capture device (default: default)
  RECORD_SECONDS   Capture duration in seconds (default: 6)
EOF
}

while (($#)); do
    case "$1" in
        --wav)
            if (($# < 2)); then
                echo "--wav requires a file path." >&2
                exit 2
            fi
            wav_path="$2"
            shift 2
            ;;
        --save-wav)
            if (($# < 2)); then
                echo "--save-wav requires a file path." >&2
                exit 2
            fi
            save_wav_path="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if [[ -n "${wav_path}" && -n "${save_wav_path}" ]]; then
    echo "Use either --wav or --save-wav, not both." >&2
    exit 2
fi

if [[ -z "${python_bin}" ]]; then
    if [[ -x "${project_root}/.venv/bin/python" ]]; then
        python_bin="${project_root}/.venv/bin/python"
    else
        python_bin="python3"
    fi
fi

if ! command -v "${python_bin}" >/dev/null 2>&1; then
    echo "Python executable not found: ${python_bin}" >&2
    exit 1
fi

if [[ "${vosk_model_path}" != /* ]]; then
    vosk_model_path="${project_root}/${vosk_model_path}"
fi
if [[ ! -f "${vosk_model_path}/am/final.mdl" ]]; then
    echo "Vosk model not found or incomplete: ${vosk_model_path}" >&2
    echo "Set VOSK_MODEL_PATH to the model directory." >&2
    exit 1
fi

echo "Host: $(uname -srm)"
echo "Python: $("${python_bin}" --version 2>&1) (${python_bin})"
echo "Vosk model: ${vosk_model_path}"
"${python_bin}" -c 'import vosk; print("Vosk package:", getattr(vosk, "__version__", "version unavailable"))' || {
    echo "Could not import Vosk with ${python_bin}; install it in that environment." >&2
    exit 1
}

temporary_wav=""
if [[ -z "${wav_path}" ]]; then
    if ! [[ "${record_seconds}" =~ ^[1-9][0-9]*$ ]]; then
        echo "RECORD_SECONDS must be a positive whole number." >&2
        exit 2
    fi
    if ! command -v arecord >/dev/null 2>&1; then
        echo "arecord is required to capture a microphone (usually provided by alsa-utils)." >&2
        exit 1
    fi

    echo
    echo "Available ALSA capture devices:"
    arecord -l 2>&1 || true
    if [[ -n "${save_wav_path}" && -e "${save_wav_path}" ]]; then
        echo "Refusing to overwrite existing file: ${save_wav_path}" >&2
        exit 1
    fi
    temporary_wav="$(mktemp "${TMPDIR:-/tmp}/vosk-mic.XXXXXX.wav")"
    trap 'rm -f -- "${temporary_wav}"' EXIT
    echo
    echo "Recording ${record_seconds}s from ALSA device '${audio_device}'. Speak now."
    if ! arecord -q -D "${audio_device}" -f S16_LE -r 16000 -c 1 \
        -d "${record_seconds}" "${temporary_wav}"; then
        echo "Microphone capture failed for ALSA device '${audio_device}'." >&2
        echo "Try AUDIO_DEVICE=plughw:0,0 or inspect the devices listed above." >&2
        exit 1
    fi
    wav_path="${temporary_wav}"
    if [[ -n "${save_wav_path}" ]]; then
        mv -- "${temporary_wav}" "${save_wav_path}"
        trap - EXIT
        temporary_wav=""
        wav_path="${save_wav_path}"
        echo "Recording saved: ${wav_path}"
    fi
elif [[ ! -f "${wav_path}" ]]; then
    echo "WAV file not found: ${wav_path}" >&2
    exit 1
fi

echo
"${python_bin}" - "${wav_path}" <<'PY'
import math
import sys
import wave
from array import array

path = sys.argv[1]
with wave.open(path, "rb") as wav:
    channels = wav.getnchannels()
    width = wav.getsampwidth()
    rate = wav.getframerate()
    frames = wav.readframes(wav.getnframes())
    print(
        f"Audio: {channels} channel(s), {width * 8}-bit, "
        f"{rate} Hz, {wav.getnframes() / rate:.2f}s"
    )
    if channels == 1 and width == 2 and frames:
        samples = array("h", frames)
        if sys.byteorder == "big":
            samples.byteswap()
        peak = max(abs(sample) for sample in samples)
        rms = math.sqrt(sum(sample * sample for sample in samples) / len(samples))
        print(f"Signal level: peak={peak}, RMS={rms:.1f} (16-bit PCM)")
        if peak == 0:
            raise SystemExit(
                "Recording is silent; Vosk was not run. Check the input device and level."
            )
    elif not frames:
        raise SystemExit("Recording has no audio frames; Vosk was not run.")
PY

echo
echo "Running the project's Vosk WAV test..."
VOSK_MODEL_PATH="${vosk_model_path}" \
    "${python_bin}" "${project_root}/tests/test_vosk.py" "${wav_path}"
