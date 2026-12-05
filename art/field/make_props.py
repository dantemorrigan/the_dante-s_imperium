"""Build the Imperium industrial kit: blender -b --python art/field/make_props.py."""
import bpy
import math
import random
from pathlib import Path

OUT = Path.cwd() / 'game/assets/field'
OUT.mkdir(parents=True, exist_ok=True)
rng = random.Random(4741)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)

def srgb(v):
    return v / 12.92 if v <= .04045 else ((v+.055)/1.055)**2.4

def mat(name, hex_rgb, rough=.83, metallic=0, texture=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get('Principled BSDF')
    c = [srgb(int(hex_rgb[i:i+2],16)/255) for i in (0,2,4)]
    b.inputs['Base Color'].default_value = (*c,1)
    b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metallic
    if texture:
        image = m.node_tree.nodes.new('ShaderNodeTexImage')
        image.image = bpy.data.images.load(str(OUT / texture), check_existing=True)
        m.node_tree.links.new(image.outputs['Color'], b.inputs['Base Color'])
    return m

steel = mat('Worn graphite steel','515854',.78,.13)
galv = mat('Zinc roof','7E8584',.72,.16)
olive = mat('Drab corrugated steel','555952',.85)
rust = mat('Oxide-painted steel','775C50',.85)
con = mat('Pitted concrete','8D8980',.95,0,'concrete.jpg')
frame = mat('Seals and drainage','313839')
glass = mat('Dirty blue-gray glass','47595E',.5,.18)
yellow = mat('Weathered markings','B5A275')
gravel = mat('Slate fragments','65645F')
gravel2 = mat('Dry mineral faces','76726B')
wood = mat('Pallet timber','7E6D51')
dirt = mat('Casting seams','5E5D55')

def finish(o, name, material):
    o.name = name
    o.data.materials.append(material)
    return o

def box(name, pos, size, material, bevel=0, angle=0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=pos)
    o = finish(bpy.context.object,name,material)
    o.dimensions=size
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    if bevel:
        b=o.modifiers.new('Worn edges','BEVEL')
        b.width=bevel
        b.segments=1
        b.affect='EDGES'
        n=o.modifiers.new('Weighted normals','WEIGHTED_NORMAL')
        n.keep_sharp=True
    o.rotation_euler.z=angle
    return o

def cyl(name,pos,radius,length,material,verts=12,axis='z'):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts,radius=radius,depth=length, location=pos)
    o=finish(bpy.context.object,name,material)
    if axis=='x': o.rotation_euler.y=math.pi/2
    if axis=='y': o.rotation_euler.x=math.pi/2
    for p in o.data.polygons: p.use_smooth=len(p.vertices)==4
    return o

def mesh(name, verts, faces, material):
    m=bpy.data.meshes.new(name)
    m.from_pydata(verts,[],faces)
    m.update()
    o=bpy.data.objects.new(name,m)
    bpy.context.collection.objects.link(o)
    uv=m.uv_layers.new(name='Surface')
    for poly in m.polygons:
        axes=sorted(range(3),key=lambda axis:abs(poly.normal[axis]))[:2]
        for loop_index in poly.loop_indices:
            co=m.vertices[m.loops[loop_index].vertex_index].co
            uv.data[loop_index].uv=(co[axes[0]]*1.9,co[axes[1]]*1.9)
    return finish(o,name,material)

def pad(x,y):
    box('Foundation',(0,0,.045),(x,y,.09),con,.018)

def barrier():
    w, h = .60, .225
    section=[(-.153,0),(.153,0),(.153,.06),(.075,.118),(.052,h),(-.052,h),(-.075,.118),(-.153,.06)]
    verts=[(x,y,z) for x in (-w/2,w/2) for y,z in section]
    faces=[tuple(reversed(range(8))),tuple(range(8,16))]
    faces += [(i,(i+1)%8,(i+1)%8+8,i+8) for i in range(8)]
    mesh('Jersey profile',verts,faces,con)
    for x in (-.193,.193):
        box('Reflector',(x,-.081,.144),(.045,.012,.030),yellow,.003)

def container(material=olive):
    box('ISO shell',(0,0,.175),(.67,.295,.33),material,.011)
    for x in (-.328,.328):
        for y in (-.141,.141):
            box('Corner post',(x,y,.177),(.033,.035,.354),steel,.005)
    for y in (-.154,.154):
        for z in (.022,.335): box('Long rails',(0,y,z),(.672,.025,.028),steel)
        for i in range(12): box('Pressed ribs',(-.277+i*.050,y,.177),(.013,.012,.275),material,.003)
    for y in (-.077,.077):
        box('Paired doors',(.343,y,.171),(.018,.131,.288),material,.006)
        box('Locking rod',(.354,y+.023,.171),(.010,.012,.256),galv)
    box('Unit stencil',(-.219,-.163,.251),(.115,.006,.013),yellow)

