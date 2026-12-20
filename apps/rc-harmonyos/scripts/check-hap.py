import argparse
import json
import re
import zipfile
from hashlib import sha256
from pathlib import Path


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def main():
    parser = argparse.ArgumentParser(description='检查 HAP 的版本、ABI、代码与本地媒体依赖')
    parser.add_argument('hap', type=Path)
    parser.add_argument('--abi', choices=['arm64-v8a', 'x86_64'], default='arm64-v8a')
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
        if et_path in package.namelist():
            et = package.read(et_path)
            check(et[:6] == b'\x7fELF\x02\x01' and int.from_bytes(et[18:20], 'little') == machine,
                  f'Expected a little-endian {abi} ELF64 EasyTier plugin')
            for sym in (b'rc_et_start\0', b'rc_et_stop\0', b'rc_et_ensure_forward\0', b'rc_et_status_json\0', b'rc_et_free_string\0'):
                check(sym in et, f'Missing EasyTier ABI symbol: {sym.decode()}')
        if b'libc++_shared.so\0' in native:
            check(f'libs/{abi}/libc++_shared.so' in package.namelist(), 'Missing C++ runtime')
        check(not any(re.search(r'\.(?:p12|p7b|pem|cer|csr|jks|keystore|key|a)$|(?:^|/)store\.json$', n, re.I)
                      for n in package.namelist()), 'Unexpected signing or local files')
        print(app['bundleName'], app['versionName'], app['versionCode'], abi, hap.stat().st_size)
        print('SHA256', sha256(hap.read_bytes()).hexdigest())


if __name__ == '__main__':
    main()
