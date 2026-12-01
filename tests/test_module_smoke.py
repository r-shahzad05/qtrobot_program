import importlib
import os
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest.mock import MagicMock

sys.dont_write_bytecode = True


PROJECT_ROOT = Path(__file__).resolve().parents[1]
BOT_PATH = PROJECT_ROOT / "src" / "companion_bot" / "bot_functionality"
sys.path.insert(0, str(BOT_PATH))


def install_module(name, **attributes):
    module = types.ModuleType(name)
    for key, value in attributes.items():
        setattr(module, key, value)
    sys.modules[name] = module
    return module


def install_ros_stubs():
    rospy = install_module("rospy")
    rospy.ROSException = type("ROSException", (Exception,), {})
    rospy.ServiceException = type("ServiceException", (Exception,), {})
    rospy.ServiceProxy = MagicMock()
    rospy.wait_for_service = MagicMock()
    rospy.loginfo = MagicMock()
    rospy.logerr = MagicMock()
    rospy.logwarn = MagicMock()
    rospy.Subscriber = MagicMock()

    rclpy = install_module("rclpy")
    rclpy.init = MagicMock()
    rclpy.shutdown = MagicMock()
    rclpy.spin = MagicMock()
    rclpy.spin_until_future_complete = MagicMock()

    rclpy_node = install_module("rclpy.node")

    class Node:
        def __init__(self, name=None):
            self.name = name

        def get_logger(self):
            logger = MagicMock()
            logger.info = MagicMock()
            logger.warning = MagicMock()
            logger.error = MagicMock()
            return logger

    rclpy_node.Node = Node
    rclpy.node = rclpy_node

    std_msgs = install_module("std_msgs")
    std_msgs_msg = install_module("std_msgs.msg")
    std_msgs_msg.String = type("String", (), {})
    std_msgs_msg.Bool = type("Bool", (), {})
    std_msgs.msg = std_msgs_msg

    audio_common_msgs = install_module("audio_common_msgs")
    audio_common_msgs_msg = install_module("audio_common_msgs.msg")
    audio_common_msgs_msg.AudioData = type("AudioData", (), {})
    audio_common_msgs.msg = audio_common_msgs_msg

    qt_robot_interface = install_module("qt_robot_interface")
    qt_robot_interface_srv = install_module("qt_robot_interface.srv")
    qt_robot_interface_srv.speech_say = type("speech_say", (), {})
    qt_robot_interface_srv.emotion_show = type("emotion_show", (), {})
    qt_robot_interface.srv = qt_robot_interface_srv

    qt_gesture_controller = install_module("qt_gesture_controller")
    qt_gesture_controller_srv = install_module("qt_gesture_controller.srv")
    qt_gesture_controller_srv.gesture_play = type("gesture_play", (), {})
    qt_gesture_controller.srv = qt_gesture_controller_srv

    qtrobot_interfaces = install_module("qtrobot_interfaces")
    qtrobot_msg = install_module("qtrobot_interfaces.msg")
    qtrobot_srv = install_module("qtrobot_interfaces.srv")

    for name in ("ImageFrameRaw", "MicEventFrame", "AudioFrameRaw"):
        setattr(qtrobot_msg, name, type(name, (), {}))

    for name in (
        "FaceLook",
        "FaceEmotionShow",
        "GestureFilePlay",
        "TtsEngineSayText",
        "FaceEmotionList",
        "GestureFileList",
    ):
        request_type = type(
            "Request",
            (),
            {
                "__init__":
                lambda self, **kwargs: self.__dict__.update(kwargs)
            },
        )
        setattr(
            qtrobot_srv,
            name,
            type(name, (), {"Request": request_type}),
        )

    qtrobot_interfaces.msg = qtrobot_msg
    qtrobot_interfaces.srv = qtrobot_srv

    deepface = install_module("deepface")
    deepface.DeepFace = type(
        "DeepFace",
        (),
        {"analyze": staticmethod(MagicMock())},
    )

    vosk = install_module("vosk")
    vosk.Model = MagicMock
    vosk.KaldiRecognizer = MagicMock


class FakeFuture:
    def __init__(self):
        self.done = MagicMock(return_value=True)
        self.result = MagicMock(return_value=None)


class LLMClientTests(unittest.TestCase):
    def setUp(self):
        ollama = install_module("ollama")
        self.ollama_client = MagicMock()
        ollama.Client = MagicMock(return_value=self.ollama_client)
        sys.modules.pop("llm_client", None)
        self.module = importlib.import_module("llm_client")

    def test_generate_response_parses_llm_format(self):
        client = self.module.llm_client()
        completion = types.SimpleNamespace(
            message=types.SimpleNamespace(
                content="0,happy,wave,Hello there"
            )
        )
        client.client.chat = MagicMock(
            return_value=completion
        )

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "bot_personality.txt").write_text("Friendly bot")
            (root / "important_memories.txt").write_text("")
            history = root / "history.txt"
            history.write_text("")
            old_cwd = os.getcwd()
            os.chdir(root)
            try:
                response = client.generate_response(
                    "Hello",
                    "neutral",
                    str(history),
                )
            finally:
                os.chdir(old_cwd)

        self.assertEqual(response, ("Hello there", "happy", "wave"))
        client.client.chat.assert_called_once()
        self.assertEqual(
            client.client.chat.call_args.kwargs["model"],
            "deepseek-r1:8b",
        )


