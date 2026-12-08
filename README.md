# Companion Bot

ROS 1 companion-bot nodes for LuxAI QTrobot. The repository root is the
catkin workspace; the ROS package is in `src/companion_bot`.

## Requirements

- Ubuntu and the ROS 1 distribution supported by your QTrobot installation
- `catkin_make` and `catkin_init_workspace`
- QTrobot ROS 1 interfaces, including `qt_robot_interface` and
  `qt_gesture_controller`
- Camera topic `/camera/color/image_raw` publishing `sensor_msgs/Image`
- Python dependencies from `requirements-face-detection.txt`
- A Vosk model directory and a running Ollama service with `deepseek-r1:8b`

Install ROS packages such as `rospy`, `sensor_msgs`, `std_msgs`, `cv_bridge`,
and `audio_common_msgs` through the ROS package manager for your distribution.
Install the Python requirements into the same Python environment used by ROS.

## Build

Source the ROS 1 installation, then build the catkin workspace:

```bash
source /opt/ros/noetic/setup.bash
./setup_qtrobot.sh
source devel/setup.bash
```

If your ROS distribution is not Noetic, set `ROS_SETUP` to its setup file
before running `setup_qtrobot.sh`.

## Run

Start the ROS master and QTrobot drivers using the robot's normal startup
procedure. Make sure Ollama and the Vosk model are available, then run:

```bash
source /opt/ros/noetic/setup.bash
source ~/catkin_ws/install_isolated/setup.bash
source /path/to/companion_bot/devel/setup.bash
roslaunch companion_bot companion_bot.launch
```

The launch file starts the conversation node and a camera emotion-detection
node. The default camera topic is `/camera/color/image_raw`; override it if
your robot publishes a different topic:

```bash
roslaunch companion_bot companion_bot.launch \
  camera_topic:=/your/camera/topic \
  greeting:="Hello from the companion bot" \
  speak_on_start:=true
```

The camera node publishes detected emotions on
`/companion_bot/detected_emotion`. It does not control QTrobot's gaze because
a compatible ROS 1 gaze service has not been verified.

## Runtime checks

Confirm that the expected camera and microphone topics exist:

```bash
rostopic type /camera/color/image_raw
rostopic hz /camera/color/image_raw
rostopic type /qt_respeaker_app/is_speaking
rostopic type /qt_respeaker_app/channel0
```

To run the ROS 1 setup and runtime checks:

```bash
./run_on_qtpc.sh check
./run_on_qtpc.sh run
```
