#!/usr/bin/env python3

import os
import sys

sys.dont_write_bytecode = True

import qtpc_individual_tests as individual_tests


def main():
    emotion = input("Enter an emotion name available on QTrobot: ").strip()
    gesture = input("Enter a gesture name available on QTrobot: ").strip()
    if not emotion or not gesture:
        raise SystemExit("Emotion and gesture names cannot be empty.")

    os.environ["QTROBOT_TEST_EMOTION"] = emotion
    os.environ["QTROBOT_TEST_GESTURE"] = gesture

    print(
        "The robot will move. Make sure its arms and surrounding area are clear.",
        flush=True,
    )
    individual_tests.ensure_ros_node()

    for name in ("services", "tts", "actions", "microphone", "llm"):
        print(f"\n=== {name.upper()} ===", flush=True)
        individual_tests.MODULE_TESTS[name]()


if __name__ == "__main__":
    main()
