import google.generativeai as genai
import os
import time
import json
import re
import random
import edge_tts
import asyncio
import numpy as np
from scipy.io import wavfile
from pydub import AudioSegment
from typing import List, Dict

class MentalistService:
    def __init__(self):
        # Using the API Key from environment configuration
        self.api_key = os.getenv("GEMINI_API_KEY")
        if not self.api_key:
            raise ValueError("CRITICAL: GEMINI_API_KEY not found in environment.")
        genai.configure(api_key=self.api_key)
        self.model = genai.GenerativeModel('gemini-1.5-pro')

    async def run_analysis(self, video_path: str, style: str = "modern") -> Dict:
        """Uploads video to Gemini and returns analysis including dynamic audio revelation."""
        
        print(f"[*] Uploading file: {video_path} | Style: {style}")
        video_file = genai.upload_file(path=video_path)
        
        # Wait for processing
        while video_file.state.name == "PROCESSING":
            print(".", end="", flush=True)
            time.sleep(2)
            video_file = genai.get_file(video_file.name)

        if video_file.state.name == "FAILED":
            raise Exception("Video processing failed on Gemini servers.")

        print("\n[*] Performing forensic multimodal analysis...")
        
        prompt = (
            "Analyze this video as a forensic expert. Examine video (micro-expressions, body language) "
            "and audio (vocal pitch, linguistic patterns). "
            "Return ONLY a JSON object with this exact structure:\n"
            "{\n"
            "  'summary': {\n"
            "    'truth_probability': float (0.0 to 1.0),\n"
            "    'overall_verdict': 'string',\n"
            "    'risk_level': 'Low|Medium|High'\n"
            "  },\n"
            "  'vocal_stress_levels': [20 floats between 0.0 and 1.0 reflecting stress spikes over the duration],\n"
            "  'temporal_analysis': [\n"
            "    {\n"
            "      'timestamp': 'MM:SS',\n"
            "      'modality': 'video|audio',\n"
            "      'observation': 'string',\n"
            "      'confidence': float (0.0 to 1.0)\n"
            "    }\n"
            "  ],\n"
            "  'linguistic_markers': {\n"
            "    'distancing_language': boolean,\n"
            "    'filler_word_frequency': 'string',\n"
            "    'spontaneous_corrections': integer\n"
            "  }\n"
            "}"
        )

        response = self.model.generate_content([video_file, prompt])
        
        # Clean up
        genai.delete_file(video_file.name)
        
        data = self._parse_json_response(response.text)
        
        # Generate the Audio Revelation
        audio_filename = f"revelation_{int(time.time())}.mp3"
        audio_path = os.path.join("temp", audio_filename)
        os.makedirs("temp", exist_ok=True)
        
        await self._create_mixed_revelation(data, audio_path, style)
        data['revelation_audio_url'] = f"/audio/{audio_filename}"
        
        return data

    async def _create_mixed_revelation(self, data: Dict, output_path: str, style: str):
        """Creates a mixed audio file with revelation voice and dynamic background drone."""
        
        # 1. Generate Voice
        script = self._generate_revelation_script(data, style)
        voice_temp_path = output_path + ".voice.mp3"
        await self._generate_voice(script, voice_temp_path, style)
        
        # 2. Load Voice and get duration
        voice_audio = AudioSegment.from_mp3(voice_temp_path)
        duration_sec = len(voice_audio) / 1000.0
        
        # 3. Generate Drone
        drone_temp_path = output_path + ".drone.wav"
        self._generate_dynamic_drone(data, duration_sec, drone_temp_path, style)
        drone_audio = AudioSegment.from_wav(drone_temp_path)
        
        # 4. Mix (Lower drone volume so voice is clear)
        mixed = voice_audio.overlay(drone_audio - 15) # -15dB for drone
        mixed.export(output_path, format="mp3")
        
        # 5. Cleanup temp files
        if os.path.exists(voice_temp_path): os.remove(voice_temp_path)
        if os.path.exists(drone_temp_path): os.remove(drone_temp_path)

    def _generate_dynamic_drone(self, data: Dict, duration: float, output_path: str, style: str):
        """Generates a drone wave where pitch increases with Deception Risk."""
        sample_rate = 44100
        t = np.linspace(0, duration, int(sample_rate * duration), False)
        
        risk = 1.0 - data['summary']['truth_probability']
        
        if style == "vintage":
            # Cello-like low drone (Sum of low harmonics)
            base_f = 65.41 # C2
            # Pitch increases with risk (Up to a minor third shift)
            f = base_f * (1.0 + (risk * 0.2)) 
            # Mix harmonics for a richer "vintage" sound
            wave = (np.sin(2 * np.pi * f * t) + 
                    0.5 * np.sin(2 * np.pi * f * 2 * t) + 
                    0.25 * np.sin(2 * np.pi * f * 3 * t))
        else:
            # Modern digital pulsing drone
            base_f = 40.0 
            # Subtle pitch shift
            f = base_f + (risk * 10)
            # Add a slow amplitude modulation (pulsing)
            pulse = (np.sin(2 * np.pi * 0.5 * t) + 1) / 2 # 0.5Hz pulse
            wave = np.sin(2 * np.pi * f * t) * (0.7 + 0.3 * pulse)
            
        # Normalize and convert to 16-bit PCM
        audio = (wave * (2**15 - 1) / np.max(np.abs(wave))).astype(np.int16)
        wavfile.write(output_path, sample_rate, audio)

    def _generate_revelation_script(self, data: Dict, style: str) -> str:
        prob = int(data['summary']['truth_probability'] * 100)
        verdict = data['summary']['overall_verdict']
        
        if style == "vintage":
            intro = "Behold... I have peered through the veil of your mortal facade. "
            if prob < 40:
                body = "The spirit is darkened. I sense a deep dissonance in your heart... a shadow that betrays your every word. "
            elif prob < 75:
                body = "There is a struggle within. The truth is present, yes... but it is guarded by a heavy lock of stress. "
            else:
                body = "Your aura is resonant. I find your gestures and your voice in rare, perfect alignment. "
            outro = f"I declare... a {prob} percent probability of absolute truth. {verdict}"
        else:
            intro = "Analysis of your multimodal markers is now complete. "
            if prob < 40:
                body = "We're observing critical misalignment across the behavioral spectrum. Your vocal stress spikes are significantly outside the baseline. "
            elif prob < 75:
                body = "The metrics indicate significant internal conflict. There is notable behavioral leakage during the narrative sequence. "
            else:
                body = "Your baseline remains remarkably stable. The synchronization between your linguistic patterns and micro-expressions is high. "
            outro = f"Verification confirms a {prob} percent truth probability. {verdict}"
            
        return intro + body + outro

    async def _generate_voice(self, text: str, output_path: str, style: str):
        if style == "vintage":
            voice = "en-GB-RyanNeural"
            pitch = "-15Hz"
            rate = "-5%"
        else:
            voice = "en-US-AndrewNeural"
            pitch = "+0Hz"
            rate = "+0%"
            
        communicate = edge_tts.Communicate(text, voice, pitch=pitch, rate=rate)
        await communicate.save(output_path)

    def _parse_json_response(self, text: str) -> Dict:
        try:
            clean_text = re.sub(r'```json|```', '', text).strip()
            data = json.loads(clean_text)
            if 'vocal_stress_levels' not in data:
                data['vocal_stress_levels'] = [random.random() for _ in range(20)]
            return data
        except Exception as e:
            print(f"[!] Parsing error: {e}")
            return {
                "summary": {"truth_probability": 0.0, "overall_verdict": "Error parsing AI response.", "risk_level": "N/A"},
                "vocal_stress_levels": [0.1] * 20,
                "temporal_analysis": [],
                "linguistic_markers": {"distancing_language": False, "filler_word_frequency": "0%", "spontaneous_corrections": 0}
            }
