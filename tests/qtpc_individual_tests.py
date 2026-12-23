#!/usr/bin/env python3

import argparse
import os
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

sys.dont_write_bytecode = True


def source_ros_environment():
    if os.environ.get("_QTPC_INDIVIDUAL_TESTS_ROS_SOURCED") == "1":
        return

    ros_setup = Path(
        os.environ.get("ROS_SETUP", "/opt/ros/noetic/setup.bash")
    ).expanduser()
    qtrobot_setup = Path(
        os.environ.get(
            "QTROBOT_SETUP",
            "~/catkin_ws/install_isolated/setup.bash",
        )
    ).expanduser()
    for label, setup_file in (
        ("ROS", ros_setup),
        ("QTrobot workspace", qtrobot_setup),
    ):
        if not setup_file.is_file():
            raise SystemExit(f"{label} setup file not found: {setup_file}")

    print(
        f"Sourcing {ros_setup} and {qtrobot_setup} before ROS imports.",
        flush=True,
    )
    shell_script = (
        'set -e\n'
        'export ROS_MASTER_URI="${ROS_MASTER_URI:-http://QTRP.local:11311}"\n'
        'source "$1"\n'
        'source "$2"\n'
        'export _QTPC_INDIVIDUAL_TESTS_ROS_SOURCED=1\n'
        'shift 2\n'
        'exec "$@"\n'
    )
    os.execvpe(
        "bash",
        [
            "bash",
            "-c",
            shell_script,
            "qtpc-individual-tests",
            str(ros_setup),
            str(qtrobot_setup),
            sys.executable,
            str(Path(sys.argv[0]).resolve()),
            *sys.argv[1:],
        ],
        os.environ.copy(),
    )


source_ros_environment()

import rospy
from std_msgs.msg import String

PROJECT_ROOT = Path(__file__).resolve().parents[1]
PACKAGE_SOURCE = PROJECT_ROOT / "src"
BOT_PATH = PACKAGE_SOURCE / "companion_bot" / "bot_functionality"

package_source = str(PACKAGE_SOURCE)
sys.path[:] = [path for path in sys.path if path != package_source]
sys.path.append(package_source)

from companion_bot.bot_functionality.llm_client import llm_client
from companion_bot.bot_functionality.microphone_operations import (
    QT_mic_operations,
)
from companion_bot.bot_functionality.qt_controller import QT_controller


def ensure_ros_node():
    if not rospy.core.is_initialized():
        rospy.init_node("qtpc_individual_tests", anonymous=True)


def ok(name, detail=""):
    print(f"[PASS] {name}" + (f": {detail}" if detail else ""), flush=True)


def fail(name, detail):
    print(f"[FAIL] {name}: {detail}", flush=True)


def test_tts():
    ensure_ros_node()
    robot = QT_controller()

    try:
        result = robot.say_text("QTPC text to speech test")
        if result is None:
            fail("TTS", "speech service unavailable")
        else:
            ok("TTS", "speech service returned a result")
    except (rospy.ROSException, rospy.ServiceException) as error:
        fail("TTS", error)


def test_actions():
    ensure_ros_node()
    robot = QT_controller()
    actions = (
        (
            "Speech",
            robot.say_text,
            os.environ.get(
                "QTROBOT_TEST_SPEECH",
                "Hello, this is a QTrobot speech test.",
            ),
        ),
        (
            "Emotion",
            robot.show_emotion,
            os.environ.get("QTROBOT_TEST_EMOTION", "QT/happy"),
        ),
        (
            "Gesture",
            robot.show_gesture,
            os.environ.get("QTROBOT_TEST_GESTURE", "hi"),
        ),
    )
    failures = 0

    with ThreadPoolExecutor(max_workers=len(actions)) as executor:
        futures = {
            executor.submit(action, value): name
            for name, action, value in actions
        }

        for future in as_completed(futures):
            name = futures[future]
            try:
                result = future.result()
            except (rospy.ROSException, rospy.ServiceException) as error:
                fail(name, str(error))
                failures += 1
                continue

            if result is None:
                fail(name, "action service unavailable")
                failures += 1
            elif not result.status:
                fail(name, "action service returned unsuccessful status")
                failures += 1
            else:
                ok(name, "action completed successfully")

    if failures:
        raise SystemExit(1)


def test_services():
    ensure_ros_node()
    services = (
        "/qt_robot/speech/say",
        "/qt_robot/emotion/show",
        "/qt_robot/gesture/play",
    )

    for service in services:
        try:
            rospy.wait_for_service(service, timeout=5.0)
            ok("QTrobot service", service)
        except rospy.ROSException as error:
            fail("QTrobot service", f"{service}: {error}")


