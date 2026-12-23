#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ros_setup="${ROS_SETUP:-/opt/ros/noetic/setup.bash}"
qtrobot_setup="${QTROBOT_SETUP:-${HOME}/catkin_ws/install_isolated/setup.bash}"
catkin_setup="${CATKIN_SETUP:-${project_root}/devel/setup.bash}"
vosk_model_path="${VOSK_MODEL_PATH:-${project_root}/vosk-model-en-us-0.22}"
camera_topic="${CAMERA_TOPIC:-/camera/color/image_raw}"

usage() {
    cat <<EOF
Usage:
  $0 check    Check ROS 1, QTrobot topics, Python dependencies, and models
  $0 run      Run the companion bot using ROS 1

Optional environment variables:
  ROS_SETUP       ROS 1 setup file (default: /opt/ros/noetic/setup.bash)
  QTROBOT_SETUP   QTrobot workspace setup file (default: \${HOME}/catkin_ws/install_isolated/setup.bash)
  CATKIN_SETUP    catkin setup file (default: ${project_root}/devel/setup.bash)
  CAMERA_TOPIC    camera image topic (default: /camera/color/image_raw)
  VOSK_MODEL_PATH Vosk model directory (default: ${project_root}/vosk-model-en-us-0.22)
EOF
}

check_file() {
    if [[ ! -f "$1" ]]; then
        echo "Required file not found: $1" >&2
        exit 1
    fi
}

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

check_setup() {
    check_file "${ros_setup}"
    check_file "${qtrobot_setup}"
    check_file "${catkin_setup}"
    source "${ros_setup}"
    source "${qtrobot_setup}"
    source "${catkin_setup}"
    export ROS_MASTER_URI="${ROS_MASTER_URI:-http://QTRP.local:11311}"

    if ! command -v rostopic >/dev/null 2>&1; then
        echo "rostopic is unavailable; ensure ROS 1 is installed and sourced." >&2
        exit 1
    fi

    if ! command -v roslaunch >/dev/null 2>&1; then
        echo "roslaunch is unavailable; install the ROS 1 desktop/roslaunch packages." >&2
        exit 1
    fi

    if ! rostopic list >/dev/null 2>&1; then
        echo "Cannot contact the ROS master. Start the QTrobot ROS 1 drivers and check ROS_MASTER_URI." >&2
        exit 1
    fi

    check_topic_type "${camera_topic}" "sensor_msgs/Image"
    check_topic_type "/qt_respeaker_app/is_speaking" "std_msgs/Bool"
    check_topic_type "/qt_respeaker_app/channel0" "audio_common_msgs/AudioData"

    if [[ ! -d "${vosk_model_path}" ]]; then
        echo "Vosk model directory not found: ${vosk_model_path}" >&2
        exit 1
    fi

    if ! command -v ollama >/dev/null 2>&1; then
        echo "Ollama is not installed or is not on PATH." >&2
        exit 1
    fi

    if ! ollama show "deepseek-r1:8b" >/dev/null 2>&1; then
        echo "Ollama is unavailable or model deepseek-r1:8b is missing." >&2
        exit 1
    fi

    export PYTHONPATH="${PYTHONPATH:+${PYTHONPATH}:}${project_root}/src/companion_bot/scripts:${project_root}/src"
    export VOSK_MODEL_PATH="${vosk_model_path}"
    export PYTHONDONTWRITEBYTECODE=1

    python3 - <<'PY'
import importlib

modules = (
    "rospy",
    "cv_bridge",
    "sensor_msgs.msg",
    "std_msgs.msg",
    "audio_common_msgs.msg",
    "qt_robot_interface.srv",
    "qt_gesture_controller.srv",
    "deepface",
    "ollama",
    "vosk",
    "camera_operations_ros1",
    "companion_bot.bot_functionality.llm_client",
    "companion_bot.bot_functionality.microphone_operations",
    "companion_bot.bot_functionality.qt_controller",
)

for module in modules:
    importlib.import_module(module)
    print(f"OK: {module}")
PY

    echo "ROS 1 runtime checks passed."
}

case "${1:-}" in
    check)
        check_setup
        ;;
    run)
        check_setup
        exec roslaunch companion_bot companion_bot.launch \
            camera_topic:="${camera_topic}"
        ;;
    *)
        usage
        exit 2
        ;;
esac
