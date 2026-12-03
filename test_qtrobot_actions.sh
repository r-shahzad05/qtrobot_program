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

if [[ -n "${QTROBOT_PYTHON:-}" ]]; then
    python_bin="${QTROBOT_PYTHON}"
elif command -v python3 >/dev/null 2>&1; then
    python_bin="$(command -v python3)"
else
    echo "python3 is unavailable." >&2
    exit 1
fi

if [[ ! -x "${python_bin}" ]]; then
    echo "QTrobot Python interpreter is not executable: ${python_bin}" >&2
    echo "Set QTROBOT_PYTHON to the Python interpreter used by ROS 1." >&2
    exit 1
fi

export QTROBOT_TEST_SPEECH="${QTROBOT_TEST_SPEECH:-Hello, this is a QTrobot speech test.}"
export QTROBOT_TEST_EMOTION="${QTROBOT_TEST_EMOTION:-QT/happy}"
export QTROBOT_TEST_GESTURE="${QTROBOT_TEST_GESTURE:-QT/happy}"

echo "Testing QTrobot speech, emotion, and gesture services."
echo "Ensure the robot's arms and surrounding area are clear."
echo "Using Python: ${python_bin}"

"${python_bin}" - <<'PY'
import importlib

rospy = importlib.import_module("rospy")
qt_gesture_controller = importlib.import_module("qt_gesture_controller")
qt_robot_interface = importlib.import_module("qt_robot_interface")


def module_location(module):
    location = getattr(module, "__file__", None)
    if location is None:
        location = ", ".join(getattr(module, "__path__", ())) or "<unknown>"
    return location


print(f"rospy: {module_location(rospy)}")
print(f"qt_robot_interface: {module_location(qt_robot_interface)}")
print(f"qt_gesture_controller: {module_location(qt_gesture_controller)}")

qt_gesture_srv = importlib.import_module("qt_gesture_controller.srv")
qt_robot_srv = importlib.import_module("qt_robot_interface.srv")

print(f"qt_robot_interface.srv: {module_location(qt_robot_interface.srv)}")
print(
    "qt_gesture_controller.srv: "
    f"{module_location(qt_gesture_srv)}"
)
_ = (
    qt_gesture_srv.gesture_play,
    qt_robot_srv.emotion_show,
    qt_robot_srv.speech_say,
)

print("QTrobot ROS 1 service imports succeeded.")
PY

"${python_bin}" "${project_root}/tests/qtpc_individual_tests.py" --module actions
