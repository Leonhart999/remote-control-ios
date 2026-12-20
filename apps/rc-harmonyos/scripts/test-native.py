"""Build host doubles against the same NDK declarations used by the app."""
import os
from pathlib import Path
import subprocess
import tempfile

app = Path(__file__).resolve().parents[1]
cpp = app / 'entry/src/main/cpp'
headers = Path(os.environ['OHOS_NDK_HOME']) / 'sysroot/usr/include'
if not (headers / 'ohaudio/native_audiocapturer.h').is_file():
    raise SystemExit('Set OHOS_NDK_HOME to the HarmonyOS native SDK directory')

with tempfile.TemporaryDirectory(dir=app) as tmp:
    for test, source in [('media-stress', 'media.cpp'), ('mic-capture', 'microphone.cpp'), ('mic-frames', None)]:
        exe = Path(tmp) / (test + ('.exe' if os.name == 'nt' else ''))
        cmd = [os.environ.get('CXX', 'clang++'), '-std=c++17', '-g', '-O1', '-Wall', '-Wextra',
               '-fsanitize=address', '-fno-omit-frame-pointer', '-pthread', '-I', str(cpp),
               '-I', str(app.parent / 'rc-ios/RcCore/include'), '-idirafter', str(headers)]
        if source:
            cmd.append(str(cpp / source))
        subprocess.run([*cmd, str(app / 'tests' / (test + '.cpp')), '-o', str(exe)], check=True)
        subprocess.run([str(exe)], timeout=90, check=True)
