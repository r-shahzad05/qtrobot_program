#!/usr/bin/env bash
set -euo pipefail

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

python3 - <<'PY'
import os

import rospy
from qt_gesture_controller.srv import gesture_play
from qt_robot_interface.srv import emotion_show, speech_say


rospy.init_node("qtrobot_actions_test", anonymous=True)


def test_service(label, name, service_type, *arguments):
    rospy.wait_for_service(name, timeout=10.0)
    response = rospy.ServiceProxy(name, service_type)(*arguments)
    if not response.status:
        raise RuntimeError(
            f"{label} service returned unsuccessful status: {response.status!r}"
        )
    print(f"[PASS] {label}", flush=True)


test_service(
    "Speech",
    "/qt_robot/speech/say",
    speech_say,
    os.environ["QTROBOT_TEST_SPEECH"],
)
test_service(
    "Emotion",
    "/qt_robot/emotion/show",
    emotion_show,
    os.environ["QTROBOT_TEST_EMOTION"],
)
test_service(
    "Gesture",
    "/qt_robot/gesture/play",
    gesture_play,
    os.environ["QTROBOT_TEST_GESTURE"],
    1.0,
)

print("QTrobot action tests completed.", flush=True)
PY
