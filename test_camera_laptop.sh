#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
python_bin="${PYTHON_BIN:-}"
camera_index="${CAMERA_INDEX:-0}"
test_duration="${CAMERA_TEST_DURATION:-30}"

usage() {
    cat <<'EOF'
Usage: ./test_camera_laptop.sh

Runs QT_camera_ops against a local webcam. Small in-memory ROS 1/CvBridge
stand-ins provide the ROS interfaces; no ROS installation or master is needed.
Emotions from the largest detected face are printed; head commands are mocked.

Environment:
  PYTHON_BIN            Python executable (default: .venv/bin/python if present,
                        otherwise python3)
  CAMERA_INDEX          OpenCV webcam index (default: 0)
  CAMERA_TEST_DURATION  Timeout in seconds (default: 30)
  CAMERA_PREVIEW        Set to 1 to enable preview (default: 0; requires GUI OpenCV)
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

if [[ -z "${python_bin}" ]]; then
    if [[ -x "${project_root}/.venv/bin/python" ]]; then
        python_bin="${project_root}/.venv/bin/python"
    else
        python_bin="python3"
    fi
fi
if ! command -v "${python_bin}" >/dev/null 2>&1; then
    echo "Python executable not found: ${python_bin}" >&2
    exit 1
fi

export PYTHONPATH="${project_root}/src${PYTHONPATH:+:${PYTHONPATH}}"
export CAMERA_INDEX="${camera_index}"
export CAMERA_TEST_DURATION="${test_duration}"

echo "Testing QT_camera_ops with local webcam index ${camera_index}."
echo "Look toward the camera. Press q in the preview window to stop early."

"${python_bin}" - <<'PY'
import importlib
import os
import sys
import time
import types


class LocalString:
    def __init__(self, data=""):
        self.data = data


class LocalFloat64MultiArray:
    def __init__(self, data=None):
        self.data = data or []


class LocalPublisher:
    def __init__(self, topic):
        self.topic = topic

    def publish(self, message):
        if self.topic == "/qt_deep_face/faces":
            print(
                f"Detected emotion (selected face): {message.data}",
                flush=True,
            )
            emotions.append(message.data)


class LocalCvBridge:
    def imgmsg_to_cv2(self, image, _encoding):
        return image

    def cv2_to_imgmsg(self, image, _encoding):
        return image


emotions = []
rospy = types.ModuleType("rospy")
rospy.get_time = time.time
rospy.get_param = lambda name, default=None: {
    "~camera_hfov_rad": 1.0,
    "~camera_vfov_rad": 1.0,
    "~head_yaw_limit_rad": 0.5,
    "~head_pitch_limit_rad": 0.5,
    "~head_yaw_sign": 1.0,
    "~head_pitch_sign": 1.0,
}.get(name, default)
rospy.logerr = lambda message: print(f"ERROR: {message}", file=sys.stderr)
rospy.Publisher = lambda topic, *_args, **_kwargs: LocalPublisher(topic)
rospy.Subscriber = lambda *_args, **_kwargs: object()
sys.modules["rospy"] = rospy

std_msgs = types.ModuleType("std_msgs")
std_msgs_msg = types.ModuleType("std_msgs.msg")
std_msgs_msg.String = LocalString
std_msgs_msg.Float64MultiArray = LocalFloat64MultiArray
std_msgs.msg = std_msgs_msg
sys.modules["std_msgs"] = std_msgs
sys.modules["std_msgs.msg"] = std_msgs_msg

sensor_msgs = types.ModuleType("sensor_msgs")
sensor_msgs_msg = types.ModuleType("sensor_msgs.msg")
sensor_msgs_msg.Image = type("Image", (), {})
sensor_msgs.msg = sensor_msgs_msg
sys.modules["sensor_msgs"] = sensor_msgs
sys.modules["sensor_msgs.msg"] = sensor_msgs_msg

cv_bridge = types.ModuleType("cv_bridge")
cv_bridge.CvBridge = LocalCvBridge
cv_bridge.CvBridgeError = type("CvBridgeError", (Exception,), {})
sys.modules["cv_bridge"] = cv_bridge

try:
    import cv2
except ImportError as exc:
    raise SystemExit(
        "OpenCV is required. Install the project's face-detection requirements."
    ) from exc

try:
    camera_module = importlib.import_module(
        "companion_bot.bot_functionality.camera_operations"
    )
except ImportError as exc:
    raise SystemExit(
        "Could not import the camera class or its AI dependencies. Install "
        "requirements-face-detection.txt and ensure TensorFlow is available."
    ) from exc

camera_index = int(os.environ["CAMERA_INDEX"])
duration = float(os.environ["CAMERA_TEST_DURATION"])
preview = os.environ.get("CAMERA_PREVIEW", "0") == "1"
capture = cv2.VideoCapture(camera_index)
if not capture.isOpened():
    raise SystemExit(
        f"Could not open webcam index {camera_index}. Set CAMERA_INDEX to another index."
    )

camera = camera_module.QT_camera_ops()
deadline = time.monotonic() + duration
try:
    while time.monotonic() < deadline:
        ok, frame = capture.read()
        if not ok:
            raise SystemExit("Failed to read a frame from the local webcam.")

        camera.image_call(frame)

        if preview:
            cv2.imshow("QT camera operations laptop test", frame)
            if cv2.waitKey(1) & 0xFF == ord("q"):
                break
finally:
    capture.release()
    if preview:
        cv2.destroyAllWindows()

if not emotions:
    raise SystemExit(
        "No emotion received. Ensure a face is visible, or increase "
        "CAMERA_TEST_DURATION."
    )
print(f"PASS: received {len(emotions)} emotion message(s).")
PY
