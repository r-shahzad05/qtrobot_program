#!/usr/bin/env bash
set -euo pipefail

ros_setup="${ROS_SETUP:-/opt/ros/noetic/setup.bash}"
qtrobot_setup="${QTROBOT_SETUP:-${HOME}/catkin_ws/install_isolated/setup.bash}"
emotion_dir="${QTROBOT_EMOTION_DIR:-${HOME}/robot/data/emotions}"
gesture_service="/qt_robot/gesture/list"
status=0

for setup_file in "${ros_setup}" "${qtrobot_setup}"; do
    if [[ ! -f "${setup_file}" ]]; then
        echo "Setup file not found: ${setup_file}" >&2
        exit 1
    fi
done

source "${ros_setup}"
source "${qtrobot_setup}"

if ! command -v rosservice >/dev/null 2>&1; then
    echo "rosservice is unavailable; check the sourced ROS 1 setup." >&2
    exit 1
fi

echo "QTrobot ROS1 actions"
echo
echo "Emotions (${emotion_dir}):"
if [[ -d "${emotion_dir}" ]]; then
    emotion_count=0
    while IFS= read -r -d '' emotion_file; do
        relative_path="${emotion_file#"${emotion_dir}"/}"
        emotion_name="${relative_path%.*}"
        printf '  %s\n' "${emotion_name}"
        emotion_count=$((emotion_count + 1))
    done < <(find "${emotion_dir}" -type f -print0 | sort -z)
    if ((emotion_count == 0)); then
        echo "  No emotion files found."
        status=1
    fi
else
    echo "  Emotion directory not found."
    echo "  Set QTROBOT_EMOTION_DIR to the robot's emotion directory." >&2
    status=1
fi

echo
echo "Gestures (${gesture_service}):"
if ! gesture_result="$(rosservice call "${gesture_service}" 2>&1)"; then
    printf '  Could not call %s:\n  %s\n' \
        "${gesture_service}" "${gesture_result}" >&2
    status=1
else
    printf '%s\n' "${gesture_result}"
fi

exit "${status}"
