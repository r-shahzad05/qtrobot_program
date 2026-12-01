#!/usr/bin/env python3

import time

import rospy
from cv_bridge import CvBridge, CvBridgeError
from deepface import DeepFace
from sensor_msgs.msg import Image
from std_msgs.msg import String


class FaceDetector:
    def __init__(self):
        self.analysis_interval = float(
            rospy.get_param("~analysis_interval", 0.5)
        )
        if self.analysis_interval < 0:
            raise ValueError("~analysis_interval must be >= 0")

        self.image_topic = rospy.get_param(
            "~image_topic",
            "/camera/color/image_raw",
        )
        self.emotion_topic = rospy.get_param(
            "~emotion_topic",
            "/companion_bot/detected_emotion",
        )

        self.bridge = CvBridge()
        self.last_analysis_time = 0.0
        self.emotion_publisher = rospy.Publisher(
            self.emotion_topic,
            String,
            queue_size=10,
        )
        self.image_subscriber = rospy.Subscriber(
            self.image_topic,
            Image,
            self.image_callback,
            queue_size=1,
        )

        rospy.loginfo(
            "Face detector subscribed to %s and publishing to %s",
            self.image_topic,
            self.emotion_topic,
        )
        rospy.logwarn(
            "Gaze control is disabled until a ROS 1 gaze service and "
            "request type are confirmed."
        )

    def image_callback(self, message):
        current_time = time.monotonic()
        if current_time - self.last_analysis_time < self.analysis_interval:
            return

        self.last_analysis_time = current_time

        try:
            image = self.bridge.imgmsg_to_cv2(
                message,
                desired_encoding="bgr8",
            )
        except CvBridgeError as error:
            rospy.logerr("Could not convert camera frame: %s", error)
            return

        try:
            result = self.analyze_face(image)
        except (KeyError, TypeError, ValueError) as error:
            rospy.logerr("Could not interpret DeepFace result: %s", error)
            return

        if result is None:
            return

        emotion, _face_region = result
        emotion_message = String()
        emotion_message.data = emotion
        self.emotion_publisher.publish(emotion_message)
        rospy.loginfo("Detected emotion: %s", emotion)

    def analyze_face(self, image):
        results = DeepFace.analyze(
            img_path=image,
            actions=["emotion"],
            detector_backend="opencv",
            enforce_detection=False,
            silent=True,
        )

        valid_results = []
        for result in self.normalize_results(results):
            region = result.get("region")
            emotion = result.get("dominant_emotion")

            if not isinstance(region, dict) or not emotion:
                continue

            try:
                face_area = (
                    float(region.get("w", 0))
                    * float(region.get("h", 0))
                )
            except (TypeError, ValueError):
                continue

            if face_area > 0:
                valid_results.append(result)

        if not valid_results:
            return None

        largest_face = max(
            valid_results,
            key=lambda result: (
                float(result["region"].get("w", 0))
                * float(result["region"].get("h", 0))
            ),
        )

        return (
            str(largest_face["dominant_emotion"]),
            largest_face["region"],
        )

    @staticmethod
    def normalize_results(results):
        if results is None:
            return []

        if isinstance(results, dict):
            return [results]

        if not isinstance(results, (list, tuple)):
            raise TypeError(
                f"Unexpected DeepFace result type: {type(results).__name__}"
            )

        normalized = []
        for item in results:
            if isinstance(item, dict):
                normalized.append(item)
            elif isinstance(item, (list, tuple)):
                for nested_item in item:
                    if not isinstance(nested_item, dict):
                        raise TypeError(
                            "DeepFace returned a result that is not a mapping"
                        )
                    normalized.append(nested_item)
            else:
                raise TypeError(
                    "DeepFace returned a result that is not a mapping"
                )

        return normalized


def main():
    rospy.init_node("face_detector")
    FaceDetector()
    rospy.spin()


if __name__ == "__main__":
    main()
