#!/usr/bin/env python3
"""AAB 내 64비트 ELF PT_LOAD 정렬을 확인한다. ZIP/APK 및 런타임 검증과 별개다."""
import argparse
import struct
import zipfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('aab')
args = parser.parse_args()
bad = []
count = 0
with zipfile.ZipFile(args.aab) as archive:
    for name in archive.namelist():
        if not name.endswith('.so') or not any('/lib/' + abi + '/' in name for abi in ('arm64-v8a', 'x86_64')):
            continue
        count += 1
        data = archive.read(name)
        if data[:6] != b'\x7fELF\x02\x01' or len(data) < 64:
            bad.append(name + ': invalid ELF64')
            continue
        offset = struct.unpack_from('<Q', data, 32)[0]
        size, n = struct.unpack_from('<HH', data, 54)
        if size < 56 or offset + size * n > len(data):
            bad.append(name + ': invalid program headers')
            continue
        for i in range(n):
            kind, _, fileoff, vaddr, _, _, _, align = struct.unpack_from('<IIQQQQQQ', data, offset + i * size)
            if kind == 1 and (align < 16384 or (vaddr - fileoff) % 16384):
                bad.append(name + ': PT_LOAD alignment < 16KB or offset mismatch')
                break
if not count or bad:
    raise SystemExit('\n'.join(bad) or 'No 64-bit native libraries found')
print(f'OK: {count} ELF64 libraries checked. APK ZIP alignment and 16KB runtime are separate checks.')
