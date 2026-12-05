"""Optimize the licensed, scanned stump. Run in Blender from the project root."""
import bpy
import json
from pathlib import Path
from mathutils import Vector

cwd=Path.cwd()
source=cwd/'build/field-source'
out=cwd/'game/assets/field'
def normalize(obj,height):
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.context.view_layer.objects.active=obj
    bpy.ops.object.transform_apply(location=True,rotation=True,scale=True)
    points=[v.co.copy() for v in obj.data.vertices]
    lo=Vector(tuple(min(v[i] for v in points) for i in range(3)))
    hi=Vector(tuple(max(v[i] for v in points) for i in range(3)))
    center=(lo+hi)/2
    center.z=lo.z
    size=height/(hi.z-lo.z)
    for vertex in obj.data.vertices:
        vertex.co=(vertex.co-center)*size
    obj.data.update()
def export(obj,name):
    obj.name=name
    bpy.ops.export_scene.gltf(filepath=str(out/(name+'.glb')),export_format='GLB',use_selection=True,export_apply=True,export_yup=True)

bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
path=source/'tree_stump_01_1k.gltf'
data=json.loads(path.read_text())
for m in data['materials']:
    for k in ['normalTexture','occlusionTexture','emissiveTexture']: m.pop(k,None)
    m['pbrMetallicRoughness'].pop('metallicRoughnessTexture',None)
    m['pbrMetallicRoughness'].update(metallicFactor=0,roughnessFactor=.94)
ref=data['materials'][0]['pbrMetallicRoughness']['baseColorTexture']['index']
tex=data['textures'][ref]
data['images']=[data['images'][tex['source']]]
tex['source']=0
data['textures']=[tex]
data['materials'][0]['pbrMetallicRoughness']['baseColorTexture']['index']=0
(source/'stump_diffuse.gltf').write_text(json.dumps(data))
bpy.ops.import_scene.gltf(filepath=str(source/'stump_diffuse.gltf'))
o=next(o for o in bpy.context.selected_objects if o.type=='MESH')
bpy.context.view_layer.objects.active=o
d=o.modifiers.new('RTS silhouette','DECIMATE')
d.ratio=.028
bpy.ops.object.modifier_apply(modifier=d.name)
normalize(o,.23)
export(o,'stump')