class CameraTests(unittest.TestCase):
    def setUp(self):
        install_ros_stubs()
        sys.modules.pop("camera_operations", None)
        self.module = importlib.import_module("camera_operations")

    def test_rgb_frame_conversion(self):
        import numpy as np

        detector = object.__new__(self.module.FaceDetectorNode)
        message = types.SimpleNamespace(
            width=2,
            height=1,
            encoding="rgb8",
            data=bytes([255, 0, 0, 0, 255, 0]),
        )
        image = detector.convert_image(message)
        self.assertEqual(image.shape, (1, 2, 3))
        np.testing.assert_array_equal(
            image[0, 0],
            np.array([0, 0, 255], dtype=np.uint8),
        )

    def test_malformed_frame_is_rejected(self):
        detector = object.__new__(self.module.FaceDetectorNode)
        message = types.SimpleNamespace(
            width=2,
            height=2,
            encoding="rgb8",
            data=bytes([0, 0, 0]),
        )
        with self.assertRaises(ValueError):
            detector.convert_image(message)


class MicrophoneTests(unittest.TestCase):
    def setUp(self):
        install_ros_stubs()
        sys.modules.pop("microphone_operations", None)
        self.module = importlib.import_module("microphone_operations")

    def test_recording_starts_stops_and_buffers_audio(self):
        mic = object.__new__(self.module.QT_mic_operations)
        mic.recording = False
        mic.debug = False
        mic.audio_messages_received = 0
        mic.audio_buffer = []
        import threading

        mic.audio_lock = threading.Lock()
        mic.finish_recording = MagicMock()
        mic.detect_audio_then_record(
            types.SimpleNamespace(data=True)
        )
        mic.record_audio(
            types.SimpleNamespace(
                data=b"\x01\x02",
            )
        )
        self.assertTrue(mic.recording)
        self.assertEqual(mic.audio_buffer, [b"\x01\x02"])

        mic.detect_audio_then_record(
            types.SimpleNamespace(data=False)
        )
        mic.finish_recording.assert_called_once()

    def test_finish_recording_returns_and_logs_vosk_result(self):
        from contextlib import redirect_stdout
        from io import StringIO
        import threading
        from unittest.mock import patch

        mic = object.__new__(self.module.QT_mic_operations)
        mic.audio_buffer = [b"\x00\x00"]
        mic.audio_lock = threading.Lock()
        mic.output_path = "unused.wav"
        mic.channels = 1
        mic.sample_width = 2
        mic.sample_rate = 16000
        mic.model = object()
        mic.on_transcription = MagicMock()
        mic.debug = True

        final_result = '{"text": "hello qtrobot"}'
        recogniser = MagicMock()
        recogniser.FinalResult.return_value = final_result
        output = StringIO()

        with redirect_stdout(output):
            with patch.object(self.module.wave, "open"):
                with patch.object(
                    self.module,
                    "KaldiRecognizer",
                    return_value=recogniser,
                ):
                    text = mic.finish_recording()

        self.assertEqual(text, "hello qtrobot")
        mic.on_transcription.assert_called_once_with("hello qtrobot")
        self.assertIn(f"Vosk raw output: {final_result}", output.getvalue())
        self.module.rospy.loginfo.assert_called_once_with(
            "Vosk final result: %s",
            final_result,
        )


class ControllerTests(unittest.TestCase):
    def setUp(self):
        install_ros_stubs()
        sys.modules.pop("qt_controller", None)
        sys.modules.pop("copilot_emotion_gesturelister_QT", None)
        self.controller_module = importlib.import_module("qt_controller")

    def make_client(self):
        return types.SimpleNamespace(
            wait_for_service=MagicMock(return_value=True),
            call_async=MagicMock(return_value=FakeFuture()),
        )

    def test_qt_controller_calls_ros1_services(self):
        speech = MagicMock(return_value=types.SimpleNamespace(status=True))
        emotion = MagicMock(return_value=types.SimpleNamespace(status=True))
        gesture = MagicMock(return_value=types.SimpleNamespace(status=True))
        sys.modules["rospy"].ServiceProxy = MagicMock(
            side_effect=[gesture, speech, emotion]
        )

        controller = self.controller_module.QT_controller()
        result = controller.say_text("Hello")

        self.assertTrue(result.status)
        speech.assert_called_once_with("Hello")
        controller.show_emotion("happy")
        emotion.assert_called_once_with("happy")
        controller.show_gesture("wave")
        gesture.assert_called_once_with("wave", 1.0)
        sys.modules["rospy"].wait_for_service.assert_any_call(
            "/qt_robot/speech/say",
            timeout=5.0,
        )

    def test_robot_list_controller_handles_missing_service(self):
        module = importlib.import_module(
            "copilot_emotion_gesturelister_QT"
        )
        emotion_client = self.make_client()
        emotion_client.wait_for_service = MagicMock(return_value=False)
        emotion_client.srv_name = "/qtrobot/face/emotion/list"
        gesture_client = self.make_client()
        node = types.SimpleNamespace(
            create_client=MagicMock(
                side_effect=[emotion_client, gesture_client]
            ),
            get_logger=MagicMock(),
        )
        controller = module.QTrobotController(node)
        self.assertEqual(controller.list_emotions(), [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
