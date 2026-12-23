#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ros_setup="${ROS_SETUP:-/opt/ros/noetic/setup.bash}"
catkin_setup="${CATKIN_SETUP:-${HOME}/catkin_ws/install_isolated/setup.bash}"
python_bin="${QTROBOT_PYTHON:-python3}"
image_topic="${CAMERA_IMAGE_TOPIC:-/camera/color/image_raw}"
test_duration="${CAMERA_TEST_DURATION:-30}"
camera_preview="${CAMERA_PREVIEW:-1}"
camera_hfov_rad="${CAMERA_HFOV_RAD:-1.0}"
camera_vfov_rad="${CAMERA_VFOV_RAD:-1.0}"
head_yaw_limit_rad="${HEAD_YAW_LIMIT_RAD:-1.0}"
head_pitch_limit_rad="${HEAD_PITCH_LIMIT_RAD:-1.0}"
head_yaw_sign="${HEAD_YAW_SIGN:--1.0}"
head_pitch_sign="${HEAD_PITCH_SIGN:--1.0}"

usage() {
    cat <<'EOF'
Usage: ./test_camera_qtpc.sh

Runs QT_camera_ops on the QTPC using its ROS 1 camera topic and reports
emotions published to /qt_deep_face/faces. It also commands QTrobot's head to
look toward the largest detected face. The test exits unsuccessfully if no
emotion is received before timeout.

Environment:
  ROS_SETUP             ROS 1 setup file (default: /opt/ros/noetic/setup.bash)
  CATKIN_SETUP          QTrobot workspace setup file
                        (default: ~/catkin_ws/install_isolated/setup.bash)
  QTROBOT_PYTHON        ROS-compatible Python executable (default: python3)
  CAMERA_IMAGE_TOPIC    Input image topic (default: /camera/color/image_raw)
  CAMERA_TEST_DURATION  Timeout in seconds (default: 30)
  CAMERA_PREVIEW        Set to 1 for a preview window (default: 1), or 0 to disable
  CAMERA_HFOV_RAD       Calibrated camera horizontal field of view in radians (required)
  CAMERA_VFOV_RAD       Calibrated camera vertical field of view in radians (required)
  HEAD_YAW_LIMIT_RAD    Safe absolute head-yaw offset in radians (required)
  HEAD_PITCH_LIMIT_RAD  Safe absolute head-pitch offset in radians (required)
  HEAD_YAW_SIGN         Set to -1.0 to reverse yaw direction (default: 1.0)
  HEAD_PITCH_SIGN       Set to -1.0 to reverse pitch direction (default: 1.0)
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
fi
if (($#)); then
    echo "Unknown argument: $1" >&2
    usage >&2
    exit 2
fi

if [[ ! -f "${ros_setup}" ]]; then
    echo "ROS setup file not found: ${ros_setup}" >&2
    echo "Set ROS_SETUP to the installed ROS 1 setup file." >&2
    exit 1
fi
source "${ros_setup}"

if [[ ! -f "${catkin_setup}" ]]; then
    echo "Catkin setup file not found: ${catkin_setup}" >&2
    echo "Set CATKIN_SETUP to the QTrobot workspace setup file." >&2
    exit 1
fi
source "${catkin_setup}"

if ! command -v "${python_bin}" >/dev/null 2>&1; then
    echo "Python executable not found: ${python_bin}" >&2
    exit 1
fi
if ! command -v rostopic >/dev/null 2>&1; then
    echo "rostopic is unavailable; check the sourced ROS 1 environment." >&2
    exit 1
fi
if ! rostopic list >/dev/null 2>&1; then
    echo "Cannot contact the ROS master. Check ROS_MASTER_URI and start the camera." >&2
    exit 1
fi

actual_type="$(rostopic type "${image_topic}" 2>&1)" || {
    echo "Cannot read camera topic type for ${image_topic}: ${actual_type}" >&2
    exit 1
}
if [[ "${actual_type}" != "sensor_msgs/Image" ]]; then
    echo "Expected ${image_topic} to have type sensor_msgs/Image, got ${actual_type}." >&2
    exit 1
fi

export PYTHONPATH="${project_root}/src${PYTHONPATH:+:${PYTHONPATH}}"
export CAMERA_IMAGE_TOPIC="${image_topic}"
export CAMERA_TEST_DURATION="${test_duration}"
export CAMERA_PREVIEW="${camera_preview}"
export CAMERA_HFOV_RAD="${camera_hfov_rad}"
export CAMERA_VFOV_RAD="${camera_vfov_rad}"
export HEAD_YAW_LIMIT_RAD="${head_yaw_limit_rad}"
export HEAD_PITCH_LIMIT_RAD="${head_pitch_limit_rad}"
export HEAD_YAW_SIGN="${head_yaw_sign}"
export HEAD_PITCH_SIGN="${head_pitch_sign}"

echo "Testing QT_camera_ops on ${image_topic} for up to ${test_duration} seconds."
echo "The robot head will move to track the largest detected face."

"${python_bin}" - <<'PY'
import math
import os
import time

import rospy
from std_msgs.msg import String
from sensor_msgs.msg import Image
from cv_bridge import CvBridge, CvBridgeError

try:
    import cv2
except ImportError as error:
    raise SystemExit(
        "OpenCV is required by DeepFace. Install requirements-face-detection.txt "
        "in the QTROBOT_PYTHON environment."
    ) from error

if not hasattr(cv2, "dnn") or not hasattr(cv2.dnn, "readNetFromCaffe"):
    raise SystemExit(
        "The active OpenCV installation lacks cv2.dnn.readNetFromCaffe, "
        "required by the SSD face detector. Install opencv-contrib-python "
        "in the QTROBOT_PYTHON environment."
    )

from companion_bot.bot_functionality.camera_operations import QT_camera_ops

image_topic = os.environ["CAMERA_IMAGE_TOPIC"]
duration = float(os.environ["CAMERA_TEST_DURATION"])
preview = os.environ.get("CAMERA_PREVIEW", "1") == "1"
received = []
latest_frame = []
preview_error = [None]

preview_bridge = CvBridge() if preview and cv2 is not None else None

parameter_values = {
    "camera_hfov_rad": os.environ["CAMERA_HFOV_RAD"],
    "camera_vfov_rad": os.environ["CAMERA_VFOV_RAD"],
    "head_yaw_limit_rad": os.environ["HEAD_YAW_LIMIT_RAD"],
    "head_pitch_limit_rad": os.environ["HEAD_PITCH_LIMIT_RAD"],
    "head_yaw_sign": os.environ["HEAD_YAW_SIGN"],
    "head_pitch_sign": os.environ["HEAD_PITCH_SIGN"],
}
missing_parameters = [
    name
    for name in (
        "camera_hfov_rad",
        "camera_vfov_rad",
        "head_yaw_limit_rad",
        "head_pitch_limit_rad",
    )
    if not parameter_values[name]
]
if missing_parameters:
    environment_names = ", ".join(name.upper() for name in missing_parameters)
    raise SystemExit(
        "Set the required calibration values in radians: "
        f"{environment_names}."
    )
try:
    parameter_values = {
        name: float(value) for name, value in parameter_values.items()
    }
except ValueError as error:
    raise SystemExit(
        "Camera FOV, head limits, and direction signs must be numeric radians."
    ) from error

for name in ("camera_hfov_rad", "camera_vfov_rad"):
    value = parameter_values[name]
    if not math.isfinite(value) or not 0.0 < value < math.pi:
        raise SystemExit(f"{name} must be a finite value between 0 and pi.")
for name in ("head_yaw_limit_rad", "head_pitch_limit_rad"):
    value = parameter_values[name]
    if not math.isfinite(value) or value <= 0.0:
        raise SystemExit(f"{name} must be a positive finite value.")
for name in ("head_yaw_sign", "head_pitch_sign"):
    if parameter_values[name] not in (-1.0, 1.0):
        raise SystemExit(f"{name} must be either 1.0 or -1.0.")


def report_emotion(message):
    received.append(message.data)
    print(f"Detected emotion (selected face): {message.data}", flush=True)


def preview_camera_frame(message):
    if not preview or cv2 is None:
        return
    try:
        latest_frame[:] = [preview_bridge.imgmsg_to_cv2(message, "bgr8")]
    except CvBridgeError as error:
        if preview_error[0] is None:
            preview_error[0] = str(error)
            print(f"WARNING: Could not convert a preview frame: {error}", flush=True)


rospy.init_node("qt_camera_operations_test", anonymous=True)
for name, value in parameter_values.items():
    rospy.set_param(f"~{name}", value)
camera = QT_camera_ops()
if image_topic != "/camera/color/image_raw":
    camera.image_sub.unregister()
    camera.image_sub = rospy.Subscriber(
        image_topic, Image, camera.image_call
    )
emotion_subscriber = rospy.Subscriber(
    "/qt_deep_face/faces", String, report_emotion, queue_size=10
)
preview_subscriber = (
    rospy.Subscriber(image_topic, Image, preview_camera_frame, queue_size=1)
    if preview and cv2 is not None
    else None
)

if preview and cv2 is not None:
    try:
        cv2.namedWindow("QTPC Camera Test", cv2.WINDOW_NORMAL)
    except cv2.error as error:
        preview_error[0] = str(error)
        print(
            "WARNING: OpenCV preview is unavailable "
            "(headless display or unsupported GUI).",
            flush=True,
        )
        cv2 = None

deadline = time.monotonic() + duration
while not rospy.is_shutdown() and time.monotonic() < deadline:
    if latest_frame:
        try:
            cv2.imshow("QTPC Camera Test", latest_frame[-1])
            if cv2.waitKey(1) & 0xFF == ord("q"):
                print("Preview closed early with q.", flush=True)
                break
        except cv2.error as error:
            if preview_error[0] is None:
                preview_error[0] = str(error)
                print(
                    "WARNING: OpenCV preview is unavailable "
                    "(headless display or unsupported GUI).",
                    flush=True,
                )
    time.sleep(0.1)

if preview and cv2 is not None:
    cv2.destroyAllWindows()
emotion_subscriber.unregister()
if preview_subscriber is not None:
    preview_subscriber.unregister()
camera.image_sub.unregister()
if not received:
    raise SystemExit(
        "No emotion received. Check that a face is visible and DeepFace "
        "can analyze frames from the camera."
    )
print(f"PASS: received {len(received)} emotion message(s).")
PY
