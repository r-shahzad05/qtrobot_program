import os
import json
import cv2
import numpy as np
import tensorflow as tf
from deepface import DeepFace
import math
import time

import rospy
from std_msgs.msg import String, Float64MultiArray
from sensor_msgs.msg import Image
from cv_bridge import CvBridge, CvBridgeError

class QT_camera_ops:
    def __init__(self):
        self.actions = ['emotion']
        self.model_name = 'VGG-Face' 
        self.backend = 'ssd'
        self.bridge = CvBridge()

        self.image_pub = rospy.Publisher('/qt_deep_face/image/out', Image, queue_size=10)
        self.face_pub = rospy.Publisher('/qt_deep_face/faces', String, queue_size=10)
        self.image_sub = rospy.Subscriber('/camera/color/image_raw', Image, self.image_call)
        self.head_pub = rospy.Publisher("/qt_robot/head_position/command", Float64MultiArray, queue_size=1)
        self.prev_proc_time = rospy.get_time()

        self.camera_hfov = rospy.get_param("~camera_hfov_rad")
        self.camera_vfov = rospy.get_param("~camera_vfov_rad")
        self.head_yaw_limit = rospy.get_param("~head_yaw_limit_rad")
        self.head_pitch_limit = rospy.get_param("~head_pitch_limit_rad")
        self.head_yaw_sign = rospy.get_param("~head_yaw_sign", 1.0)
        self.head_pitch_sign = rospy.get_param("~head_pitch_sign", 1.0)
        self.move_face = 0.25
        self.face_time = time.time()

    def look(self, region, width, height):
        x = region["x"] + region["w"] / 2.0
        y = region["y"] + region["h"] / 2.0

        fx = width / (2.0 * math.tan(self.camera_hfov / 2.0))
        fy = height / (2.0 * math.tan(self.camera_vfov / 2.0))

        yaw = self.head_yaw_sign * math.atan((x - width / 2.0) / fx)
        pitch = self.head_pitch_sign * math.atan((height / 2.0 - y) / fy)

        yaw = math.degrees(yaw)
        pitch = math.degrees(pitch)

        yaw_limit = math.degrees(self.head_yaw_limit)
        pitch_limit = math.degrees(self.head_pitch_limit)

        yaw = max(-yaw_limit, min(yaw_limit, yaw))
        pitch = max(-pitch_limit, min(pitch_limit, pitch))

        self.head_pub.publish(Float64MultiArray(data=[yaw, pitch]))


    def image_call(self,data):
        if rospy.get_time() - self.prev_proc_time < 1.0/5:
            return

        self.prev_proc_time = rospy.get_time()

        try:
            cv_image = self.bridge.imgmsg_to_cv2(data,"bgr8")
        except CvBridgeError as e:
            rospy.logerr(str(e))
            return

        rows, cols, channels = cv_image.shape

        faces = []
        fs = []

        try:
            faces = DeepFace.analyze(np.array(cv_image), actions=self.actions, enforce_detection=True, silent=True, detector_backend=self.backend)
        except Exception as exc:
            rospy.logerr(f"Deepface analysis failed, {exc}" )
            faces = []

        face_found = len(faces) > 0

        if not face_found:
            try:
                self.image_pub.publish(self.bridge.cv2_to_imgmsg(cv_image, "bgr8"))
            
            except CvBridgeError as e:
                rospy.logerr(str(e))
            
            return

        if isinstance(faces, dict):
            faces = [faces]

        valid_faces = [face for face in faces if isinstance(face,dict)]

        # get closest face through the largest box in the camera

        closest = max(valid_faces, key=lambda face:(face.get("region",{}).get("w",0) * face.get("region",{}).get("h",0)), default=None)

        if closest:
            region = closest.get("region", {})

            if time.time() >= self.face_time + self.move_face:
                self.look(region, cols, rows)
                self.face_time = time.time()
            
            emotion = closest.get("dominant_emotion")
            if emotion:
                self.face_pub.publish(String(data=emotion))



