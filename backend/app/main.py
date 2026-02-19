from fastapi import FastAPI, UploadFile, File, HTTPException, Form, BackgroundTasks
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from .services.mentalist_service import MentalistService
import os
import time
import shutil
from dotenv import load_dotenv

load_dotenv()

app = FastAPI(title="Veritas AI API")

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
        if not f.endswith(".mp3"):
            continue
        f_path = os.path.join(temp_dir, f)
        if os.stat(f_path).st_mtime < now - 3600:
            try:
                os.remove(f_path)
                print(f"[*] Purged expired evidence: {f}")
            except:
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
async def analyze_video(
    background_tasks: BackgroundTasks,
    file: UploadFile = File(...),
    style: str = Form("modern")
):
    # Schedule cleanup of old files
    background_tasks.add_task(cleanup_old_audio)

    if not file.filename.endswith(('.mp4', '.mov', '.avi', '.m4a', '.wav')):
        raise HTTPException(status_code=400, detail="Invalid file type.")
    
    file_path = f"temp/{file.filename}"
    
    with open(file_path, "wb") as buffer:
        buffer.write(await file.read())
    
    try:
        report = await mentalist_service.run_analysis(file_path, style=style)
        return report
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        if os.path.exists(file_path) and not file_path.endswith('.mp3'):
            os.remove(file_path)
