#!/usr/bin/env python3
"""개인 사진 없이 실제 시뮬레이터 PhotoKit에 넣을 합성 QA 이미지. Pillow 필요."""
from pathlib import Path
import math
import random
import shutil
import sys
from PIL import Image, ImageDraw

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
w, h = 1200, 900
palettes = [
    ((99, 169, 205), (244, 199, 154), (62, 105, 111), (32, 71, 67)),
    ((80, 133, 180), (247, 212, 178), (89, 104, 149), (42, 66, 90)),
    ((181, 136, 166), (250, 198, 133), (112, 89, 125), (53, 64, 90)),
    ((124, 178, 165), (243, 230, 174), (76, 116, 94), (37, 80, 66)),
]
for index in range(12):
    rng = random.Random(390 + index // 2)
    sky, horizon, hill, near = palettes[(index // 2) % len(palettes)]
    image = Image.new('RGB', (w, h))
    draw = ImageDraw.Draw(image)
    for y in range(h):
        t = min(y / 610, 1)
        color = tuple(round(a * (1-t) + b*t) for a,b in zip(sky,horizon))
        draw.line((0,y,w,y), fill=color)
    sx = 180 + index//2 * 132
    sy = 160 + (index % 2) * 8
    draw.ellipse((sx-52,sy-52,sx+52,sy+52),fill=(255,239,192))
    for layer in range(4):
        base = 430 + 105 * layer
        step = 36
        points = [(x, int(base + 65*math.sin(x/150+layer*1.5)+rng.randrange(-24,25)))
                  for x in range(0,w+step,step)]
        t=layer/3
        color=tuple(round(a*(1-t)+b*t) for a,b in zip(hill,near))
        draw.polygon(points+[(w,h),(0,h)],fill=color)
    for x in range(0,w,17):
        y = int(700+34*math.sin(x/100))
        if rng.random() < .55:
            height = rng.randint(18,65)
            draw.polygon([(x,y-height),(x-height//4,y),(x+height//4,y)],fill=near)
    image.save(out/f'SwipeCleanSample-{index:02d}.jpg',quality=91,subsampling=0)
shutil.copyfile(out/'SwipeCleanSample-00.jpg',out/'SwipeCleanSample-12.jpg')
