#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "${project_root}"
ros_setup="${ROS_SETUP:-/opt/ros/noetic/setup.bash}"
qtrobot_setup="${QTROBOT_SETUP:-${HOME}/catkin_ws/install_isolated/setup.bash}"
requested_ros_master_uri="${ROS_MASTER_URI:-}"
test_speech="${QTROBOT_TEST_SPEECH:-Hello, this is a QTrobot speech test.}"
test_emotion="${QTROBOT_TEST_EMOTION:-QT/happy}"
test_gesture="${QTROBOT_TEST_GESTURE:-hi}"
speech_set="${QTROBOT_TEST_SPEECH:+1}"
emotion_set="${QTROBOT_TEST_EMOTION:+1}"
gesture_set="${QTROBOT_TEST_GESTURE:+1}"

usage() {
    cat <<'EOF'
Usage: ./test_qtrobot_actions.sh [OPTIONS]

Prompt for what the QTrobot should say and do, then use the project's
QT_controller to run those actions.

Options:
  --speech TEXT    Text for the robot to say
  --emotion NAME   Emotion to show
  --gesture NAME   Gesture to play
  -h, --help       Show this help

Environment alternatives:
  QTROBOT_TEST_SPEECH
  QTROBOT_TEST_EMOTION
  QTROBOT_TEST_GESTURE
EOF
}

while (($#)); do
    case "$1" in
        --speech)
            if (($# < 2)); then
                echo "Missing value for --speech." >&2
                exit 2
            fi
            test_speech="$2"
            speech_set="1"
            shift 2
            ;;
        --emotion)
            if (($# < 2)); then
                echo "Missing value for --emotion." >&2
                exit 2
            fi
            test_emotion="$2"
            emotion_set="1"
            shift 2
            ;;
        --gesture)
            if (($# < 2)); then
                echo "Missing value for --gesture." >&2
                exit 2
            fi
            test_gesture="$2"
            gesture_set="1"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if [[ -t 0 && -t 1 ]]; then
    if [[ -z "${speech_set}" ]]; then
        read -r -e -p "What should QTrobot say? [${test_speech}] " speech_input
        if [[ -n "${speech_input}" ]]; then
            test_speech="${speech_input}"
        fi
    fi
    if [[ -z "${emotion_set}" ]]; then
        read -r -e -p "Which emotion should QTrobot show? [${test_emotion}] " emotion_input
        if [[ -n "${emotion_input}" ]]; then
            test_emotion="${emotion_input}"
        fi
    fi
    if [[ -z "${gesture_set}" ]]; then
        read -r -e -p "Which gesture should QTrobot do? [${test_gesture}] " gesture_input
        if [[ -n "${gesture_input}" ]]; then
            test_gesture="${gesture_input}"
        fi
    fi
fi

if [[ -z "${test_speech//[[:space:]]/}" ]]; then
    echo "Speech text cannot be empty." >&2
    exit 2
fi
if [[ -z "${test_emotion//[[:space:]]/}" ]]; then
    echo "Emotion name cannot be empty." >&2
    exit 2
fi
if [[ -z "${test_gesture//[[:space:]]/}" ]]; then
    echo "Gesture name cannot be empty." >&2
    exit 2
fi

export QTROBOT_TEST_SPEECH="${test_speech}"
export QTROBOT_TEST_EMOTION="${test_emotion}"
export QTROBOT_TEST_GESTURE="${test_gesture}"

if [[ ! -f "${ros_setup}" ]]; then
    echo "ROS setup file not found: ${ros_setup}" >&2
    echo "Expected setup: /opt/ros/noetic/setup.bash" >&2
    echo "Set ROS_SETUP only if your ROS 1 setup is elsewhere." >&2
    exit 1
fi

if [[ ! -f "${qtrobot_setup}" ]]; then
    echo "QTrobot workspace setup file not found: ${qtrobot_setup}" >&2
    echo "Expected setup: ~/catkin_ws/install_isolated/setup.bash" >&2
    echo "Set QTROBOT_SETUP only if your workspace setup is elsewhere." >&2
    exit 1
fi

# Source these setup files before any ROS package checks or robot actions.
source "${ros_setup}"
source "${qtrobot_setup}"
export ROS_SETUP="${ros_setup}"
export QTROBOT_SETUP="${qtrobot_setup}"
export _QTPC_INDIVIDUAL_TESTS_ROS_SOURCED=1
if [[ -n "${requested_ros_master_uri}" ]]; then
    export ROS_MASTER_URI="${requested_ros_master_uri}"
else
    export ROS_MASTER_URI="${ROS_MASTER_URI:-http://QTRP.local:11311}"
fi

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

echo "Testing QTrobot speech, emotion, and gesture simultaneously."
echo "Speech: ${QTROBOT_TEST_SPEECH}"
echo "Emotion: ${QTROBOT_TEST_EMOTION}"
echo "Gesture: ${QTROBOT_TEST_GESTURE}"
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

echo "Checking QTrobot ROS services on ${ROS_MASTER_URI}..."
if ! rosservice list >/dev/null 2>&1; then
    echo "Cannot contact the ROS master at ${ROS_MASTER_URI}." >&2
    echo "Start the QTrobot ROS services or set ROS_MASTER_URI to the robot master." >&2
    exit 1
fi

service_list="$(rosservice list)"
missing_services=()
for service in \
    "/qt_robot/speech/say" \
    "/qt_robot/emotion/show" \
    "/qt_robot/gesture/play"; do
    if grep -Fxq "${service}" <<<"${service_list}"; then
        echo "ROS service available: ${service}"
    else
        echo "ROS service unavailable: ${service}" >&2
        missing_services+=("${service}")
    fi
done

if ((${#missing_services[@]})); then
    echo "The robot action test cannot run until these ROS services are advertised:" >&2
    printf '  %s\n' "${missing_services[@]}" >&2
    echo "Check that the QTrobot interface nodes/controllers are running." >&2
    exit 1
fi

"${python_bin}" "${project_root}/tests/qtpc_individual_tests.py" --module actions
