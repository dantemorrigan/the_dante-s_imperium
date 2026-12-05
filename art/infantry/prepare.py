"""Trim and retarget licensed glTF characters. Run via Blender for mathutils and NumPy."""
import copy
import math
import re
import struct
from functools import lru_cache
from pathlib import Path
import numpy as np
from mathutils import Matrix,Vector,Quaternion

root=Path.cwd()
incoming=root/'build/infantry-upstream'
out=root/'game/assets/infantry'
out.mkdir(parents=True,exist_ok=True)
clips={'ready_idle':'Idle','mocap_run2_F@2.0049':'Run','shoot':'Fire'}
dtypes={5126:'<f4',5125:'<u4',5123:'<u2',5122:'<i2',5121:'u1'}
sizes={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}

class GLB:
    def __init__(self,path):
        data=path.read_bytes()
        length=struct.unpack_from('<I',data,12)[0]
        self.j=__import__('json').loads(data[20:20+length])
        self.buf=bytearray(data[28+length:])
        self.parents={child:i for i,n in enumerate(self.j['nodes']) for child in n.get('children',[])}
    def values(self,i):
        a=self.j['accessors'][i]; v=self.j['bufferViews'][a['bufferView']]
        n=sizes[a['type']]; d=np.dtype(dtypes[a['componentType']])
        return np.ndarray((a['count'],n),d,self.buf,v.get('byteOffset',0)+a.get('byteOffset',0),(v.get('byteStride',n*d.itemsize),d.itemsize)).copy()
    def add(self,vals,kind,ctype=5126):
        vals=np.ascontiguousarray(vals,dtype=dtypes[ctype])
        while len(self.buf)%4:self.buf.append(0)
        b=len(self.j['bufferViews']);self.j['bufferViews'].append(dict(buffer=0,byteOffset=len(self.buf),byteLength=vals.nbytes))
        self.buf.extend(vals.tobytes())
        i=len(self.j['accessors']);self.j['accessors'].append(dict(bufferView=b,componentType=ctype,count=len(vals),type=kind,min=vals.min(axis=0).tolist(),max=vals.max(axis=0).tolist()))
        return i
    @lru_cache(None)
    def world(self,i):
        n=self.j['nodes'][i]
        if 'matrix' in n:
            m=Matrix(np.asarray(n['matrix']).reshape(4,4).T)
        else:
            q=n.get('rotation',[0,0,0,1])
            m=Matrix.LocRotScale(Vector(n.get('translation',[0,0,0])),Quaternion((q[3],*q[:3])),Vector(n.get('scale',[1,1,1])))
        return self.world(self.parents[i]) @ m if i in self.parents else m
    def bones(self):
        return {key(self.j['nodes'][i]['name']):i for i in self.j['skins'][0]['joints']}
    def height_bounds(self):
        points=[]
        for i,n in enumerate(self.j['nodes']):
            if 'skin' not in n or 'mesh' not in n:continue
            skin=self.j['skins'][n['skin']]
            ib=self.values(skin['inverseBindMatrices']).reshape((-1,4,4)).transpose(0,2,1)
            world=np.stack([np.asarray(self.world(j)) for j in skin['joints']]) @ ib
            for p in self.j['meshes'][n['mesh']]['primitives']:
                attrs=p['attributes']
                pos=self.values(attrs['POSITION']); ind=self.values(attrs['JOINTS_0'])
                weight=self.values(attrs['WEIGHTS_0']).astype('f')
                weight/=np.maximum(weight.sum(axis=1,keepdims=True),.00001)
                hom=np.c_[pos,np.ones(len(pos))]
                geo=np.einsum('nkij,nj->nki',world[ind],hom)
                points.append(np.einsum('nki,nk->ni',geo,weight)[:,:3])
        xyz=np.concatenate(points)
        return xyz.min(axis=0),xyz.max(axis=0)
    def normalize(self):
        lo,hi=self.height_bounds()
        print('Raw bind bounds:',lo,hi,flush=True)
        s=.66/(hi[1]-lo[1])
        midpoint=(hi+lo)/2
        # Both Mixamo sources face +Z. Imperium's unit forward is +X.
        self.j['nodes'].append(dict(name='FieldCharacter',children=self.j['scenes'][0]['nodes'],
            rotation=[0,math.sqrt(.5),0,math.sqrt(.5)],scale=[float(s)]*3,
            translation=[-float(midpoint[2]*s),-float(lo[1]*s),float(midpoint[0]*s)]))
        self.j['scenes']=[dict(nodes=[len(self.j['nodes'])-1])]
    def trim_surface_indices(self, fraction):
        # Merge nearby vertices in the already triangulated source, ignoring detached frames/helper meshes.
        # The original attributes and skin weights remain unchanged for the selected representative vertices.
        if fraction<=0: return
        for mesh_index in {n['mesh'] for n in self.j['nodes'] if 'mesh'in n}:
            for p in self.j['meshes'][mesh_index]['primitives']:
                a=p['attributes'];pos=self.values(a['POSITION']); ix=self.values(p['indices']).reshape(-1,3)
                if len(ix)<600:continue
                norms=self.values(a['NORMAL'])
                size=np.maximum(np.ptp(pos,axis=0),.00001)
                cell=float(np.max(size))*fraction
                data=np.c_[np.floor((pos-pos.min(axis=0))/cell),np.rint(norms*2)]
                _, first, remap=np.unique(data,axis=0,return_index=True,return_inverse=True)
                reps=first[remap]
                new=reps[ix]; new=new[np.logical_and.reduce([new[:,0]!=new[:,1],new[:,1]!=new[:,2],new[:,2]!=new[:,0]])]
                _,unique=np.unique(np.sort(new,axis=-1),axis=0,return_index=True)
                new=new[np.sort(unique)]
                if len(new)>0:
                    p['indices']=self.add(new.reshape(-1),'SCALAR',5123 if new.max()<65536 else 5125)
    def write(self,path):
        # Preserve referenced payloads, dropping data from discarded tracks and meshes.
        j=self.j
        kept={n['mesh'] for n in j['nodes'] if 'mesh'in n}; mesh_map={i:k for k,i in enumerate(sorted(kept))}
        j['meshes']=[j['meshes'][i] for i in sorted(kept)]
        for n in j['nodes']:
            if 'mesh'in n:n['mesh']=mesh_map[n['mesh']]
        refs=[]
        for m in j['meshes']:
            for p in m['primitives']:
                refs.append((p,'indices'))
                refs.extend((p['attributes'],k) for k in p['attributes'])
        for a in j['animations']:
            for s in a['samplers']:refs.extend([(s,'input'),(s,'output')])
        refs.extend((s,'inverseBindMatrices') for s in j['skins'])
        accessors={};cur=[]
        for target,k in refs:
            old=target[k]
            if old not in accessors:accessors[old]=len(cur);cur.append(j['accessors'][old])
            target[k]=accessors[old]
        j['accessors']=cur
        refs=[(a,'bufferView') for a in cur]+[(im,'bufferView') for im in j.get('images',[])]
        compact=bytearray();views={};out=[]
        for target,k in refs:
            old=target[k]
            if old not in views:
                view=copy.copy(j['bufferViews'][old]); at=view.get('byteOffset',0)
                while len(compact)%4:compact.append(0)
                view['byteOffset']=len(compact);compact.extend(self.buf[at:at+view['byteLength']])
                views[old]=len(out);out.append(view)
            target[k]=views[old]
        j['bufferViews']=out
        while len(compact)%4:compact.append(0)
        j['buffers']=[dict(byteLength=len(compact))]
        jd=__import__('json').dumps(j,separators=(',',':'),allow_nan=False).encode()
        jd+=b' '*(-len(jd)%4)
        path.write_bytes(struct.pack('<4sII',b'glTF',2,28+len(jd)+len(compact))+struct.pack('<I4s',len(jd),b'JSON')+jd+
                         struct.pack('<I4s',len(compact),b'BIN\0')+compact)
        print(path.name,'triangles',sum(j['accessors'][p['indices']]['count']//3 for m in j['meshes'] for p in m['primitives']),'bytes',path.stat().st_size)

def key(n):
    return re.sub(r'_\d+$','',re.sub(r'^mixamorig:?','',n))

base=GLB(incoming/'soldier.glb')
target=GLB(incoming/'soldier_tac.glb')
base_clips={a['name']:a for a in base.j['animations'] if a['name'] in clips}
S,D=base.bones(),target.bones()
sp=base.world(base.parents[S['Hips']]); dp=target.world(target.parents[D['Hips']])
difference=dp.to_quaternion().inverted() @ sp.to_quaternion()
inverse=dp.inverted()
leg=lambda doc,b:doc.world(b['Hips']).translation.y-doc.world(b['LeftFoot']).translation.y
proportion=leg(target,D)/leg(base,S)
print('proportions',leg(base,S),leg(target,D),proportion,flush=True)
target.j['animations']=[]
for old, name in clips.items():
    src=base_clips[old]
    dst=dict(name=name,samplers=[],channels=[])
    copy_times={}
    for ch in src['channels']:
        node=ch['target']['node']; path=ch['target']['path']; b=key(base.j['nodes'][node].get('name',''))
        if b not in D or path not in ('rotation','translation') or (path=='translation' and b!='Hips'):continue
        sampler=src['samplers'][ch['sampler']]
        at=sampler['input']
        if at not in copy_times:
            copy_times[at]=target.add(base.values(at).reshape(-1),'SCALAR')
        vs=base.values(sampler['output'])
        if b=='Hips':
            if path=='rotation':
                vs=np.array([tuple((difference @ Quaternion((q[3],*q[:3]))).normalized()) for q in vs])[:,[1,2,3,0]]
            else:
                vs=np.array([tuple(inverse @ ((sp @ Vector(v))*proportion)) for v in vs])
        dst['channels'].append(dict(sampler=len(dst['samplers']),target=dict(node=D[b],path=path)))
        dst['samplers'].append(dict(input=copy_times[at],output=target.add(vs,'VEC4' if path=='rotation' else 'VEC3'),interpolation='LINEAR'))
    target.j['animations'].append(dst)
for model in (base,target):
    for proc in model.j['materials']:
        p=proc.setdefault('pbrMetallicRoughness',{})
        p['metallicFactor']=0.0
        p['roughnessFactor']=0.87
        if model==base:
            color=p.get('baseColorFactor',[.30,.31,.23,1])
            luma=(color[0]+color[1]+color[2])/3
            p['baseColorFactor']=[.76*color[0]+.22*luma,.77*color[1]+.23*luma,.74*color[2]+.18*luma,color[3]]
for n in target.j['nodes']:
    if 'mesh' not in n: continue
    mesh=target.j['meshes'][n['mesh']]
    if 'skin' not in n or any('Headphone' in target.j['materials'][p['material']].get('name','') for p in mesh['primitives']):
        n.pop('mesh',None);n.pop('skin',None)
target.trim_surface_indices(.028)
target.normalize()
target.write(out/'field_grenadier.glb')
base.j['animations']=[]
for old,name in clips.items():
    a=base_clips[old]
    clean=dict(name=name,samplers=[],channels=[])
    for ch in a['channels']:
        if ch['target']['path']=='scale':continue
        clean['channels'].append(dict(target=ch['target'],sampler=len(clean['samplers'])))
        clean['samplers'].append(a['samplers'][ch['sampler']])
    base.j['animations'].append(clean)
base.trim_surface_indices(.019)
base.normalize()
base.write(out/'field_rifleman.glb')
