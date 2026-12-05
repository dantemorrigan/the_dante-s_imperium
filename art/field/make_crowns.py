"""Crop and color-match the CC0 needle texture atlas. Run from repository root with Pillow."""
from PIL import Image,ImageEnhance
from zipfile import ZipFile
from io import BytesIO
from pathlib import Path

src=Path('build/field-source')
out=Path('game/assets/field')
z=ZipFile(src/'trees.zip')
original=Image.open(BytesIO(z.read('tree_collection_1K.png'))).convert('RGBA')
for i,(l,r) in enumerate([(0,494),(499,942),(2467,2758)]):
    cut=original.crop((l,0,r,1024))
    alpha=cut.getchannel('A')
    bbox=alpha.point(lambda x:255 if x>74 else 0).getbbox()
    cut=cut.crop(bbox)
    cut.thumbnail((256,512),Image.Resampling.LANCZOS)
    # Pad the silhouette for mipmapping and retain RGB behind fully transparent fragments.
    rgb=cut.convert('RGB')
    rgb=ImageEnhance.Color(rgb).enhance(.58)
    rgb=ImageEnhance.Brightness(rgb).enhance(1.44)
    background=Image.new('RGB',(256,512),(55,62,54))
    mask=Image.new('L',(256,512),0)
    at=((256-cut.width)//2,512-cut.height-3)
    background.paste(rgb,at,cut.getchannel('A'))
    mask.paste(cut.getchannel('A'),at)
    background.putalpha(mask)
    background.save(out/f'conifer_{i}.webp',lossless=True,method=6)
