"""Render transparent orthographic game icons from the Forma GLB originals.
Requires numpy and Pillow. Run from repository root: python3 art/render_icons.py
"""
from pathlib import Path
import struct
from io import BytesIO
import json
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

def normalized(p):
    p = np.array(p, dtype=np.float64)
    return p / np.linalg.norm(p)

VIEW = normalized((0.59,-0.65,0.62))
RIGHT = normalized((0.65,0.59,0))
UP = np.cross(VIEW, RIGHT)
KEY = normalized((-0.15,-0.55,1.0))
FILL = normalized((0.57,-0.31,0.52))
SIZE = 448
WIDTH = 224
GROUND = 162 * 2

def glb_faces(path):
    payload = path.read_bytes()
    length, typ = struct.unpack_from('<II',payload,12)
    header = json.loads(payload[20:20+length])
    bin = payload[28+length:]
    def array(aid):
        a = header["accessors"][aid]
        b = header["bufferViews"][a["bufferView"]]
        dtype = np.dtype({5126:"<f4",5125:"<u4",5123:"<u2",5121:"u1"}[a["componentType"]])
        cols = {"VEC3":3,"SCALAR":1}[a["type"]]
        offset = b.get("byteOffset",0)+a.get("byteOffset",0)
        return np.ndarray((a["count"],cols), dtype=dtype, buffer=bin,offset=offset,
                          strides=(b.get("byteStride",cols*dtype.itemsize),dtype.itemsize))
    def convert(points):
        return points[:,[0,2,1]]*np.array((1,-1,1))
    for node in header["nodes"]:
        if "mesh" not in node:
            continue
        if "rotation" in node or "matrix" in node:
            raise ValueError(f'Unexpected transform for this asset pipeline: {node["name"]}')
        for p in header["meshes"][node["mesh"]]["primitives"]:
            model = np.array(array(p["attributes"]["POSITION"]),dtype=float)
            model *= node.get("scale",(1,1,1))
            model += node.get("translation",(0,0,0))
            world = convert(model)
            normals = convert(array(p["attributes"]["NORMAL"]))
            m = header["materials"][p["material"]]["pbrMetallicRoughness"]
            color = np.array(m.get("baseColorFactor",(1,1,1,1))[:3],dtype=float)
            if "baseColorTexture" in m:
                texture = header["textures"][m["baseColorTexture"]["index"]]
                if "source" in texture:
                    view = header["bufferViews"][header["images"][texture["source"]]["bufferView"]]
                    at = view.get("byteOffset",0)
                    pixels = np.asarray(Image.open(BytesIO(bin[at:at+view["byteLength"]])).convert("RGB").resize((16,16))) / 255.0
                    sample = np.mean(pixels,axis=(0,1))
                    color *= np.where(sample<.04045,sample/12.92,((sample+.055)/1.055)**2.4)
            for item in array(p["indices"]).reshape(-1,3):
                n = normals[item].mean(axis=0)
                if np.linalg.norm(n) > 1e-8:
                    n = normalized(n)
                else:
                    n = normalized(np.cross(world[item[1]]-world[item[0]],world[item[2]]-world[item[0]]))
                yield world[item], n, color

def render(path, destination):
    tris = list(glb_faces(path))
    visible = np.concatenate([t[0] for t in tris])
    px, py = visible @ RIGHT, visible @ UP
    scale = min((SIZE/2-21)/np.max(np.abs(px)), (GROUND-22)/py.max(),
                (SIZE-GROUND-22)/-py.min())
    def project(p):
        return np.column_stack((SIZE/2 + scale*(p@RIGHT), GROUND-scale*(p@UP), p@VIEW))
    depth = np.full((SIZE,SIZE), -np.inf)
    colorbuf = np.zeros((SIZE,SIZE,4),dtype=np.uint8)
    for verts, normal, color in tris:
        if np.dot(normal,VIEW) < -0.02:
            continue
        q = project(verts)
        x0,y0 = np.floor(q[:,:2].min(axis=0)).astype(int)
        x1,y1 = np.ceil(q[:,:2].max(axis=0)).astype(int)
        x0,y0,x1,y1 = max(0,x0),max(0,y0),min(SIZE-1,x1),min(SIZE-1,y1)
        if x1<x0 or y1<y0:
            continue
        xx,yy = np.meshgrid(np.arange(x0,x1+1)+0.5,np.arange(y0,y1+1)+0.5)
        (a,b,c) = q
        div = (b[1]-c[1])*(a[0]-c[0])+(c[0]-b[0])*(a[1]-c[1])
        if abs(div)<1e-12:
            continue
        u = ((b[1]-c[1])*(xx-c[0])+(c[0]-b[0])*(yy-c[1]))/div
        v = ((c[1]-a[1])*(xx-c[0])+(a[0]-c[0])*(yy-c[1]))/div
        w = 1-u-v
        z = u*a[2]+v*b[2]+w*c[2]
        current = depth[y0:y1+1,x0:x1+1]
        mask = (u>=-1e-6)&(v>=-1e-6)&(w>=-1e-6)&(z>current)
        current[mask] = z[mask]
        gain = 0.49 + 0.51*max(0.,np.dot(normal,KEY)) + 0.18*max(0.,np.dot(normal,FILL))
        linear=np.clip(color*gain + 0.008,0,1)
        srgb=np.where(linear<=0.00313,linear*12.92,1.055*linear**(1/2.4)-0.055)
        colorbuf[y0:y1+1,x0:x1+1][mask] = [*np.rint(srgb*255).astype(int),255]
    shadow = Image.new("RGBA",(SIZE,SIZE))
    d=ImageDraw.Draw(shadow)
    d.ellipse((35,GROUND-30,SIZE-29,GROUND+68),fill=(5,13,22,126))
    shadow=shadow.filter(ImageFilter.GaussianBlur(12))
    image=Image.alpha_composite(shadow,Image.fromarray(colorbuf,'RGBA')).resize((WIDTH,WIDTH),Image.Resampling.LANCZOS)
    image.save(destination,optimize=True)
    lo, hi = np.array(image.getchannel('A')).min(),np.array(image.getchannel('A')).max()
    assert lo==0 and hi==255 and len(tris)>70 and image.getbbox(), (path,lo,hi)
    print(destination, len(tris), 'triangles, RGBA',image.size, 'ground anchor', (0.5,GROUND/SIZE))

if __name__ == '__main__':
    for ident in ('command_center','industrial_factory','industrial_hangar','container','fuel_tank','barrier','strategic_center'):
        render(Path('game/assets/field')/f'{ident}.glb', Path('game/assets/field')/f'{ident}_icon.png')
