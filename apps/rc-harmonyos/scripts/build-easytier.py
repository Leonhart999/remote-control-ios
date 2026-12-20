"""Cross-compile rc-easytier into entry/libs/<abi>/librc_easytier.so for HarmonyOS."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess

APP = Path(__file__).resolve().parents[1]
ARCHES = {'arm64-v8a': 'aarch64', 'x86_64': 'x86_64'}


def build(ndk, plugin_repo, abi, profile):
    arch = ARCHES[abi]
    target = f'{arch}-unknown-linux-ohos'
    tools = ndk / 'llvm' / 'bin'
    suffix = '.exe' if os.name == 'nt' else ''
    clang = tools / ('clang' + suffix)
    ar = tools / ('llvm-ar' + suffix)
    sysroot = ndk / 'sysroot'
    for path in (clang, ar, sysroot):
        if not path.exists():
            raise SystemExit(f'Missing NDK component: {path}')
    if not (plugin_repo / 'rc-easytier' / 'Cargo.toml').exists():
        raise SystemExit(f'Missing rc-easytier crate under: {plugin_repo}')

    platform = target.replace('-', '_')
    target_env = target.upper().replace('-', '_')
    sysroot_str = sysroot.as_posix()
    flags = f'--target={arch}-linux-ohos --sysroot="{sysroot_str}" -fPIC'
    if profile != 'debug':
        flags += ' -O2'
    env = os.environ.copy()
    env.update({
        'CC_SHELL_ESCAPED_FLAGS': '1',
        f'CC_{platform}': str(clang),
        f'CXX_{platform}': str(tools / ('clang++' + suffix)),
        f'AR_{platform}': str(ar),
        f'CFLAGS_{platform}': flags,
        f'CXXFLAGS_{platform}': flags,
        f'CARGO_TARGET_{target_env}_LINKER': str(clang),
        f'CARGO_TARGET_{target_env}_RUSTFLAGS': f'-C link-arg=--target={arch}-linux-ohos -C link-arg=--sysroot={sysroot_str}',
        'CARGO_PROFILE_DEV_DEBUG': '0',
    })
    cmd = ['cargo', 'build', '--lib', '-p', 'rc-easytier', '--target', target]
    if profile != 'debug':
        cmd.extend(['--profile', profile])
    subprocess.run(cmd, cwd=plugin_repo, env=env, check=True)

    source = plugin_repo / 'target' / target / profile / 'librc_easytier.so'
    output = APP / 'entry' / 'libs' / abi / 'librc_easytier.so'
    output.parent.mkdir(exist_ok=True, parents=True)
    shutil.copy2(source, output)
    print(f'{output}: {output.stat().st_size} bytes ({profile})')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ndk', default=os.environ.get('OHOS_NDK_HOME'), type=Path)
    parser.add_argument(
        '--plugin-repo',
        default=os.environ.get('RC_EASYTIER_REPO') or (APP.parents[2] / 'rc-easytier-plugin'),
        type=Path,
    )
    parser.add_argument('--abi', choices=ARCHES, default='arm64-v8a')
    parser.add_argument('--profile', choices=['debug', 'release', 'mini'], default='release')
    args = parser.parse_args()
    if not args.ndk:
        parser.error('Pass --ndk or set OHOS_NDK_HOME to the native directory')
    build(args.ndk.resolve(), args.plugin_repo.resolve(), args.abi, args.profile)


if __name__ == '__main__':
    main()
