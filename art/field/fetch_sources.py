"""Fetch the CC0 art from its publishers. Requires Pillow; run from the project root."""
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
from pathlib import Path
from urllib.request import Request, urlopen
from PIL import Image, ImageEnhance

BASE = 'https://dl.polyhaven.org/file/ph-assets/'
SOURCE = Path('build/field-source')
FIELD = Path('game/assets/field')
SOURCE.mkdir(parents=True, exist_ok=True)
FIELD.mkdir(parents=True, exist_ok=True)

def get(url):
    with urlopen(Request(url,headers={'User-Agent':'Imperium asset tool 1.0'}),timeout=30) as reply:
        return reply.read()

def prepare(data, target, size, saturation):
    im=Image.open(BytesIO(data)).convert('RGB').resize((size,size),Image.Resampling.LANCZOS)
    ImageEnhance.Color(im).enhance(saturation).save(target,quality=85,optimize=True)

def prepare_texture(job):
    slug,name=job
    data=get(BASE+f'Textures/jpg/1k/{slug}/{slug}_diff_1k.jpg')
    prepare(data,FIELD/(name+'.jpg'),512,.50)

def save(url,path):
    path.parent.mkdir(parents=True,exist_ok=True)
    path.write_bytes(get(url))

with ThreadPoolExecutor() as threads:
    dir=BASE+'Models/gltf/1k/tree_stump_01/'
    futures=[
        threads.submit(save,'https://opengameart.org/sites/default/files/trees_1K.zip',SOURCE/'trees.zip'),
        threads.submit(save,dir+'tree_stump_01_1k.gltf',SOURCE/'tree_stump_01_1k.gltf'),
        threads.submit(save,dir+'tree_stump_01.bin',SOURCE/'tree_stump_01.bin'),
    ]
    for job in [('forrest_ground_03','ground'),('asphalt_track','asphalt'),('concrete_floor_02','concrete')]:
        futures.append(threads.submit(prepare_texture,job))
    target=SOURCE/'textures/tree_stump_01_diff_1k.jpg'
    target.parent.mkdir(parents=True, exist_ok=True)
    prepare(get(BASE+'Models/jpg/1k/tree_stump_01/tree_stump_01_diff_1k.jpg'),target,256,.62)
    for result in futures: result.result()
