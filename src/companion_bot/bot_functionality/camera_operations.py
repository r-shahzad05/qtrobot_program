import os
import json
import cv2
import numpy
import tensorflow as tf
from deepface import DeepFace

import rospy
from std_msg.msg import String
from sensor_msg.msg import Image
from cv_bridge import CvBridge, CvBridgeError

class QT_camera_ops:
    def __init__(self):
        self.actions = ['Emotion']
        self.model_name = 'VGG-Face' 
        self.backend = 'ssd'
        self.bridge = CvBridge()

        self.image_pub = rospy.Publisher('/qt_deep_face/image/out', Image, queuesize=10)
        self.face_pub = rospy.Publisher('/qt_deep_face/faces', String, queuesize=10)
        


