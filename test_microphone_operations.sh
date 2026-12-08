#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ros_setup="${ROS_SETUP:-/opt/ros/noetic/setup.bash}"
catkin_setup="${CATKIN_SETUP:-${HOME}/catkin_ws/install_isolated/setup.bash}"
vosk_model_path="${VOSK_MODEL_PATH:-${project_root}/vosk-model-en-us-0.22}"
recording_path="${MICROPHONE_RECORDING_PATH:-${project_root}/qtpc-microphone-$(date +%Y%m%d-%H%M%S).wav}"

if [[ ! -f "${ros_setup}" ]]; then
    echo "ROS setup file not found: ${ros_setup}" >&2
    echo "Set ROS_SETUP to the ROS 1 setup file installed on this QTPC." >&2
    exit 1
fi

source "${ros_setup}"
export PYTHONDONTWRITEBYTECODE=1

if [[ ! -f "${catkin_setup}" ]]; then
    echo "Catkin setup file not found: ${catkin_setup}" >&2
    echo "Set CATKIN_SETUP to the QTrobot workspace install_isolated/setup.bash file." >&2
    exit 1
fi
source "${catkin_setup}"

if [[ -e "${recording_path}" ]]; then
    echo "Refusing to overwrite existing file: ${recording_path}" >&2
    exit 1
fi

if ! command -v rostopic >/dev/null 2>&1; then
    echo "rostopic is unavailable; ensure ROS 1 is installed and sourced." >&2
    exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
    echo "python3 is unavailable." >&2
    exit 1
fi

if [[ ! -f "${vosk_model_path}/am/final.mdl" ]]; then
    echo "Vosk model not found or incomplete: ${vosk_model_path}" >&2
    echo "Set VOSK_MODEL_PATH to the installed model directory." >&2
    exit 1
fi

if ! rostopic list >/dev/null 2>&1; then
    echo "Cannot contact the ROS master. Check ROS_MASTER_URI and start the QTrobot ROS drivers." >&2
    exit 1
fi

check_topic_type() {
    local topic="$1"
    local expected_type="$2"
    local actual_type

    if ! actual_type="$(rostopic type "${topic}" 2>&1)"; then
        echo "Could not read the type for ${topic}: ${actual_type}" >&2
        exit 1
    fi

    if [[ "${actual_type}" != "${expected_type}" ]]; then
        echo "Unexpected type for ${topic}: got ${actual_type}, expected ${expected_type}." >&2
        exit 1
    fi
}

check_topic_type "/qt_respeaker_app/channel0" "audio_common_msgs/AudioData"

export PYTHONPATH="${project_root}/src${PYTHONPATH:+:${PYTHONPATH}}"
export VOSK_MODEL_PATH="${vosk_model_path}"

echo "Microphone test ready. Speak to QTrobot, then pause for two seconds."
echo "The final transcript should appear after two seconds without recognized text."
echo "Recording will be saved to: ${recording_path}"
echo "Press Ctrl-C to stop."

python3 - "${recording_path}" <<'PY'
import math
import sys
import threading
import time
import wave
from array import array

import rospy
from audio_common_msgs.msg import AudioData

from companion_bot.bot_functionality.microphone_operations import (
    QT_mic_operations,
)

recording_path = sys.argv[1]
recording_lock = threading.Lock()
recording_open = True

level_started = time.monotonic()
level_sum_squares = 0
level_sample_count = 0
level_peak = 0


def on_transcription(text):
    print(f"\nTranscription: {text}", flush=True)
    rospy.loginfo("Microphone transcription received")


def report_audio_level(message):
    global level_started, level_sum_squares, level_sample_count, level_peak

    audio_data = bytes(message.data)
    if len(audio_data) % 2:
        rospy.logwarn("Skipping audio chunk not aligned to 16-bit samples")
        return

    with recording_lock:
        if recording_open:
            recording.writeframesraw(audio_data)
    samples = array("h")
    samples.frombytes(audio_data)
    if sys.byteorder == "big":
        samples.byteswap()
    if samples:
        level_peak = max(level_peak, max(abs(sample) for sample in samples))
        level_sum_squares += sum(sample * sample for sample in samples)
        level_sample_count += len(samples)

    if time.monotonic() - level_started >= 2.0:
        rms = math.sqrt(level_sum_squares / level_sample_count) if level_sample_count else 0
        rospy.loginfo("Microphone signal: peak=%d, RMS=%.1f", level_peak, rms)
        if level_peak == 0:
            rospy.logwarn("Microphone topic is receiving silent audio")
        level_started = time.monotonic()
        level_sum_squares = 0
        level_sample_count = 0
        level_peak = 0


rospy.init_node("qtrobot_microphone_test")
microphone = QT_mic_operations(on_transcription)
recording = wave.open(recording_path, "wb")
recording.setnchannels(1)
recording.setsampwidth(2)
recording.setframerate(microphone.sample_rate)
rospy.loginfo(
    "Ignoring audio below RMS %d (16-bit PCM scale)",
    microphone.min_audio_rms,
)
audio_level_subscriber = rospy.Subscriber(
    "/qt_respeaker_app/channel0",
    AudioData,
    report_audio_level,
    queue_size=50,
)
rospy.loginfo("Listening continuously to /qt_respeaker_app/channel0")
try:
    rospy.spin()
except KeyboardInterrupt:
    print("\nStopping microphone test.", flush=True)
finally:
    with recording_lock:
        recording_open = False
        recording.close()
    print(f"QTrobot microphone recording saved: {recording_path}", flush=True)
PY
