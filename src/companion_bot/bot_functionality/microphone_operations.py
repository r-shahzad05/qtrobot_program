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



class QT_mic_operations:

    def __init__(
        self,
        on_transcription: Callable[[str], None],
        debug: bool = False,
    ):
        self.on_transcription = on_transcription
        self.debug = debug

        self.recording = False
        self.last_speaking_state = None
        self.audio_messages_received = 0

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
        if self.debug and msg.data != self.last_speaking_state:
            print(f"Microphone speaking state: {msg.data}", flush=True)
            self.last_speaking_state = msg.data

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
        audio_bytes = bytes(msg.data)
        with self.audio_lock:
            self.audio_messages_received += 1
            message_count = self.audio_messages_received
            recording = self.recording
            if self.recording:
                self.audio_buffer.append(audio_bytes)

        if self.debug and (
            message_count == 1 or message_count % 100 == 0
        ):
            print(
                f"Audio topic: message {message_count}, "
                f"{len(audio_bytes)} bytes, recording={recording}",
                flush=True,
            )

    def finish_recording(self):
        with self.audio_lock:
            audio_data = b"".join(self.audio_buffer)
            self.audio_buffer.clear()

        if self.debug:
            print(f"Captured {len(audio_data)} audio bytes", flush=True)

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
        rospy.loginfo("Vosk final result: %s", final_result)
        if self.debug:
            print(f"Vosk raw output: {final_result}", flush=True)
        text = json.loads(final_result).get("text", "").strip()

        if text:
            self.on_transcription(text)
        else:
            rospy.logwarn(
                "Vosk returned no transcription for %d audio bytes",
                len(audio_data),
            )

        return text
            