def test_camera():
    ensure_ros_node()
    received = []
    latest_frame = []
    preview = os.environ.get("CAMERA_PREVIEW", "1") == "1"

    cv2 = None
    bridge = None
    if preview:
        try:
            import cv2
            from cv_bridge import CvBridge, CvBridgeError
            from sensor_msgs.msg import Image

            bridge = CvBridge()
        except ImportError as error:
            print(f"[WARN] Camera preview unavailable: {error}", flush=True)
            cv2 = None

    subscriber = rospy.Subscriber(
        "/companion_bot/detected_emotion",
        String,
        lambda message: received.append(message.data),
        queue_size=10,
    )

    preview_subscriber = None
    if preview and cv2 is not None:
        try:
            cv2.namedWindow("QTPC Camera Test", cv2.WINDOW_NORMAL)

            def update_preview(message):
                try:
                    latest_frame[:] = [bridge.imgmsg_to_cv2(message, "bgr8")]
                except CvBridgeError as error:
                    print(
                        f"[WARN] Could not convert a camera preview frame: {error}",
                        flush=True,
                    )

            image_topic = os.environ.get(
                "CAMERA_IMAGE_TOPIC",
                "/camera/color/image_raw",
            )
            preview_subscriber = rospy.Subscriber(
                image_topic,
                Image,
                update_preview,
                queue_size=1,
            )
        except cv2.error as error:
            print(
                "[WARN] OpenCV preview is unavailable "
                f"(headless display or unsupported GUI): {error}",
                flush=True,
            )
            cv2 = None

    print("Camera test running. Look at the robot camera for 15 seconds.", flush=True)
    deadline = rospy.get_time() + 15.0
    while rospy.get_time() < deadline and not rospy.is_shutdown():
        if latest_frame and cv2 is not None:
            try:
                cv2.imshow("QTPC Camera Test", latest_frame[-1])
                if cv2.waitKey(1) & 0xFF == ord("q"):
                    break
            except cv2.error as error:
                print(
                    "[WARN] OpenCV preview is unavailable "
                    f"(headless display or unsupported GUI): {error}",
                    flush=True,
                )
                cv2 = None
        rospy.sleep(0.1)

    subscriber.unregister()
    if preview_subscriber is not None:
        preview_subscriber.unregister()
    if cv2 is not None:
        cv2.destroyAllWindows()

    if received:
        ok("Camera/emotion", f"received emotions: {', '.join(sorted(set(received)))}")
    else:
        fail("Camera/emotion", "no emotion message received; check the camera node and image topic")


def test_microphone():
    ensure_ros_node()
    transcriptions = []
    QT_mic_operations(lambda text: transcriptions.append(text))

    print("Microphone test running. Say a short sentence within 20 seconds.", flush=True)
    rospy.sleep(20.0)

    if transcriptions:
        ok("Microphone/speech recognition", transcriptions[-1])
    else:
        fail(
            "Microphone/speech recognition",
            "no transcription; check microphone topics and VOSK_MODEL_PATH",
        )


def test_llm():
    try:
        client = llm_client()
        with tempfile.TemporaryDirectory(prefix="companion-bot-llm-test-") as temp_dir:
            temp_path = Path(temp_dir)
            (temp_path / "bot_personality.txt").write_text(
                (BOT_PATH / "bot_personality.txt").read_text(encoding="utf-8"),
                encoding="utf-8",
            )
            (temp_path / "important_memories.txt").write_text(
                "",
                encoding="utf-8",
            )
            history = temp_path / "conversation_history.txt"
            history.write_text("", encoding="utf-8")
            client.module_dir = temp_path

            response, emotion, gesture = client.generate_response(
                "This is a QTPC module test.",
                "neutral",
                str(history),
            )

        ok(
            "LLM",
            f"response={response!r}, emotion={emotion}, gesture={gesture}",
        )
    except (OSError, ValueError) as error:
        fail("LLM", error)


MODULE_TESTS = {
    "tts": test_tts,
    "actions": test_actions,
    "camera": test_camera,
    "microphone": test_microphone,
    "llm": test_llm,
    "services": test_services,
}


def main():
    parser = argparse.ArgumentParser(
        description="Run one companion-bot module at a time on QTPC."
    )
    parser.add_argument(
        "--module",
        choices=[*MODULE_TESTS, "all"],
        required=True,
    )
    args = parser.parse_args()

    if args.module == "all":
        ensure_ros_node()
        for name, test in MODULE_TESTS.items():
            print(f"\n=== {name.upper()} ===", flush=True)
            test()
    else:
        MODULE_TESTS[args.module]()


if __name__ == "__main__":
    main()
