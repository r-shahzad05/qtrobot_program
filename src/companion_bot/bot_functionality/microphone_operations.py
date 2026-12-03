import rospy
from audio_common_msgs.msg import AudioData
from std_msgs.msg import Bool
from vosk import Model, KaldiRecognizer
import wave
import json
import os
from pathlib import Path
from typing import Callable
import threading

# update so that it takes 2 second recording and transcribes them and adds to a string and if there is one empty/noting transcribeable window it finialises the string
# and sends it to the robot

class QT_mic_operations:

    def __init__(self, on_transcription: Callable[[str], None]):
        self.on_transcription = on_transcription

        self.recording = False

        self.audio_buffer = []

        self.audio_lock = threading.Lock()

        self.output_path = str(
           Path.home() / "current_speech.wav"
        )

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



        #Ros expects a messagetype, topicname,callback function, queue depth
        self.speech_detector = rospy.Subscriber("/qt_respeaker_app/is_speaking", Bool, self.detect_audio_then_record, queue_size=10)
        self.audio_input = rospy.Subscriber('/qt_respeaker_app/channel0', AudioData, self.record_audio, queue_size=50)

    def detect_audio_then_record(self, msg: Bool):
        finished = False
        with self.audio_lock:
            if msg.data and not self.recording:
                self.audio_buffer.clear()
                self.recording = True
            elif not msg.data and self.recording:
                self.recording = False
                finished = True

        if finished:
            self.finish_recording()

        

    def record_audio(self, msg: AudioData):
        with self.audio_lock:
            if self.recording:
                self.audio_buffer.append(bytes(msg.data))

    def finish_recording(self):
        with self.audio_lock:
            audio_data = b"".join(self.audio_buffer)
            self.audio_buffer.clear()

        if not audio_data:
            rospy.logwarn("No audio bytes received during the speech event")
            return ""

        try:
            with wave.open(self.output_path, "wb") as wav:
                wav.setnchannels(self.channels)
                wav.setsampwidth(self.sample_width)
                wav.setframerate(self.sample_rate)
                wav.writeframes(audio_data)
        except (OSError, wave.Error) as exc:
            rospy.logerr("Could not write recorded audio: %s", exc)
            return None


        recogniser = KaldiRecognizer(self.model, self.sample_rate)
        recogniser.SetWords(True)
        recogniser.AcceptWaveform(audio_data)
        final_result = recogniser.FinalResult()


        print(f"Vosk raw output : {final_result}")

        text = json.loads(final_result).get("text", "").strip()

        if not text:
            print("recognised no words")
            return


        print(f"transcription: {text}")
        self.on_transcription(text)

        return text
            
