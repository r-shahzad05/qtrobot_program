#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ros_setup="${ROS_SETUP:-/opt/ros/noetic/setup.bash}"
qtrobot_setup="${QTROBOT_SETUP:-/home/qtrobot/catkin_ws/devel/setup.bash}"

if [[ ! -f "${ros_setup}" ]]; then
    echo "ROS setup file not found: ${ros_setup}" >&2
    echo "Set ROS_SETUP to the ROS 1 setup file installed on this QTPC." >&2
    exit 1
fi

if [[ ! -f "${qtrobot_setup}" ]]; then
    echo "QTrobot workspace setup file not found: ${qtrobot_setup}" >&2
    echo "Set QTROBOT_SETUP to the QTrobot catkin workspace setup file." >&2
    exit 1
fi

source "${ros_setup}"
source "${qtrobot_setup}"

if ! command -v python3 >/dev/null 2>&1; then
    echo "python3 is unavailable." >&2
    exit 1
fi

export QTROBOT_TEST_SPEECH="${QTROBOT_TEST_SPEECH:-Hello, this is a QTrobot speech test.}"
export QTROBOT_TEST_EMOTION="${QTROBOT_TEST_EMOTION:-QT/happy}"
export QTROBOT_TEST_GESTURE="${QTROBOT_TEST_GESTURE:-QT/happy}"

echo "Testing QTrobot speech, emotion, and gesture services."
echo "Ensure the robot's arms and surrounding area are clear."

python3 "${project_root}/tests/qtpc_individual_tests.py" --module actions
