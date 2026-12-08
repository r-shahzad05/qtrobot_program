import rospy
from audio_common_msgs.msg import AudioData
from std_msgs.msg import Bool
from vosk import Model, KaldiRecognizer
from array import array
import json
import math
import os
import re
from pathlib import Path
import sys
from typing import Callable
import threading
import time


def _normalize_qtrobot_name(text: str) -> str:
    return re.sub(r"\bcutie robots?\b", "QTrobot", text, flags=re.IGNORECASE)


# update so that it takes 2 second recording and transcribes them and adds to a string and if there is one empty/noting transcribeable window it finialises the string
# and sends it to the robot

class QT_mic_operations:

    def __init__(self, on_transcription: Callable[[str], None]):
        self.on_transcription = on_transcription

        self.recording = False

        self.audio_lock = threading.Lock()

        default_model = (
            Path(__file__).resolve().parents[3]
            / "vosk-model-en-us-0.22"
        )
        self.model_path = os.getenv(
            "VOSK_MODEL_PATH",
            str(default_model),
        )

        self.model = Model(model_path=self.model_path)

        self.sample_rate = 16000

        self.sample_width = 2

        self.channels = 1

        self.min_audio_rms = int(os.getenv("VOSK_MIN_AUDIO_RMS", "100"))
        if not 0 <= self.min_audio_rms <= 500:
            raise ValueError("VOSK_MIN_AUDIO_RMS must be between 0 and 500")

        self.time_block = 2

        self.final_text = ""

        self.recogniser = KaldiRecognizer(self.model, self.sample_rate)
        
        self.recogniser.SetWords(True)

        self.completed_segments = []

        self.silence_start = None

        self.speech_timer = rospy.Timer(rospy.Duration(0.1), self.check_silence)

        self.new_partial =""



        #Ros expects a messagetype, topicname,callback function, queue depth
        self.audio_input = rospy.Subscriber('/qt_respeaker_app/channel0', AudioData, self.record_audio, queue_size=50)

    def detect_audio_then_record(self, msg: Bool):
        with self.audio_lock:
            if msg.data:
                self.recording = True
                self.silence_start = None
            elif self.recording and self.silence_start is None:
                self.silence_start = time.monotonic()



        

    def record_audio(self, msg: AudioData):
        partial_log = None

        with self.audio_lock:

            audio_data = bytes(msg.data)

            if not audio_data:
                return

            if len(audio_data) % 2:
                rospy.logwarn("Ignoring audio chunk not aligned to 16-bit samples")
                return

            samples = array("h")
            samples.frombytes(audio_data)
            if sys.byteorder == "big":
                samples.byteswap()
            rms = math.sqrt(
                sum(sample * sample for sample in samples) / len(samples)
            )
            if rms < self.min_audio_rms:
                self.new_partial = ""
                return

            if self.recogniser.AcceptWaveform(audio_data):
                result = json.loads(self.recogniser.Result())
                text  =result.get("text", "").strip()
                if text:
                    self.completed_segments.append(text)
                    self.silence_start = time.monotonic()
                self.new_partial = ""

            else:
                result = json.loads(self.recogniser.PartialResult())
                partial = result.get("partial", "").strip()

                if partial:
                    if partial != self.new_partial:
                        self.silence_start = time.monotonic()
                        self.new_partial = partial
                        partial_log = partial
                else:
                    self.new_partial = ""

        if partial_log:
            rospy.loginfo("Live transcription: %s", partial_log)


    def check_silence(self, _event):
        with self.audio_lock:
            if self.silence_start is None:
                return

            elapsed = time.monotonic() - self.silence_start

            if elapsed < self.time_block:
                return

            result = json.loads(self.recogniser.FinalResult())

            final_segment = result.get("text", "").strip()

            if final_segment:
                self.completed_segments.append(final_segment)

            text = _normalize_qtrobot_name(
                " ".join(self.completed_segments).strip()
            )

            self.completed_segments.clear()
            self.silence_start = None
            self.recording = False
            self.new_partial = ""
            self.final_text = text

            self.recogniser = KaldiRecognizer(self.model, self.sample_rate)
            
            self.recogniser.SetWords(True)

        if text:
            self.on_transcription(text)
        else:                
            rospy.logwarn("No words detected in speech")


        
