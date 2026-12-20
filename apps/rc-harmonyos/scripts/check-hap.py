import argparse
import json
import re
import zipfile
from hashlib import sha256
from pathlib import Path


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def check_debug_features(manifest, abc, native):
    """只检查调试包的声明和集成标记，不以字符串是否存在推断运行时行为。"""
    check(manifest['app'].get('debug') is True, '--check-debug-features requires a debug HAP')
    module = manifest['module']
    entry = next((a for a in module['abilities'] if a['name'] == module['mainElement']), None)
    check(entry and entry.get('exported') and entry.get('launchType') == 'singleton',
          'Missing exported singleton entry ability')
    check(entry.get('backgroundModes') == ['dataTransfer'], 'Expected only the data transfer background mode')
    share = {action for skill in entry['skills'] if skill.get('uris') for action in skill['actions']}
    check({'ohos.want.action.sendData', 'ohos.want.action.sendMultipleData'} <= share,
          'Missing share actions with URI filters')
    permissions = {p['name']: p for p in module['requestPermissions']}
    for name in ('ACCESS_BIOMETRIC', 'GYROSCOPE', 'LOCK_WINDOW_CURSOR', 'KEEP_BACKGROUND_RUNNING', 'MICROPHONE'):
        check(f'ohos.permission.{name}' in permissions, f'Missing permission: {name}')
    mic = permissions['ohos.permission.MICROPHONE']
    check(mic.get('reason') and mic.get('usedScene') == {'abilities': [entry['name']], 'when': 'inuse'},
          'Microphone permission must be limited to the active entry ability')

    for name in ('initSecure', 'imeTapUp', 'setAudioDeviceRate', 'pollActivity', 'setCursorLocked',
                 'mouseDelta', 'sendGamepadState', 'sendPen', 'requestMicrophone', 'microphoneStatus', 'stopMicrophone'):
        check(name.encode() in abc and name.encode() + b'\0' in native, f'Incomplete ArkTS/native bridge: {name}')
    for name in ('OH_AudioRenderer_GetSamplingRate', 'OH_WindowManager_LockCursor', 'OH_WindowManager_UnlockCursor',
                 'OH_AudioCapturer_Start', 'OH_AudioCapturer_Stop', 'OH_AudioCapturer_Release'):
        check(name.encode() + b'\0' in native, f'Missing native API: {name}')
    for name in ('HUKS_MODE_GCM', 'getUserAuthInstance', 'getPreferredOutputDeviceForRendererInfoSync',
                 'startBackgroundRunning', 'getSharedData', 'rawDeltaX', 'onFocusAxisEvent', 'GYROSCOPE',
                 'startPiP', 'getCurrentFoldCreaseRegion', 'doubleTap', 'squeeze', 'requestPermissionsFromUser'):
        check(name.encode() in abc, f'Missing ArkTS API: {name}')
    print('Debug manifest, ArkTS and native integration checks passed')


def main():
    parser = argparse.ArgumentParser(description='检查 HAP 的版本、ABI、代码与本地媒体依赖')
    parser.add_argument('hap', type=Path)
    parser.add_argument('--abi', choices=['arm64-v8a', 'x86_64'], default='arm64-v8a')
    parser.add_argument('--require-easytier', action='store_true', help='要求包内包含对应 ABI 的 EasyTier 插件')
    parser.add_argument('--check-debug-features', action='store_true', help='检查调试包的权限、系统入口和 ArkTS / N-API 连接')
    args = parser.parse_args()
    hap, abi = args.hap, args.abi
    machine = 183 if abi == 'arm64-v8a' else 62
    root = Path(__file__).resolve().parents[1]
    expected = json.loads((root / 'AppScope/app.json5').read_text(encoding='utf-8'))['app']
    with zipfile.ZipFile(hap) as package:
        check(package.testzip() is None, 'HAP CRC failure')
        manifest = json.loads(package.read('module.json'))
        app = manifest['app']
        for key in ('bundleName', 'versionName', 'versionCode'):
            check(app[key] == expected[key], f'Incorrect {key}: {app[key]}')
        check(manifest['module']['name'] == 'entry', 'Missing entry module')
        check(package.getinfo('ets/modules.abc').file_size > 0, 'Missing ArkTS bytecode')
        entries = [n for n in package.namelist() if n.endswith('/libentry.so')]
        check(entries == [f'libs/{abi}/libentry.so'], f'Unexpected ABIs: {entries}')
        native = package.read(entries[0])
        check(native[:6] == b'\x7fELF\x02\x01' and int.from_bytes(native[18:20], 'little') == machine,
              f'Expected a little-endian {abi} ELF64 library')
        for lib in ('libnative_media_vdec.so', 'libohaudio.so', 'libace_napi.z.so', 'libnative_window.so'):
            check(lib.encode() + b'\0' in native, f'Missing native dependency: {lib}')
        et_path = f'libs/{abi}/librc_easytier.so'
        foreign = [n for n in package.namelist() if n.startswith('libs/') and n.endswith('.so')
                   and not n.startswith(f'libs/{abi}/')]
        check(not foreign, f'Unexpected native ABI: {foreign}')
        if args.require_easytier:
            check(et_path in package.namelist(), f'Missing EasyTier plugin for {abi}')
        if et_path in package.namelist():
            et = package.read(et_path)
            check(et[:6] == b'\x7fELF\x02\x01' and int.from_bytes(et[18:20], 'little') == machine,
                  f'Expected a little-endian {abi} ELF64 EasyTier plugin')
            for sym in (b'rc_et_start\0', b'rc_et_stop\0', b'rc_et_ensure_forward\0', b'rc_et_status_json\0', b'rc_et_free_string\0'):
                check(sym in et, f'Missing EasyTier ABI symbol: {sym.decode()}')
        if b'libc++_shared.so\0' in native:
            check(f'libs/{abi}/libc++_shared.so' in package.namelist(), 'Missing C++ runtime')
        check(not any(re.search(r'\.(?:p12|p7b|pem|cer|csr|jks|keystore|key|huks|a)$|(?:^|/)(?:store\.json|device\.key|unlock\.vault)(?:\..*)?$', n, re.I)
                      for n in package.namelist()), 'Unexpected signing or local files')
        if args.check_debug_features:
            check_debug_features(manifest, package.read('ets/modules.abc'), native)
        print(app['bundleName'], app['versionName'], app['versionCode'], abi, hap.stat().st_size)
        print('SHA256', sha256(hap.read_bytes()).hexdigest())


if __name__ == '__main__':
    main()
