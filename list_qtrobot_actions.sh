#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ros_setup="${ROS_SETUP:-/opt/ros/noetic/setup.bash}"
qtrobot_setup="${QTROBOT_SETUP:-${HOME}/catkin_ws/install_isolated/setup.bash}"
emotion_dir="${QTROBOT_EMOTION_DIR:-/home/qtrobot/robot/data/emotions}"
output_file="${QTROBOT_ACTIONS_OUTPUT:-${project_root}/qtrobot_actions.txt}"
emotion_list_service=""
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
emotion_source="files in ${emotion_dir}"
available_services="$(rosservice list 2>/dev/null || true)"
emotion_list_service="$(
    printf '%s\n' "${available_services}" |
        awk 'tolower($0) ~ /emotion.*list|list.*emotion/ { print; exit }'
)"
if [[ -n "${emotion_list_service}" ]]; then
    if emotion_names="$(rosservice call "${emotion_list_service}" 2>&1)" &&
        [[ -n "${emotion_names}" ]]; then
        emotion_source="ROS service ${emotion_list_service}"
    else
        emotion_names=""
    fi
fi

if [[ -z "${emotion_names}" ]]; then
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
        echo "Emotion directory not found on this machine: ${emotion_dir}" >&2
        echo "QTPC may not have the robot's emotion files locally." >&2
        echo "Set QTROBOT_EMOTION_DIR to a mounted/copied emotion directory." >&2
        status=1
    fi
    if [[ -z "${emotion_names}" ]]; then
        echo "No emotion list service or local emotion files were found." >&2
        status=1
    fi
fi

if ! gesture_result="$(rosservice call "${gesture_service}" 2>&1)"; then
    gesture_result="Could not call ${gesture_service}: ${gesture_result}"
    status=1
fi

{
    printf 'QTrobot ROS1 actions\n'
    printf 'Generated: %s\n\n' "$(date --iso-8601=seconds)"
    printf 'Emotions (%s):\n' "${emotion_source}"
    if [[ -n "${emotion_names}" ]]; then
        printf '%s\n' "${emotion_names}"
    else
        printf 'No emotion list available.\n'
    fi
    printf '\nGestures (service %s):\n' "${gesture_service}"
    printf '%s\n' "${gesture_result}"
} | tee "${output_file}"

printf '\nSaved action list to: %s\n' "${output_file}"
exit "${status}"
