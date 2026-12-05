"""Render transparent unit icons with our orthographic map camera."""
import json
import struct
from pathlib import Path
from runpy import run_path
import numpy as np

renderer = run_path("art/render_icons.py")["render"]

def unit_faces(path):
    payload = path.read_bytes()
    length, typ = struct.unpack_from("<II", payload, 12)
    header = json.loads(payload[20:20+length])
    raw = payload[28+length:]

    def array(aid):
        a = header["accessors"][aid]
        b = header["bufferViews"][a["bufferView"]]
        dtype = np.dtype({5126:"<f4",5125:"<u4",5123:"<u2",5121:"u1"}[a["componentType"]])
        cols = {"VEC3":3,"SCALAR":1}[a["type"]]
        offset = b.get("byteOffset",0)+a.get("byteOffset",0)
        return np.ndarray((a["count"],cols), dtype=dtype, buffer=raw, offset=offset,
                          strides=(b.get("byteStride",cols*dtype.itemsize),dtype.itemsize))

    def convert(points):
        return points[:,[0,2,1]]*np.array((1,-1,1))

    for node in header["nodes"]:
        if "mesh" not in node:
            continue
        if "matrix" in node or "children" in node:
            raise ValueError(f'Unsupported nested scene transform for {node.get("name")}')
        scale = np.array(node.get("scale",(1,1,1)))
        center = np.array(node.get("translation",(0,0,0)))
        q = np.array(node.get("rotation",(0,0,0,1)), dtype=float)
        q /= np.linalg.norm(q)
        def rotate(x):
            twice = 2*np.cross(q[:3], x)
            return x+q[3]*twice+np.cross(q[:3],twice)
        for part in header["meshes"][node["mesh"]]["primitives"]:
            p = part["attributes"]
            verts = convert(rotate(array(p["POSITION"])*scale)+center)
            normals = convert(rotate(array(p["NORMAL"])/scale))
            mat = header["materials"][part["material"]]["pbrMetallicRoughness"]
            color = np.array(mat["baseColorFactor"][:3], dtype=float)
            for i in array(part["indices"]).reshape(-1,3):
                n = normals[i].mean(axis=0)
                if np.linalg.norm(n) <= 1e-8:
                    p0,p1,p2 = verts[i]
                    n = np.cross(p1-p0,p2-p0)
                yield verts[i], n/max(1e-10,np.linalg.norm(n)), color

renderer.__globals__["glb_faces"] = unit_faces
for ident in ("armor", "air", "helicopter"):
    renderer(Path("art/units")/f"{ident}.glb", Path("game/assets/units")/f"{ident}.png")
