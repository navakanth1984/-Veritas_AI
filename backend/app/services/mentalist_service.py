import json
import os
import random
import re
import time
from pathlib import Path
from typing import Dict, List

import edge_tts
import google.generativeai as genai
import numpy as np
from pydub import AudioSegment
from scipy.io import wavfile


class MentalistService:
    def __init__(self):
        # Using the API Key from environment configuration
        self.api_key = os.getenv("GEMINI_API_KEY")
        if not self.api_key:
            raise ValueError("CRITICAL: GEMINI_API_KEY not found in environment.")
        genai.configure(api_key=self.api_key)
        self.model = genai.GenerativeModel("gemini-1.5-pro")

    async def run_analysis(self, media_path: str, style: str = "modern") -> Dict:
        """Uploads media to Gemini and returns normalized multimodal analysis with audio revelation."""

        modality = self._detect_modality(media_path)
        print(f"[*] Uploading file: {media_path} | Modality: {modality} | Style: {style}")

        uploaded_file = genai.upload_file(path=media_path)

        # Wait for processing
        while uploaded_file.state.name == "PROCESSING":
            print(".", end="", flush=True)
            time.sleep(2)
            uploaded_file = genai.get_file(uploaded_file.name)

        if uploaded_file.state.name == "FAILED":
            raise Exception("Media processing failed on Gemini servers.")

        print("\n[*] Performing forensic multimodal analysis...")
        prompt = self._build_prompt(modality)
        response = self.model.generate_content([uploaded_file, prompt])

        # Clean up remote file
        genai.delete_file(uploaded_file.name)

        data = self._parse_json_response(response.text)
        data["input_modality"] = modality

        # Generate the Audio Revelation
        audio_filename = f"revelation_{int(time.time())}.mp3"
        audio_path = os.path.join("temp", audio_filename)
        os.makedirs("temp", exist_ok=True)

        await self._create_mixed_revelation(data, audio_path, style)
        data["revelation_audio_url"] = f"/audio/{audio_filename}"

        return data

    def _detect_modality(self, media_path: str) -> str:
        ext = Path(media_path).suffix.lower()
        if ext in {".mp4", ".mov", ".avi"}:
            return "video"
        if ext in {".wav", ".m4a", ".mp3"}:
            return "voice"
        if ext in {".jpg", ".jpeg", ".png", ".webp", ".heic"}:
            return "image"
        if ext == ".txt":
            return "handwriting"
        return "unknown"

    def _build_prompt(self, modality: str) -> str:
        shared_schema = (
            "Return ONLY valid JSON with this exact structure:\n"
            "{\n"
            "  \"summary\": {\n"
            "    \"truth_probability\": float (0.0 to 1.0),\n"
            "    \"overall_verdict\": \"string\",\n"
            "    \"risk_level\": \"Low|Medium|High\"\n"
            "  },\n"
            "  \"vocal_stress_levels\": [20 floats between 0.0 and 1.0],\n"
            "  \"temporal_analysis\": [\n"
            "    {\n"
            "      \"timestamp\": \"MM:SS\",\n"
            "      \"modality\": \"video|audio|image|handwriting\",\n"
            "      \"observation\": \"string\",\n"
            "      \"confidence\": float (0.0 to 1.0)\n"
            "    }\n"
            "  ],\n"
            "  \"linguistic_markers\": {\n"
            "    \"distancing_language\": boolean,\n"
            "    \"filler_word_frequency\": \"string\",\n"
            "    \"spontaneous_corrections\": integer\n"
            "  }\n"
            "}"
        )

        modality_instructions = {
            "video": (
                "Analyze facial movement consistency, body language cadence, and voice prosody. "
                "Avoid deterministic claims; provide probabilistic behavioral interpretation."
            ),
            "voice": (
                "Analyze prosody, hesitations, pitch variance, pacing, and lexical uncertainty markers. "
                "Derive temporal observations from the audio timeline."
            ),
            "image": (
                "Analyze posture, gaze direction, scene context, and expression tension from the still image. "
                "Use conservative confidence due to single-frame limitations."
            ),
            "handwriting": (
                "Treat uploaded text as handwriting transcription. Analyze phrasing, corrections, emotional language, "
                "and sentence stability as linguistic evidence only."
            ),
        }

        mode_prompt = modality_instructions.get(
            modality,
            "Analyze available signals conservatively and report uncertainty.",
        )

        return (
            "You are assisting with behavioral cue analysis for interview preparation and reflection. "
            "Do not diagnose mental health or claim certainty. "
            f"Primary modality: {modality}. {mode_prompt}\n"
            f"{shared_schema}"
        )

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
        mixed = voice_audio.overlay(drone_audio - 15)  # -15dB for drone
        mixed.export(output_path, format="mp3")

        # 5. Cleanup temp files
        if os.path.exists(voice_temp_path):
            os.remove(voice_temp_path)
        if os.path.exists(drone_temp_path):
            os.remove(drone_temp_path)

    def _generate_dynamic_drone(self, data: Dict, duration: float, output_path: str, style: str):
        """Generates a drone wave where pitch increases with deception risk."""
        sample_rate = 44100
        t = np.linspace(0, duration, int(sample_rate * duration), False)

        truth_probability = self._safe_probability(data.get("summary", {}).get("truth_probability"))
        risk = 1.0 - truth_probability

        if style == "vintage":
            # Cello-like low drone (Sum of low harmonics)
            base_f = 65.41  # C2
            # Pitch increases with risk (up to a minor third shift)
            f = base_f * (1.0 + (risk * 0.2))
            # Mix harmonics for a richer "vintage" sound
            wave = (
                np.sin(2 * np.pi * f * t)
                + 0.5 * np.sin(2 * np.pi * f * 2 * t)
                + 0.25 * np.sin(2 * np.pi * f * 3 * t)
            )
        else:
            # Modern digital pulsing drone
            base_f = 40.0
            f = base_f + (risk * 10)
            pulse = (np.sin(2 * np.pi * 0.5 * t) + 1) / 2  # 0.5Hz pulse
            wave = np.sin(2 * np.pi * f * t) * (0.7 + 0.3 * pulse)

        # Normalize and convert to 16-bit PCM
        audio = (wave * (2**15 - 1) / np.max(np.abs(wave))).astype(np.int16)
        wavfile.write(output_path, sample_rate, audio)

    def _generate_revelation_script(self, data: Dict, style: str) -> str:
        prob = int(self._safe_probability(data.get("summary", {}).get("truth_probability")) * 100)
        verdict = data.get("summary", {}).get("overall_verdict", "Behavioral analysis completed.")
        modality = data.get("input_modality", "media")

        if style == "vintage":
            intro = f"Behold... I have studied your {modality} traces through the veil. "
            if prob < 40:
                body = "The pattern is turbulent, with signals that do not align in harmony. "
            elif prob < 75:
                body = "There is a visible struggle between confidence and hesitation. "
            else:
                body = "Your cues are unusually consistent and steady. "
            outro = f"My reading suggests roughly {prob} percent truth alignment. {verdict}"
        else:
            intro = f"Analysis of your {modality} markers is complete. "
            if prob < 40:
                body = "We observed multiple high-risk inconsistencies across available cues. "
            elif prob < 75:
                body = "The profile indicates mixed alignment and moderate internal conflict signals. "
            else:
                body = "Most markers remain stable and mutually consistent. "
            outro = f"Estimated truth alignment is {prob} percent. {verdict}"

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
            clean_text = re.sub(r"```json|```", "", text).strip()
            data = json.loads(clean_text)
            data = self._normalize_analysis(data)
            return data
        except Exception as e:
            print(f"[!] Parsing error: {e}")
            return self._default_analysis("Error parsing AI response.")

    def _normalize_analysis(self, data: Dict) -> Dict:
        summary = data.get("summary", {})
        truth_probability = self._safe_probability(summary.get("truth_probability"))

        normalized = {
            "summary": {
                "truth_probability": truth_probability,
                "overall_verdict": summary.get("overall_verdict", "Insufficient data for confident interpretation."),
                "risk_level": self._normalize_risk(summary.get("risk_level"), truth_probability),
            },
            "vocal_stress_levels": self._normalize_stress(data.get("vocal_stress_levels")),
            "temporal_analysis": self._normalize_temporal(data.get("temporal_analysis", [])),
            "linguistic_markers": self._normalize_linguistic(data.get("linguistic_markers", {})),
        }
        return normalized

    def _normalize_stress(self, values) -> List[float]:
        if not isinstance(values, list) or not values:
            return [round(random.uniform(0.15, 0.65), 3) for _ in range(20)]

        normalized = []
        for value in values[:20]:
            normalized.append(round(self._safe_probability(value), 3))

        while len(normalized) < 20:
            normalized.append(round(normalized[-1] if normalized else 0.3, 3))

        return normalized

    def _normalize_temporal(self, entries) -> List[Dict]:
        if not isinstance(entries, list):
            return []

        normalized_entries = []
        for entry in entries[:12]:
            if not isinstance(entry, dict):
                continue
            normalized_entries.append(
                {
                    "timestamp": str(entry.get("timestamp", "00:00")),
                    "modality": str(entry.get("modality", "audio")),
                    "observation": str(entry.get("observation", "No notable marker.")),
                    "confidence": round(self._safe_probability(entry.get("confidence")), 3),
                }
            )

        return normalized_entries

    def _normalize_linguistic(self, markers: Dict) -> Dict:
        if not isinstance(markers, dict):
            markers = {}

        return {
            "distancing_language": bool(markers.get("distancing_language", False)),
            "filler_word_frequency": str(markers.get("filler_word_frequency", "unknown")),
            "spontaneous_corrections": int(markers.get("spontaneous_corrections", 0) or 0),
        }

    def _normalize_risk(self, risk, truth_probability: float) -> str:
        if isinstance(risk, str) and risk.lower() in {"low", "medium", "high"}:
            return risk.capitalize()
        if truth_probability >= 0.75:
            return "Low"
        if truth_probability >= 0.4:
            return "Medium"
        return "High"

    def _safe_probability(self, value) -> float:
        try:
            return max(0.0, min(1.0, float(value)))
        except (TypeError, ValueError):
            return 0.0

    def _default_analysis(self, verdict: str) -> Dict:
        return {
            "summary": {
                "truth_probability": 0.0,
                "overall_verdict": verdict,
                "risk_level": "High",
            },
            "vocal_stress_levels": [0.1] * 20,
            "temporal_analysis": [],
            "linguistic_markers": {
                "distancing_language": False,
                "filler_word_frequency": "0%",
                "spontaneous_corrections": 0,
            },
        }
