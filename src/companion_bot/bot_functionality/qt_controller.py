import rospy
from qt_gesture_controller.srv import gesture_play
from qt_robot_interface.srv import behavior_talk_text, emotion_show

class QT_controller:
    def __init__(self):

        self.play_gesture = rospy.ServiceProxy('/qt_robot/gesture/play', gesture_play)
        self.say_speech = rospy.ServiceProxy('/qt_robot/behavior/talkText', behavior_talk_text)
        self.emotion = rospy.ServiceProxy('/qt_robot/emotion/show', emotion_show)

    def say_text(self, text):

        try:
            rospy.wait_for_service('/qt_robot/behavior/talkText', timeout=5.0)
            res = self.say_speech(text)
            if not res.status:
                print(f"Could not say text, {text}")
        except (rospy.ROSException, rospy.ServiceException) as exc:
            rospy.logerr(f"Speech service has failed, {exc}")
            return None
        
        return res

    def show_emotion(self, emotion):

        try:
            rospy.wait_for_service('/qt_robot/emotion/show', timeout=5.0)
            res = self.emotion(emotion)
            if not res.status:
                print(f"Could not show emotion, {emotion}")
        except (rospy.ROSException, rospy.ServiceException) as exc:
            rospy.logerr(f"Emotion service has failed, {exc}")
            return None

        return res


    
    def show_gesture(self, gesture):

        try:
            rospy.wait_for_service('/qt_robot/gesture/play', timeout=5.0)
            res = self.play_gesture(gesture, 1.0)
            if not res.status:
                print(f"Could not play gesture {gesture}")
        except (rospy.ROSException, rospy.ServiceException) as exc:
            rospy.logerr(f"Gesture service has failed, {exc}")
            return None
        
        
        return res
