# Companion bot tests

## AI-only setup and checks

The following setup does not build the ROS workspace or require a camera:

```bash
./setup_ai_tests.sh
```

It installs the Python requirements, downloads the Vosk model and Ollama
`deepseek-r1:8b` model, and initializes DeepFace's emotion weights. Ollama
must be installed and running first.

Test the components individually:

```bash
.venv/bin/python tests/test_deepseek.py
.venv/bin/python tests/test_vosk.py
.venv/bin/python tests/test_vosk.py /path/to/mono-16-bit.wav
.venv/bin/python tests/test_deepface.py
.venv/bin/python tests/test_deepface.py /path/to/image.jpg
```

The DeepSeek check needs the Ollama service running. The Vosk check loads the
model and optionally transcribes a WAV file. The DeepFace check uses a synthetic
image by default or analyzes a supplied local image. None of these checks
starts ROS or accesses a camera.

To continuously feed the computer's microphone into the project's
`QT_mic_operations` implementation (without requiring ROS), run:

```bash
./test_vosk_microphone.sh
```

Speak, then pause. The test prints changing partial hypotheses and sends each
final transcript after two seconds without recognized text. Set `AUDIO_DEVICE`
to select an ALSA capture device. On Ctrl-C, the test saves a timestamped WAV
in the project directory and prints its path; pass `--save-wav FILE` to choose
a different path. It reports input signal levels every two seconds and warns
if the microphone is silent. By default, no audio is filtered by the RMS gate.
Set `VOSK_MIN_AUDIO_RMS` between `1` and `500` if background noise is producing
words; keep it at `0` for quiet microphones. The final transcript also
normalizes Vosk's “cutie robot(s)” rendering to “QTrobot”.
Pass `--wav FILE` to run the separate offline Vosk check.

## Camera operations

Run the ROS-backed camera test on QTPC with:

```bash
./test_camera_qtpc.sh
```

It sources ROS 1 and the QTrobot workspace, listens to
`/camera/color/image_raw`, checks that an emotion is published to
`/qt_deep_face/faces`, and commands the head toward the largest detected face.
Set `ROS_SETUP`, `CATKIN_SETUP`, `QTROBOT_PYTHON`, `CAMERA_IMAGE_TOPIC`, or
`CAMERA_TEST_DURATION` to override its defaults. The head tracking requires
`CAMERA_HFOV_RAD`, `CAMERA_VFOV_RAD`, `HEAD_YAW_LIMIT_RAD`, and
`HEAD_PITCH_LIMIT_RAD`, set from the camera calibration and the QTrobot's safe
joint limits. All four values are in radians. Optionally set
`HEAD_YAW_SIGN=-1.0` or `HEAD_PITCH_SIGN=-1.0` if the corresponding motion
direction is reversed. The test opens a `QTPC Camera Test` preview window by
default; set `CAMERA_PREVIEW=0` to disable it.

On a laptop, run:

```bash
./test_camera_laptop.sh
```

This uses a local OpenCV webcam and in-memory ROS/CvBridge stand-ins, so the
camera class's analysis logic is exercised without installing ROS or changing
the camera source. It needs the face-detection Python dependencies and a
working webcam. Set `PYTHON_BIN`, `CAMERA_INDEX`, or `CAMERA_TEST_DURATION` as
needed; set `CAMERA_PREVIEW=1` to enable the preview window when using GUI-enabled OpenCV.

On QTPC, use `./test_microphone_operations.sh` to run the ROS-backed
implementation. It listens to `/qt_respeaker_app/channel0`; speak and pause
for two seconds to see each final transcript. It also reports topic signal
levels and the active RMS threshold. It sources `/opt/ros/noetic/setup.bash`
and `~/catkin_ws/install_isolated/setup.bash`; set `ROS_SETUP` or
`CATKIN_SETUP` to use different setup files. On Ctrl-C, it saves a timestamped
WAV in the project directory and prints its path; set
`MICROPHONE_RECORDING_PATH` to choose another path. Set `VOSK_MIN_AUDIO_RMS`
if QTPC has a different noise floor. The test no longer requires
`/qt_respeaker_app/is_speaking`.

## Mocked tests

Run the unit tests that do not require QTrobot hardware or a ROS master:

```bash
python3 -m unittest discover -s tests -p "test_*.py" -v
```

## QTrobot hardware tests

The combined and individual test runners automatically source
`/opt/ros/noetic/setup.bash` followed by
`~/catkin_ws/install_isolated/setup.bash` before importing ROS. Set
`ROS_SETUP` or `QTROBOT_SETUP` if either setup file is in a different
location. Run the combined non-camera test with:

```bash
python3 tests/qtpc_full_test.py
```

It reuses the existing test routines for ROS services, speech, emotion,
gesture, microphone/Vosk, and the LLM. It asks for emotion and gesture names
available on the robot. Keep the robot's arms and nearby area clear; the
microphone check listens for 20 seconds.

To run one module at a time instead:

```bash
python3 tests/qtpc_individual_tests.py --module tts
python3 tests/qtpc_individual_tests.py --module actions
python3 tests/qtpc_individual_tests.py --module camera
python3 tests/qtpc_individual_tests.py --module microphone
python3 tests/qtpc_individual_tests.py --module llm
python3 tests/qtpc_individual_tests.py --module services
python3 tests/qtpc_individual_tests.py --module all
```

