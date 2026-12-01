cmake_minimum_required(VERSION 3.0.2)
project(companion_bot)

find_package(catkin REQUIRED COMPONENTS
  audio_common_msgs
  cv_bridge
  qt_gesture_controller
  qt_robot_interface
  rospy
  sensor_msgs
  std_msgs
)

catkin_python_setup()

catkin_package(
  CATKIN_DEPENDS
    audio_common_msgs
    cv_bridge
    qt_gesture_controller
    qt_robot_interface
    rospy
    sensor_msgs
    std_msgs
)

catkin_install_python(
  PROGRAMS
    scripts/companion_bot_node.py
    scripts/camera_operations_ros1.py
  DESTINATION ${CATKIN_PACKAGE_BIN_DESTINATION}
)

install(
  DIRECTORY launch/
  DESTINATION ${CATKIN_PACKAGE_SHARE_DESTINATION}/launch
)