def tank():
    for x in (-.17,.17):
        box('Foot',(x,0,.035),(.085,.32,.07),con,.008)
        box('Saddle',(x,0,.103),(.033,.23,.10),steel,.004)
    cyl('Horizontal tank',(0,0,.237),.137,.47,olive,14,'x')
    for x in (-.226,.226):
        cyl('Pressed caps',(x,0,.237),.134,.028,steel,14,'x')
    for x in (-.122,.122):
        cyl('Bands',(x,0,.237),.141,.019,galv,14,'x')
    cyl('Filler',(-.072,0,.387),.033,.031,galv,9)
    box('Service plate',(.036,.131,.25),(.118,.014,.050),rust,.005)

def rubble():
    for i in range(6):
        x,y=rng.uniform(-.28,.28),rng.uniform(-.25,.25)
        r=rng.uniform(.045,.14)
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1,radius=1,location=(x,y,r*.25))
        o=finish(bpy.context.object,'Angular shale',gravel if i%2 else gravel2)
        o.scale=(r*1.12,r*.83,r*.48)
        o.rotation_euler.z=rng.random()*6.28

def chevrons():
    box('Marking board',(0,0,.242),(.37,.045,.099),frame,.008)
    for stagger in (-.142,-.075,-.008,.059,.126):
        v=[(stagger,-.024,.207),(stagger+.032,-.024,.207),
           (stagger+.063,-.024,.277),(stagger+.031,-.024,.277)]
        mesh('Weathered diagonal',v,[(0,1,2,3)],yellow)
    for x in (-.129,.129):
        box('Post',(x,0,.125),(.022,.031,.25),steel,.002)
        box('Foot',(x,0,.019),(.082,.083,.038),con,.005)

def pallets():
    for y in (-.09,0,.09): box('Pallet skid',(0,y,.024),(.35,.029,.048),wood,.003)
    for x in (-.14,-.07,0,.07,.14): box('Pallet slat',(x,0,.057),(.043,.235,.020),wood,.002)
    for x,y,z in [(-.09,-.012,.13),(.082,.029,.115),(-.084,-.014,.226)]:
        box('Worn cargo',(x,y,z),(.145,.147,.112),olive,.006)
        for side in (-.05,.05): box('Battens',(x,y+side,z+.056),(.149,.015,.013),wood,.002)

def hut():
    pad(.65,.50)
    box('Precast hut',(0,0,.252),(.49,.37,.45),con,.015)
    box('Roof coping',(0,0,.483),(.56,.45,.048),galv,.011)
    box('Steel service door',(.10,-.189,.216),(.142,.024,.285),steel,.008)
    box('Sight window',(-.127,-.190,.309),(.149,.020,.102),frame,.006)
    box('Smoked glass',(-.127,-.202,.310),(.116,.005,.070),glass)
    box('A/C condenser',(-.249,.055,.244),(.109,.13,.11),galv,.006)
    for i in range(5): box('Vent',(-.306,.011+i*.020,.244),(.008,.010,.072),steel)

def hangar(factory=False):
    pad(1.42,1.02)
    box('Industrial masonry base',(0,.04,.30),(1.24,.84,.46),con,.016)
    box('Rear trim',(0,.467,.31),(1.26,.042,.46),olive,.012)
    peak=.65 if factory else .78
    coords=[(-.68,-.46,.51),(.68,-.46,.51),(0,-.46,peak),
            (-.68,.49,.51),(.68,.49,.51),(0,.49,peak)]
    mesh('Pressed gable',coords,[(0,1,2),(3,5,4),(0,2,5,3),(2,1,4,5),(0,3,4,1)],galv)
    for y in (-.40,-.26,-.12,.02,.16,.30,.44):
        for sign in (-1,1):
            o=box('Raised roof seam',(sign*.332,y,(peak+.51)/2+.008),(.718,.009,.012),olive)
            o.rotation_euler.y=sign*math.atan2(peak-.51,.68)
    box('Door reveal',(0,-.391,.26),(.86,.06,.36),frame,.018)
    box('Rolling shutter',(0,-.43,.252),(.78,.022,.307),steel,.01)
    for i in range(9): box('Shutter ribs',(0,-.446,.105+i*.036),(.77,.009,.012),galv)
    for x in (-.50,.50):
        box('Safety bollard',(x,-.48,.142),(.034,.034,.206),rust,.005)
        box('General service light',(x,-.399,.489),(.066,.038,.034),yellow,.006)
    for x in (-.626,.626):
        for y in (-.23,.035,.291):
            box('Clerestory frame',(x,y,.416),(.026,.191,.102),frame,.005)
            box('Dusty panes',(x*1.025,y,.416),(.013,.155,.069),glass)
    if factory:
        box('Service annex',(.58,.274,.25),(.41,.44,.36),olive,.019)
        for i,x in enumerate((-.42,-.19)):
            cyl('Air exhaust',(x,.31,.63+i*.055),.049,.32+i*.083,steel,10)
            cyl('Exhaust cowl',(x,.31,.796+i*.096),.068,.022,galv,10)

