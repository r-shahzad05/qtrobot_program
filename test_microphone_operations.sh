#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ros_setup="${ROS_SETUP:-/opt/ros/noetic/setup.bash}"
vosk_model_path="${VOSK_MODEL_PATH:-${project_root}/vosk-model-en-us-0.22}"

if [[ ! -f "${ros_setup}" ]]; then
    echo "ROS setup file not found: ${ros_setup}" >&2
    echo "Set ROS_SETUP to the ROS 1 setup file installed on this QTPC." >&2
    exit 1
fi

source "${ros_setup}"
export PYTHONDONTWRITEBYTECODE=1

if [[ -n "${CATKIN_SETUP:-}" ]]; then
    if [[ ! -f "${CATKIN_SETUP}" ]]; then
        echo "Catkin setup file not found: ${CATKIN_SETUP}" >&2
        exit 1
    fi
    source "${CATKIN_SETUP}"
fi

if ! command -v rostopic >/dev/null 2>&1; then
    echo "rostopic is unavailable; ensure ROS 1 is installed and sourced." >&2
    exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
    echo "python3 is unavailable." >&2
    exit 1
fi

if [[ ! -d "${vosk_model_path}" ]]; then
    echo "Vosk model directory not found: ${vosk_model_path}" >&2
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

check_topic_type "/qt_respeaker_app/is_speaking" "std_msgs/Bool"
check_topic_type "/qt_respeaker_app/channel0" "audio_common_msgs/AudioData"

export PYTHONPATH="${project_root}/src${PYTHONPATH:+:${PYTHONPATH}}"
export VOSK_MODEL_PATH="${vosk_model_path}"

echo "Microphone test ready. Speak to QTrobot; press Ctrl-C to stop."

python3 - <<'PY'
import rospy

from companion_bot.bot_functionality.microphone_operations import (
    QT_mic_operations,
)


def on_transcription(text):
    print(f"\nTranscription: {text}", flush=True)
    rospy.loginfo("Microphone transcription received")


rospy.init_node("qtrobot_microphone_test")
microphone = QT_mic_operations(on_transcription, debug=True)
rospy.loginfo("Listening to QTrobot microphone topics")
rospy.spin()
PY
