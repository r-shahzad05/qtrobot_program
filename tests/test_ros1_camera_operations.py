import importlib.util
import sys
import types
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch


CAMERA_SCRIPT = (
    Path(__file__).resolve().parents[1]
    / "src"
    / "companion_bot"
    / "scripts"
    / "camera_operations_ros1.py"
)


def load_camera_module():
    fake_rospy = types.ModuleType("rospy")
    fake_rospy.loginfo = MagicMock()
    fake_rospy.logwarn = MagicMock()
    fake_rospy.logerr = MagicMock()

    fake_cv_bridge = types.ModuleType("cv_bridge")
    fake_cv_bridge.CvBridge = type("CvBridge", (), {})
    fake_cv_bridge.CvBridgeError = type("CvBridgeError", (Exception,), {})

    fake_deepface = types.ModuleType("deepface")
    fake_deepface.DeepFace = types.SimpleNamespace(
        analyze=MagicMock()
    )

    fake_sensor_msgs = types.ModuleType("sensor_msgs")
    fake_sensor_msgs_msg = types.ModuleType("sensor_msgs.msg")
    fake_sensor_msgs_msg.Image = type("Image", (), {})
    fake_sensor_msgs.msg = fake_sensor_msgs_msg

    fake_std_msgs = types.ModuleType("std_msgs")
    fake_std_msgs_msg = types.ModuleType("std_msgs.msg")
    fake_std_msgs_msg.String = type("String", (), {})
    fake_std_msgs.msg = fake_std_msgs_msg

    modules = {
        "rospy": fake_rospy,
        "cv_bridge": fake_cv_bridge,
        "deepface": fake_deepface,
        "sensor_msgs": fake_sensor_msgs,
        "sensor_msgs.msg": fake_sensor_msgs_msg,
        "std_msgs": fake_std_msgs,
        "std_msgs.msg": fake_std_msgs_msg,
    }

    spec = importlib.util.spec_from_file_location(
        "camera_operations_ros1_under_test",
        CAMERA_SCRIPT,
    )
    module = importlib.util.module_from_spec(spec)
    with patch.dict(sys.modules, modules):
        spec.loader.exec_module(module)
    return module


class Ros1CameraOperationsTests(unittest.TestCase):
    def setUp(self):
        self.module = load_camera_module()

    def test_analyze_face_selects_largest_face(self):
        self.module.DeepFace.analyze.return_value = [
            {
                "dominant_emotion": "happy",
                "region": {"x": 1, "y": 2, "w": 10, "h": 10},
            },
            {
                "dominant_emotion": "sad",
                "region": {"x": 3, "y": 4, "w": 20, "h": 20},
            },
        ]
        detector = object.__new__(self.module.FaceDetector)

        result = detector.analyze_face(object())

        self.assertEqual(
            result,
            ("sad", {"x": 3, "y": 4, "w": 20, "h": 20}),
        )

    def test_analyze_face_accepts_nested_deepface_results(self):
        self.module.DeepFace.analyze.return_value = [[
            {
                "dominant_emotion": "neutral",
                "region": {"x": 0, "y": 0, "w": 5, "h": 8},
            }
        ]]
        detector = object.__new__(self.module.FaceDetector)

        result = detector.analyze_face(object())

        self.assertEqual(
            result,
            ("neutral", {"x": 0, "y": 0, "w": 5, "h": 8}),
        )

    def test_image_callback_publishes_detected_emotion(self):
        detector = object.__new__(self.module.FaceDetector)
        detector.analysis_interval = 0
        detector.last_analysis_time = 0
        detector.bridge = types.SimpleNamespace(
            imgmsg_to_cv2=MagicMock(return_value=object())
        )
        detector.emotion_publisher = types.SimpleNamespace(
            publish=MagicMock()
        )
        detector.analyze_face = MagicMock(
            return_value=(
                "happy",
                {"x": 0, "y": 0, "w": 10, "h": 10},
            )
        )

        detector.image_callback(object())

        published = detector.emotion_publisher.publish.call_args.args[0]
        self.assertEqual(published.data, "happy")
