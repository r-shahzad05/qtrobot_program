#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ros_setup="${ROS_SETUP:-/opt/ros/noetic/setup.bash}"
qtrobot_setup="${QTROBOT_SETUP:-${HOME}/catkin_ws/install_isolated/setup.bash}"
emotion_dir="${QTROBOT_EMOTION_DIR:-/home/qtrobot/robot/data/emotions}"
output_file="${QTROBOT_ACTIONS_OUTPUT:-${project_root}/qtrobot_actions.txt}"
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

emotion_names=""
if [[ -d "${emotion_dir}" ]]; then
    if ! emotion_names="$(
        find "${emotion_dir}" -type f -print0 |
            sort -z |
            while IFS= read -r -d '' emotion_file; do
                relative_path="${emotion_file#"${emotion_dir}"/}"
                printf '%s\n' "${relative_path%.*}"
            done
    )"; then
        echo "Could not read emotion files from ${emotion_dir}." >&2
        status=1
    fi
else
    echo "Emotion directory not found: ${emotion_dir}" >&2
    echo "Set QTROBOT_EMOTION_DIR to the robot's emotion directory." >&2
    status=1
fi
if [[ -z "${emotion_names}" ]]; then
    echo "No emotion files found in ${emotion_dir}." >&2
    status=1
fi

if ! gesture_result="$(rosservice call "${gesture_service}" 2>&1)"; then
    gesture_result="Could not call ${gesture_service}: ${gesture_result}"
    status=1
fi

{
    printf 'QTrobot ROS1 actions\n'
    printf 'Generated: %s\n\n' "$(date --iso-8601=seconds)"
    printf 'Emotions (files in %s):\n' "${emotion_dir}"
    if [[ -n "${emotion_names}" ]]; then
        printf '%s\n' "${emotion_names}"
    else
        printf 'No emotion files found.\n'
    fi
    printf '\nGestures (service %s):\n' "${gesture_service}"
    printf '%s\n' "${gesture_result}"
} | tee "${output_file}"

printf '\nSaved action list to: %s\n' "${output_file}"
exit "${status}"
