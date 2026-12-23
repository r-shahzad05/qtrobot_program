import importlib.util
import sys
import types
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch


CAMERA_MODULE = (
    Path(__file__).resolve().parents[1]
    / "src"
    / "companion_bot"
    / "bot_functionality"
    / "camera_operations.py"
)


def load_camera_module():
    fake_rospy = types.ModuleType("rospy")
    fake_rospy.get_time = MagicMock(side_effect=[1.0, 1.0])
    fake_rospy.logerr = MagicMock()

    fake_cv_bridge = types.ModuleType("cv_bridge")
    fake_cv_bridge.CvBridge = type("CvBridge", (), {})
    fake_cv_bridge.CvBridgeError = type("CvBridgeError", (Exception,), {})

    fake_deepface = types.ModuleType("deepface")
    fake_deepface.DeepFace = types.SimpleNamespace(
        analyze=MagicMock(return_value=[])
    )

    fake_sensor_msgs = types.ModuleType("sensor_msgs")
    fake_sensor_msgs_msg = types.ModuleType("sensor_msgs.msg")
    fake_sensor_msgs_msg.Image = type("Image", (), {})
    fake_sensor_msgs.msg = fake_sensor_msgs_msg

    fake_std_msgs = types.ModuleType("std_msgs")
    fake_std_msgs_msg = types.ModuleType("std_msgs.msg")
    fake_std_msgs_msg.String = type("String", (), {})
    fake_std_msgs_msg.Float64MultiArray = type("Float64MultiArray", (), {})
    fake_std_msgs.msg = fake_std_msgs_msg

    fake_numpy = types.ModuleType("numpy")
    fake_numpy.array = MagicMock(side_effect=lambda image: image)

    modules = {
        "cv2": types.ModuleType("cv2"),
        "numpy": fake_numpy,
        "tensorflow": types.ModuleType("tensorflow"),
        "deepface": fake_deepface,
        "rospy": fake_rospy,
        "cv_bridge": fake_cv_bridge,
        "sensor_msgs": fake_sensor_msgs,
        "sensor_msgs.msg": fake_sensor_msgs_msg,
        "std_msgs": fake_std_msgs,
        "std_msgs.msg": fake_std_msgs_msg,
    }

    spec = importlib.util.spec_from_file_location(
        "camera_operations_under_test",
        CAMERA_MODULE,
    )
    module = importlib.util.module_from_spec(spec)
    with patch.dict(sys.modules, modules):
        spec.loader.exec_module(module)
    return module


class CameraOperationsTests(unittest.TestCase):
    def test_no_face_republishes_original_message_without_reconversion(self):
        module = load_camera_module()
        detector = object.__new__(module.QT_camera_ops)
        detector.prev_proc_time = 0.0
        detector.bridge = types.SimpleNamespace(
            imgmsg_to_cv2=MagicMock(
                return_value=types.SimpleNamespace(shape=(10, 10, 3))
            ),
            cv2_to_imgmsg=MagicMock(
                side_effect=AssertionError("unexpected image reconversion")
            ),
        )
        detector.image_pub = types.SimpleNamespace(publish=MagicMock())
        image_message = object()

        detector.image_call(image_message)

        detector.image_pub.publish.assert_called_once_with(image_message)
        detector.bridge.cv2_to_imgmsg.assert_not_called()


if __name__ == "__main__":
    unittest.main()
