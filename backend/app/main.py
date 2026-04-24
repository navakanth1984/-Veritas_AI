from fastapi import FastAPI, UploadFile, File, HTTPException, Form, BackgroundTasks
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from .services.mentalist_service import MentalistService
import os
import time
import shutil
from pathlib import Path
from uuid import uuid4
from dotenv import load_dotenv

load_dotenv()

app = FastAPI(title="Veritas AI API")

SUPPORTED_EXTENSIONS = {
    ".mp4",
    ".mov",
    ".avi",
    ".m4a",
    ".wav",
    ".mp3",
    ".jpg",
    ".jpeg",
    ".png",
    ".webp",
    ".heic",
    ".txt",  # allows handwriting transcript upload
}


# Startup Check: Verify ffmpeg for pydub
@app.on_event("startup")
async def startup_event():
    if not shutil.which("ffmpeg"):
        print("\n--- WARNING: FFMPEG NOT FOUND ---")
        print("Audio mixing (Mentalist Revelations) will fail.")
        print("Please install ffmpeg: 'choco install ffmpeg' or 'brew install ffmpeg'")
        print("---------------------------------\n")


def cleanup_old_audio():
    """Removes audio files older than 1 hour."""
    now = time.time()
    temp_dir = "temp"
    if not os.path.exists(temp_dir):
        return
    for f in os.listdir(temp_dir):
        if not f.endswith((".mp3", ".wav", ".m4a", ".txt")):
            continue
        f_path = os.path.join(temp_dir, f)
        if os.stat(f_path).st_mtime < now - 3600:
            try:
                os.remove(f_path)
                print(f"[*] Purged expired evidence: {f}")
            except OSError:
                pass


# Enable CORS for Flutter Web/Desktop
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

# Serve audio files from temp directory
os.makedirs("temp", exist_ok=True)
app.mount("/audio", StaticFiles(directory="temp"), name="audio")

mentalist_service = MentalistService()


@app.get("/")
async def root():
    return {"message": "Veritas AI Backend is running"}


@app.post("/analyze")
async def analyze_file(
    background_tasks: BackgroundTasks,
    file: UploadFile = File(...),
    style: str = Form("modern")
):
    """General analyzer for video, audio, image, and handwriting transcript files."""
    background_tasks.add_task(cleanup_old_audio)

    extension = Path(file.filename or "").suffix.lower()
    if extension not in SUPPORTED_EXTENSIONS:
        raise HTTPException(
            status_code=400,
            detail=(
                "Invalid file type. Supported extensions: "
                + ", ".join(sorted(SUPPORTED_EXTENSIONS))
            ),
        )

    safe_name = f"upload_{uuid4().hex}{extension}"
    file_path = os.path.join("temp", safe_name)

    with open(file_path, "wb") as buffer:
        buffer.write(await file.read())

    try:
        report = await mentalist_service.run_analysis(file_path, style=style)
        return report
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        if os.path.exists(file_path) and not file_path.endswith(".mp3"):
            os.remove(file_path)