The existing `--module all` option includes the camera test; use
`qtpc_full_test.py` to run the combined checks without camera operations.

Set `VOSK_MODEL_PATH` if the Vosk model is stored outside the project. The
camera test expects `/companion_bot/detected_emotion`; start the camera node
or the full launch file in another terminal first.

To test QTrobot speech, face emotion, and gesture actions using the project's
`QT_controller`:

```bash
./test_qtrobot_actions.sh
```

This is for the robot's ROS 1 environment. It runs the `actions` module in
`qtpc_individual_tests.py`, which calls
`QT_controller.say_text`, `QT_controller.show_emotion`, and
`QT_controller.show_gesture`. By default it says a short test sentence and
uses `QT/happy` for both emotion and gesture. Set `QTROBOT_TEST_SPEECH`,
`QTROBOT_TEST_EMOTION`, or `QTROBOT_TEST_GESTURE` to change those values; use
names available on the robot. The script prints which Python interpreter and
ROS 1 package locations it uses. Project source paths are added after the
sourced ROS paths so they do not shadow ROS packages. Set `QTROBOT_PYTHON` to
the Python executable from the ROS 1 environment if the default `python3` is
not the one used by ROS. Set `QTROBOT_SETUP` if the QTrobot ROS 1 workspace
setup file is elsewhere. The script confirms that the `.srv` definitions exist
in the ROS package source, then checks the generated Python service bindings;
the `.srv` files themselves are definitions, not importable Python modules.

To list the robot's available ROS 1 emotions and gestures, run
`./list_qtrobot_actions.sh` from the project root. It gets gestures from
`/qt_robot/gesture/list`, tries a ROS1 emotion-list service if one exists, and
otherwise lists files from `/home/qtrobot/robot/data/emotions/`. If QTPC is
separate from the robot, its emotion files may not be local; mount or copy the
directory and set `QTROBOT_EMOTION_DIR`. The results are saved to
`qtrobot_actions.txt` in the project root; set `QTROBOT_ACTIONS_OUTPUT` to
change that path.


/authenticate
/controller/get_loggers
/controller/set_logger_level
/controller_manager/list_controller_types
/controller_manager/list_controllers
/controller_manager/load_controller
/controller_manager/reload_controller_libraries
/controller_manager/switch_controller
/controller_manager/unload_controller
/qt_motor/get_loggers
/qt_motor/set_logger_level
/qt_nuitrack_app/get_loggers
/qt_nuitrack_app/set_logger_level
/qt_nuitrack_app/suspend
/qt_respeaker_app/tuning/get
/qt_respeaker_app/tuning/set
/qt_respeaker_app_node_py_QTRD000613_627_11805344/get_loggers
/qt_respeaker_app_node_py_QTRD000613_627_11805344/set_logger_level
/qt_robot/audio/play
/qt_robot/audio/stop
/qt_robot/behavior/talkAudio
/qt_robot/behavior/talkText
/qt_robot/emotion/look
/qt_robot/emotion/show
/qt_robot/emotion/stop
/qt_robot/gesture/list
/qt_robot/gesture/play
/qt_robot/gesture/record
/qt_robot/gesture/save
/qt_robot/gesture/stop
/qt_robot/motors/home
/qt_robot/motors/setControlMode
/qt_robot/motors/setVelocity
/qt_robot/setting/downloadBase64
/qt_robot/setting/info
/qt_robot/setting/setVolume
/qt_robot/setting/uploadBase64
/qt_robot/speech/config
/qt_robot/speech/say
/qt_robot/speech/stop
/qt_robot_interface/get_loggers
/qt_robot_interface/set_logger_level
/qt_setting_interface/get_loggers
/qt_setting_interface/set_logger_level
/qtrobot/setting/wifi_connect
/qtrobot/setting/wifi_disconnect
/qtrobot/setting/wifi_list
/qtrobot/setting/wifi_status
/rosapi/action_servers
/rosapi/delete_param
/rosapi/get_loggers
/rosapi/get_param
/rosapi/get_param_names
/rosapi/get_time
/rosapi/has_param
/rosapi/message_details
/rosapi/node_details
/rosapi/nodes
/rosapi/publishers
/rosapi/search_param
/rosapi/service_host
/rosapi/service_node
/rosapi/service_providers
/rosapi/service_request_details
/rosapi/service_response_details
/rosapi/service_type
/rosapi/services
/rosapi/services_for_type
/rosapi/set_logger_level
/rosapi/set_param
/rosapi/subscribers
/rosapi/topic_type
/rosapi/topics
/rosapi/topics_and_raw_types
/rosapi/topics_for_type
/rosauth/get_loggers
/rosauth/set_logger_level
/rosbridge_websocket/get_loggers
/rosbridge_websocket/set_logger_level
/rosout/get_loggers
/rosout/set_logger_level
/controller
/qt_motor
/qt_nuitrack_app
/qt_respeaker_app_node_py_QTRD000613_627_11805344
/qt_robot_interface
/qt_setting_interface
/rosapi
/rosauth
/rosbridge_websocket
/rosout
