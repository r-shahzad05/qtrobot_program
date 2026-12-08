#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
python_bin="${PYTHON_BIN:-}"
vosk_model_path="${VOSK_MODEL_PATH:-${project_root}/vosk-model-en-us-0.22}"
audio_device="${AUDIO_DEVICE:-default}"
wav_path=""
save_wav_path=""

usage() {
    cat <<'EOF'
Usage: ./test_vosk_microphone.sh [--wav FILE | --save-wav FILE]

Continuously feed the default ALSA microphone into the project's
QT_mic_operations implementation. Speak, then pause; each final transcript
should be reported after two seconds without recognized text. A timestamped
WAV recording is saved when the test stops.

Options:
  --wav FILE   Run the existing offline Vosk check on a WAV file.
  --save-wav FILE
               Save the live microphone stream at FILE.
  -h, --help   Show this help.

Environment:
  PYTHON_BIN       Python interpreter to use (default: .venv/bin/python,
                   falling back to python3)
  VOSK_MODEL_PATH  Vosk model directory
  AUDIO_DEVICE     ALSA capture device (default: default)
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

if [[ -n "${wav_path}" ]]; then
    if [[ ! -f "${wav_path}" ]]; then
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
    echo "Running the project's offline Vosk WAV test..."
    VOSK_MODEL_PATH="${vosk_model_path}" \
        "${python_bin}" "${project_root}/tests/test_vosk.py" "${wav_path}"
    exit
fi

if [[ -z "${save_wav_path}" ]]; then
    save_wav_path="${project_root}/laptop-microphone-$(date +%Y%m%d-%H%M%S).wav"
fi

if [[ -n "${save_wav_path}" && -e "${save_wav_path}" ]]; then
    echo "Refusing to overwrite existing file: ${save_wav_path}" >&2
    exit 1
fi

if ! command -v arecord >/dev/null 2>&1; then
    echo "arecord is required for live capture (usually provided by alsa-utils)." >&2
    exit 1
fi

echo
echo "Available ALSA capture devices:"
arecord -l 2>&1 || true
echo
echo "Starting continuous microphone test on ALSA device '${audio_device}'."
echo "Speak, then pause for two seconds to see the finalized transcript."
echo "Audio below VOSK_MIN_AUDIO_RMS (default: 500) is ignored."
echo "Recording will be saved to: ${save_wav_path}"
echo "Press Ctrl-C to stop."

export VOSK_MODEL_PATH="${vosk_model_path}"
export PYTHONPATH="${project_root}/src${PYTHONPATH:+:${PYTHONPATH}}"
"${python_bin}" - "${project_root}" "${audio_device}" "${save_wav_path}" <<'PY'
import importlib
import math
import subprocess
import sys
import time
import types
import wave
from array import array
from pathlib import Path

project_root = Path(sys.argv[1])
device, save_path = sys.argv[2:4]
sys.path.insert(0, str(project_root / "src"))

rospy = types.ModuleType("rospy")
rospy.Duration = lambda seconds: seconds
rospy.Timer = lambda _period, _callback: object()
rospy.Subscriber = lambda *_args, **_kwargs: object()
rospy.loginfo = lambda message, *args: print(
    message % args if args else message,
    flush=True,
)
rospy.logwarn = lambda message, *args: print(
    "WARNING: " + (message % args if args else message),
    flush=True,
)
sys.modules["rospy"] = rospy

audio_common_msgs = types.ModuleType("audio_common_msgs")
audio_common_msgs_msg = types.ModuleType("audio_common_msgs.msg")
audio_common_msgs_msg.AudioData = type("AudioData", (), {})
audio_common_msgs.msg = audio_common_msgs_msg
sys.modules["audio_common_msgs"] = audio_common_msgs
sys.modules["audio_common_msgs.msg"] = audio_common_msgs_msg

std_msgs = types.ModuleType("std_msgs")
std_msgs_msg = types.ModuleType("std_msgs.msg")
std_msgs_msg.Bool = type("Bool", (), {})
std_msgs.msg = std_msgs_msg
sys.modules["std_msgs"] = std_msgs
sys.modules["std_msgs.msg"] = std_msgs_msg

microphone_module = importlib.import_module(
    "companion_bot.bot_functionality.microphone_operations"
)


def on_transcription(text):
    print(f"\nFinal transcription: {text}", flush=True)


microphone = microphone_module.QT_mic_operations(on_transcription)
print(
    f"Ignoring audio below RMS {microphone.min_audio_rms} "
    "(16-bit PCM scale).",
    flush=True,
)
capture = None
wav_file = None

try:
    level_started = time.monotonic()
    level_sum_squares = 0
    level_sample_count = 0
    level_peak = 0

    if save_path:
        wav_file = wave.open(save_path, "wb")
        wav_file.setnchannels(1)
        wav_file.setsampwidth(2)
        wav_file.setframerate(microphone.sample_rate)

    capture = subprocess.Popen(
        [
            "arecord",
            "-q",
            "-D",
            device,
            "-f",
            "S16_LE",
            "-r",
            str(microphone.sample_rate),
            "-c",
            "1",
            "-t",
            "raw",
            "-",
        ],
        stdout=subprocess.PIPE,
    )

    while True:
        audio_data = capture.stdout.read(8000)
        if not audio_data:
            break
        if wav_file is not None:
            wav_file.writeframesraw(audio_data)

        samples = array("h")
        samples.frombytes(audio_data)
        if sys.byteorder == "big":
            samples.byteswap()
        if samples:
            level_peak = max(level_peak, max(abs(sample) for sample in samples))
            level_sum_squares += sum(sample * sample for sample in samples)
            level_sample_count += len(samples)

        message = types.SimpleNamespace(data=audio_data)
        microphone.record_audio(message)
        microphone.check_silence(None)

        if time.monotonic() - level_started >= 2.0:
            rms = math.sqrt(level_sum_squares / level_sample_count) if level_sample_count else 0
            print(f"Microphone signal: peak={level_peak}, RMS={rms:.1f}", flush=True)
            if level_peak == 0:
                print("WARNING: microphone input is silent.", flush=True)
            level_started = time.monotonic()
            level_sum_squares = 0
            level_sample_count = 0
            level_peak = 0
except KeyboardInterrupt:
    print("\nStopping live microphone test.", flush=True)
finally:
    if capture is not None and capture.poll() is None:
        capture.terminate()
    if capture is not None:
        capture.wait()
    if wav_file is not None:
        wav_file.close()

while microphone.silence_start is not None:
    microphone.check_silence(None)
    time.sleep(0.1)

if capture is not None and capture.returncode not in (0, -15):
    raise SystemExit(f"arecord exited with status {capture.returncode}")

if save_path:
    print(f"Live recording saved: {save_path}", flush=True)
PY
