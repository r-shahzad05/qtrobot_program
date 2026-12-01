#!/usr/bin/env python3

from pathlib import Path

import rospy
from std_msgs.msg import String

from companion_bot.bot_functionality.llm_client import llm_client
from companion_bot.bot_functionality.microphone_operations import (
    QT_mic_operations,
)
from companion_bot.bot_functionality.qt_controller import QT_controller


class QTCompanionBotNode:
    def __init__(self):
        self.robot = QT_controller()
        self.llm = llm_client()
        self.latest_emotion = "neutral"

        default_history = (
            Path.home()
            / ".ros"
            / "companion_bot"
            / "conversation_history.txt"
        )
        self.history_path = Path(
            rospy.get_param(
                "~conversation_history",
                str(default_history),
            )
        ).expanduser()
        self.history_path.parent.mkdir(parents=True, exist_ok=True)
        self.history_path.touch(exist_ok=True)

        self.emotion_subscriber = rospy.Subscriber(
            "/companion_bot/detected_emotion",
            String,
            self.emotion_callback,
            queue_size=10,
        )
        self.microphone = QT_mic_operations(self.generate_robot_response)

        if rospy.get_param("~speak_on_start", True):
            greeting = rospy.get_param(
                "~greeting",
                "Hello, I am your companion bot.",
            )
            self.robot.say_text(greeting)

        rospy.loginfo("Companion bot is ready")

    def emotion_callback(self, message):
        self.latest_emotion = message.data

    def generate_robot_response(self, text):
        try:
            response, emotion, gesture = self.llm.generate_response(
                text,
                self.latest_emotion,
                str(self.history_path),
            )
        except (OSError, ValueError) as error:
            rospy.logerr("Could not generate a response: %s", error)
            return

        self.robot.say_text(response)
        self.robot.show_emotion(emotion)
        self.robot.show_gesture(gesture)


def main():
    rospy.init_node("companion_bot")
    QTCompanionBotNode()
    rospy.spin()


if __name__ == "__main__":
    main()
