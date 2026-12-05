#!/usr/bin/env python3
"""실제 캡처의 전체 언어/기기/화면, App Store 크기 및 투명도 검사."""
from pathlib import Path
import sys
from PIL import Image, ImageChops

root = Path(sys.argv[1])
langs = ('en-US','ja','ko','zh-Hans','es-ES')
screens = ('01-home','02-swipe','03-analysis','04-smart-tools','05-deletion-candidates','06-daily-goal')
allowed = {'iphone': {(1320,2868),(1290,2796),(1284,2778),(1242,2688)},
           'ipad': {(2064,2752),(2048,2732)}}
devices = sys.argv[2:] or list(allowed)
expected = set()
for device in devices:
    for lang in langs:
        for screen in screens:
            path = root/device/lang/(screen+'.png')
            expected.add(path)
            assert path.is_file(), f'Missing {path}'
            with Image.open(path) as original:
                original.load()
                assert original.size in allowed[device], (path,original.size)
                if 'A' in original.getbands():
                    assert original.getchannel('A').getextrema() == (255,255), (path,'transparent')
                rgb = original.convert('RGB')
            assert all(lo != hi for lo,hi in rgb.getextrema()), (path,'blank')
            rgb.save(path,format='PNG',optimize=True)
        # 영어 캡처를 복제한 다른 언어의 홈 화면을 거부한다.
        if lang != 'en-US':
            with Image.open(root/device/'en-US'/'01-home.png') as a, Image.open(root/device/lang/'01-home.png') as b:
                assert a.size == b.size and ImageChops.difference(a.convert('RGB'),b.convert('RGB')).getbbox(), (device,lang,'identical locale')
actual = {p for device in devices for p in (root/device).rglob('*.png')}
assert actual == expected, (actual-expected,expected-actual)
print(f'OK: {len(expected)} actual PNG captures, required devices/locales/dimensions')
