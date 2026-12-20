"""构建鸿蒙真机或模拟器的静态库，供 entry 的 CMake 工程链接。"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess

APP = Path(__file__).resolve().parents[1]
ROOT = APP.parents[1]
ARCHES = {'arm64-v8a': 'aarch64', 'x86_64': 'x86_64'}


def build(ndk, abi, profile):
    arch = ARCHES[abi]
    target = f'{arch}-unknown-linux-ohos'
    tools = ndk / 'llvm' / 'bin'
    suffix = '.exe' if os.name == 'nt' else ''
    clang = tools / ('clang' + suffix)
    ar = tools / ('llvm-ar' + suffix)
    for path in (clang, ar, ndk / 'sysroot'):
        if not path.exists():
            raise SystemExit(f'Missing NDK component: {path}')
    platform = target.replace('-', '_')
    env = os.environ.copy()
    flags = f'--target={arch}-linux-ohos --sysroot="{(ndk / "sysroot").as_posix()}" -fPIC'
    if profile != 'debug':
        flags += ' -O2'
    env.update({
        'CC_SHELL_ESCAPED_FLAGS': '1',
        f'CC_{platform}': str(clang), f'AR_{platform}': str(ar),
        f'CFLAGS_{platform}': flags,
        f'CXX_{platform}': str(tools / ('clang++' + suffix)), f'CXXFLAGS_{platform}': flags,
        'CARGO_PROFILE_DEV_DEBUG': '0',
        'CARGO_TARGET_DIR': str(ROOT / 'target'),
    })
    # rc-ios 是无 UIKit 依赖的 C ABI 静态库，直接复用它和对应的头文件。
    cmd = ['cargo', 'build', '--locked', '--target', target, '-p', 'rc-ios']
    if profile != 'debug':
        cmd.extend(['--profile', profile])
    subprocess.run(cmd, cwd=ROOT, env=env, check=True)
    source = ROOT / 'target' / target / profile / 'librc_ios.a'
    output = APP / 'entry' / 'build-native' / abi / 'librc_core.a'
    output.parent.mkdir(exist_ok=True, parents=True)
    if not output.exists() or source.stat().st_mtime_ns != output.stat().st_mtime_ns or source.stat().st_size != output.stat().st_size:
        shutil.copy2(source, output)
    print(f'{output}: {output.stat().st_size} bytes ({profile})')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ndk', default=os.environ.get('OHOS_NDK_HOME'), type=Path)
    parser.add_argument('--abi', choices=ARCHES, default='arm64-v8a')
    parser.add_argument('--profile', choices=['debug', 'ohos-fast', 'ios-dist'], default='ohos-fast')
    args = parser.parse_args()
    if not args.ndk:
        parser.error('Pass --ndk or set OHOS_NDK_HOME to the native directory')
    build(args.ndk.resolve(), args.abi, args.profile)


if __name__ == '__main__':
    main()
