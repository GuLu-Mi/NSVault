"""Build the shared LAN service for the app being packaged."""
import os
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parent
target, output = sys.argv[1], Path(sys.argv[2]).resolve()
def build(platform, arch, path, **extra):
    path.parent.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, GOOS=platform, GOARCH=arch, CGO_ENABLED="0")
    env.update(extra)
    flags = "-s -w"
    if platform == "android" and arch in ("arm64", "amd64"):
        flags += " -linkmode=external -extldflags=-Wl,-z,max-page-size=16384"
    subprocess.run(["go", "build", "-trimpath", "-ldflags=" + flags, "-o", str(path), "."], cwd=root, env=env, check=True)

if target == "windows":
    build("windows", "amd64", output)
elif target == "macos":
    build("darwin", "arm64", output)
elif target == "android":
    sdk = Path(os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or Path.home()/"Library/Android/sdk")
    ndk = Path(os.environ["ANDROID_NDK_HOME"]) if "ANDROID_NDK_HOME" in os.environ else max((sdk/"ndk").iterdir(),key=lambda p:tuple(int(v) for v in p.name.split(".") if v.isdigit()))
    tools = next((ndk/"toolchains/llvm/prebuilt").glob("*/bin"))
    for abi, arch, prefix in [("arm64-v8a","arm64","aarch64-linux-android"),("armeabi-v7a","arm","armv7a-linux-androideabi"),("x86_64","amd64","x86_64-linux-android"),("x86","386","i686-linux-android")]:
        cc = tools/(prefix+"28-clang"+(".cmd" if os.name=="nt" else ""))
        build("android",arch,output/abi/"libvaultsync.so",CC=str(cc),CGO_ENABLED="1")
else:
    raise ValueError(target)
