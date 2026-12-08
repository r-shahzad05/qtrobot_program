#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "${project_root}"
ros_setup="${ROS_SETUP:-/opt/ros/noetic/setup.bash}"
qtrobot_setup="${QTROBOT_SETUP:-${HOME}/catkin_ws/install_isolated/setup.bash}"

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

if ! qt_robot_interface_source="$(rospack find qt_robot_interface 2>&1)"; then
    echo "ROS package not found: qt_robot_interface: ${qt_robot_interface_source}" >&2
    exit 1
fi

if ! qt_gesture_controller_source="$(rospack find qt_gesture_controller 2>&1)"; then
    echo "ROS package not found: qt_gesture_controller: ${qt_gesture_controller_source}" >&2
    exit 1
fi

echo "ROS package qt_robot_interface: ${qt_robot_interface_source}"
echo "ROS package qt_gesture_controller: ${qt_gesture_controller_source}"

for service_file in \
    "${qt_robot_interface_source}/srv/emotion_show.srv" \
    "${qt_robot_interface_source}/srv/speech_say.srv" \
    "${qt_gesture_controller_source}/srv/gesture_play.srv"; do
    if [[ ! -f "${service_file}" ]]; then
        echo "ROS service definition not found: ${service_file}" >&2
        exit 1
    fi
    echo "ROS service definition: ${service_file}"
done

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

required_service_types = {
    "qt_gesture_controller.srv": (qt_gesture_srv, ("gesture_play",)),
    "qt_robot_interface.srv": (
        qt_robot_srv,
        ("emotion_show", "speech_say"),
    ),
}
missing_service_types = [
    f"{module_name}.{service_type}"
    for module_name, (module, service_types) in required_service_types.items()
    for service_type in service_types
    if not hasattr(module, service_type)
]
if missing_service_types:
    print(
        "Missing ROS 1 service types: "
        + ", ".join(missing_service_types),
        flush=True,
    )
    print(
        "The sourced workspace is missing generated Python service bindings. "
        "Build qt_robot_interface in its ROS 1 catkin workspace, source that "
        "workspace's devel/setup.bash, then rerun this test.",
        flush=True,
    )
    for module_name, (module, _service_types) in required_service_types.items():
        available = sorted(
            name for name in dir(module) if not name.startswith("_")
        )
        print(f"Available in {module_name}: {', '.join(available)}", flush=True)
    raise SystemExit(1)

print("QTrobot ROS 1 service imports succeeded.")
PY

"${python_bin}" "${project_root}/tests/qtpc_individual_tests.py" --module actions