def capital():
    pad(1.43,1.13)
    for x,w,h,dy in [(-.36,.51,.51,.05),(.22,.62,.75,.07),(.53,.25,.42,.13)]:
        box('Board-formed facade',(x,dy,.09+h/2),(w,.80 if x==.22 else .66,h),con,.019)
        box('Coping',(x,dy,.099+h),(w+.05,.85 if x==.22 else .70,.047),galv,.010)
        for row in range(2 if h>.6 else 1):
            for f in (-.22,0,.22):
                xx=x+f*w*1.5
                y=dy-(.406 if x==.22 else .338)
                zz=.285+row*.211
                box('Recessed windows',(xx,y,zz),(w*.24,.021,.111),frame,.006)
                box('Glass sash',(xx,y-.013,zz),(w*.19,.007,.077),glass)
    box('Entry canopy',(.22,-.46,.242),(.37,.25,.05),olive,.012)
    for x in (.064,.376): box('Canopy pillar',(x,-.54,.133),(.022,.024,.20),steel)
    box('Comms box',(.18,.161,.916),(.21,.22,.115),olive,.012)
    cyl('Mast',(.24,.23,1.02),.013,.34,steel,7)
    box('Antenna crossbar',(.24,.23,1.132),(.21,.013,.013),galv)

def forest_skeleton():
    bark=mat('Weathered bark','535147',.95)
    def limb(a,b,r1,r2):
        from mathutils import Vector
        a,b=Vector(a),Vector(b)
        bpy.ops.mesh.primitive_cone_add(vertices=6,radius1=r1,radius2=r2,depth=(b-a).length,location=(a+b)*.5)
        o=finish(bpy.context.object,'Tapered pine wood',bark)
        o.rotation_euler=(b-a).to_track_quat('Z','Y').to_euler()
        for p in o.data.polygons: p.use_smooth=len(p.vertices)==4
    points=[(0,0,0),(.012,.002,.25),(-.012,.013,.59),(.009,-.005,1.08),(-.008,.015,1.50)]
    for i,(r1,r2) in enumerate(((.042,.031),(.031,.024),(.024,.012),(.012,.002))):
        limb(points[i],points[i+1],r1,r2)
    for i in range(15):
        z=.26+i*.064
        width=(1.48-z)*(.22+rng.random()*.15)
        a=i*2.39
        p=(math.cos(a),math.sin(a))
        start=(-.005,.006,z)
        middle=(p[0]*width*.62,p[1]*width*.62,z+.027)
        end=(p[0]*width,p[1]*width,z+.110+rng.uniform(-.02,.04))
        limb(start,middle,.012*(1.28-z*.54),.005)
        limb(middle,end,.005,.0008)

def export(name, build):
    build()
    # Apply the detail modifiers, then batch each asset into one mesh.
    for o in list(bpy.context.scene.objects):
        bpy.context.view_layer.objects.active=o
        for modifier in list(o.modifiers):
            bpy.ops.object.modifier_apply(modifier=modifier.name)
    bpy.ops.object.select_all(action='SELECT')
    bpy.context.view_layer.objects.active=bpy.context.selected_objects[0]
    bpy.ops.object.join()
    bpy.context.object.name=name
    bpy.ops.object.transform_apply(location=True,rotation=True,scale=True)
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+'.glb')),export_format='GLB',export_apply=True,export_yup=True)
    bpy.ops.object.delete(use_global=False)

for name, build in [
    ('tree_skeleton',forest_skeleton),('barrier',barrier),('container',container),('fuel_tank',tank),('rubble',rubble),
    ('road_marker',chevrons),('pallets',pallets),('service_hut',hut),
    ('industrial_factory',lambda: hangar(True)),('industrial_hangar',hangar),('command_center',capital)
]: export(name,build)
