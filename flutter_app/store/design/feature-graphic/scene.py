import bpy,math,sys,random
from mathutils import Vector
P='/home/user/Book-of-Universe/';S='/tmp/claude-0/s/324137300778/scratchpad/'
scale=int(sys.argv[1]);samples=int(sys.argv[2])
bpy.ops.wm.read_factory_settings(use_empty=True);sc=bpy.context.scene
def srgb(h): 
    c=[int(h[i:i+2],16)/255 for i in (0,2,4)];return [x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4 for x in c]+[1]
def mat(n,col,rough=.5,metal=0,coat=0,img=None,emit=0):
    m=bpy.data.materials.new(n);m.use_nodes=True;t=m.node_tree;b=t.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value=srgb(col);b.inputs['Roughness'].default_value=rough;b.inputs['Metallic'].default_value=metal;b.inputs['Coat Weight'].default_value=coat;b.inputs['Specular IOR Level'].default_value=.12 if img else .5
    if img:
        i=t.nodes.new('ShaderNodeTexImage');i.image=bpy.data.images.load(img);i.interpolation='Cubic';i.extension='EXTEND'
        if emit:
            e=t.nodes.new('ShaderNodeEmission');e.inputs[1].default_value=emit;t.links.new(i.outputs[0],e.inputs[0]);t.links.new(e.outputs[0],t.nodes['Material Output'].inputs[0])
        else: t.links.new(i.outputs[0],b.inputs['Base Color'])
    elif emit:
        b.inputs['Emission Color'].default_value=srgb(col);b.inputs['Emission Strength'].default_value=emit
    return m
gold=mat('gold','E3B65C',.24,1);wall=mat('wall','1E3891',.85);inner=mat('inner','1A2F7C',.8);shelf=mat('shelf','1E3690',.35,0,.4);paper=mat('paper','EFE6D2',.8);glow=mat('glow','FFD08A',.5,emit=9)
def add(o,m): sc.collection.objects.link(o);o.data.materials.append(m);return o
def box(x,y,z,w,d,h,m,bev=.0,rot=0):
    bpy.ops.mesh.primitive_cube_add(size=1,location=(x,y,z),rotation=(0,0,rot));o=bpy.context.object;o.scale=(w,d,h);o.data.materials.append(m)
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    if bev: b=o.modifiers.new('b','BEVEL');b.width=bev;b.segments=3
    return o
def poly(pts,cyc=True,**k):
    c=bpy.data.curves.new('c','CURVE');c.dimensions=k.pop('dim','3D')
    for ps in (pts if isinstance(pts[0][0],(tuple,list)) else [pts]):
        s=c.splines.new('POLY');s.points.add(len(ps)-1);s.use_cyclic_u=cyc
        for p,q in zip(s.points,ps): p.co=(q[0],q[1],q[2] if len(q)>2 else 0,1)
    for a,b in k.items(): setattr(c,a,b)
    return bpy.data.objects.new('c',c)
CX=-2.28;F=.42;HW=2.62;SP=2.75;TOP=4.78
def arch(hw,top,base,n=160):
    up=[];
    for i in range(n+1):
        x=-hw*math.cos(math.pi*i/n);x=-hw*math.copysign(1-(1-abs(x)/hw)**1.3,-x);u=abs(x)/hw;up.append((x,SP+(top-SP)*((1-u**1.75)**.62)))
    return [(-hw,base)]+up+[(hw,base)]
# wall with the arch cut out (front face at y=0)
w=poly([[(-9,-3),(9,-3),(9,8),(-9,8)],[(CX+x,z) for x,z in arch(HW,TOP,F)]],dim='2D',fill_mode='BOTH',extrude=.5);w.rotation_euler=(math.pi/2,0,0);w.location=(0,.5,0);add(w,wall)
box(CX,1.02,2.5,6,.04,6,inner)
for d,r,y in ((0.0,.045,-.01),(.15,.014,-.004)):
    t=poly([(CX+x,y,z) for x,z in arch(HW+d,TOP+d,F)],cyc=False,bevel_depth=r,bevel_resolution=4);add(t,gold)
# hidden warm light following the inside of the arch
t=poly([(CX+x,.16,z) for x,z in arch(HW-.03,TOP-.03,F+.1)],cyc=False,bevel_depth=.012);add(t,glow)
# shelves
Z=[F,F+1.42,F+2.84]
for z in Z[1:]:
    u=0
    for i in range(400):
        x=HW*i/400
        if SP+(TOP-SP)*((1-(x/HW)**1.75)**.62)>z+.02: u=x
    u=min(u,HW)
    box(CX,.56,z-.04,2*u,.84,.08,shelf);box(CX,.135,z-.04,2*u,.02,.085,gold);box(CX,.2,z-.09,2*u-.1,.03,.012,glow)
# floor ledge: dark polished stone
fl=mat('floor','0E1A4C',.13,0,.6);t=fl.node_tree;n=t.nodes.new('ShaderNodeTexNoise');n.inputs['Scale'].default_value=1.1;n.inputs['Detail'].default_value=9;n.inputs['Distortion'].default_value=1.6
r=t.nodes.new('ShaderNodeValToRGB');e=r.color_ramp.elements;e[0].position=.485;e[0].color=srgb('0E1A4C');e[1].position=.515;e[1].color=srgb('0E1A4C');q=e.new(.5);q.color=srgb('8A7446');g=t.nodes.new('ShaderNodeTexCoord');t.links.new(g.outputs['Object'],n.inputs['Vector']);t.links.new(n.outputs[0],r.inputs[0]);t.links.new(r.outputs[0],t.nodes['Principled BSDF'].inputs['Base Color'])
box(0,-2.4,F-.15,18,6.8,.3,fl);box(0,-.012,F+.02,18,.02,.035,gold)
# books: the published covers
def quad(w,h,m,rad=0):
    pts=[]
    if rad:
        for cx,cz,a0 in ((w/2-rad,h/2-rad,0),(-w/2+rad,h/2-rad,90),(-w/2+rad,-h/2+rad,180),(w/2-rad,-h/2+rad,270)):
            for i in range(17): a=math.radians(a0+90*i/16);pts.append((cx+rad*math.cos(a),0,cz+rad*math.sin(a)))
    else: pts=[(w/2,0,h/2),(-w/2,0,h/2),(-w/2,0,-h/2),(w/2,0,-h/2)]
    me=bpy.data.meshes.new('q');me.from_pydata(pts,[],[list(range(len(pts)))]);uv=me.uv_layers.new()
    for l in me.loops: v=me.vertices[l.vertex_index].co;uv.data[l.index].uv=(v.x/w+.5,v.z/h+.5)
    return add(bpy.data.objects.new('q',me),m)
def book(name,spine,x,y,z,h,rot=0,lean=-.05):
    w=h*800/1184;d=.13;g=bpy.data.objects.new('g',None);sc.collection.objects.link(g)
    sp=mat(name,spine,.45);f=quad(w,h,mat(name+'c','FFFFFF',.7,img=P+'content/covers/'+name+'.jpg'));f.location=(0,-d/2-.002,0);f.parent=g
    for a in (box(0,-d/2+.008,0,w,.016,h,sp),box(0,d/2-.008,0,w,.016,h,sp),box(-.01,0,0,w-.03,d-.03,h-.04,paper),box(w/2-.008,0,0,.016,d,h,sp)): a.parent=g
    g.location=(x,y,z+h/2+.012);g.rotation_euler=(lean,0,rot)
L=[('rasail-almina','173250',-2.16,0,.03),('jazirat-almad','E08A3C',-1.385,0,-.04),('khattat-alqasr','8E2F22',1.385,0,.04),('akher-ishara','0B0F26',2.16,0,-.03),
('dafater-almatar','56748E',-2.16,1,-.03),('maktabat-allayl','2A1F4A',-1.385,1,.04),('bayi-alasila','2A2163',1.385,1,-.03),('qafilat-almilh','1C2558',2.16,1,.04),
('qimmat-alsada','1C3154',-1.28,2,.02),('haris-alghuyum','4E86A8',1.28,2,-.02)]
for n,c,x,row,rt in L: book(n,c,CX+x,.46,Z[row],1.1 if row<2 else .92,rt)
# phone: neutral body, screen is the untouched screenshot of the running app
ph=bpy.data.objects.new('ph',None);sc.collection.objects.link(ph);sw=1.64;sh=sw*2;R=.2
def rr(w,h,rad):
    o=[]
    for cx,cz,a0 in ((w/2-rad,h/2-rad,0),(-w/2+rad,h/2-rad,90),(-w/2+rad,-h/2+rad,180),(w/2-rad,-h/2+rad,270)):
        for i in range(17): a=math.radians(a0+90*i/16);o.append((cx+rad*math.cos(a),cz+rad*math.sin(a)))
    return o
b=poly(rr(sw+.09,sh+.09,R+.045),dim='2D',fill_mode='BOTH',extrude=.05,bevel_depth=.022,bevel_resolution=5);b.rotation_euler=(math.pi/2,0,0);add(b,mat('body','C9A45A',.22,1));b.parent=ph
f=quad(sw+.1,sh+.1,mat('bezel','05070F',.12,0,.5),R+.05);f.location=(0,-.0735,0);f.parent=ph
s=quad(sw,sh,mat('screen','FFFFFF',img=S+'g1/01-home.png',emit=.97),R);s.location=(0,-.0755,0);s.parent=ph
ph.location=(CX+.155,-.62,F+sh/2+.09);ph.rotation_euler=(-.03,0,.0)
# orbits: one gold ring, two tone-on-tone grooves
groove=mat('groove','172B76',.8);coral=mat('coral','FF7A5C',.45);white=mat('white','F4F6FF',.35)
for r,th,m in ((3.42,.011,gold),(4.75,.02,groove),(6.3,.02,groove)):
    add(poly([(CX+r*math.cos(a),-.002,2.35+r*.8*math.sin(a)) for a in [i*math.tau/300 for i in range(300)]],bevel_depth=th),m)
for r,a,k,m in ((3.42,41,.13,coral),(3.42,-19,.065,mat('gold2','F0C671',.45,.6))):
    a=math.radians(a);bpy.ops.mesh.primitive_uv_sphere_add(radius=k,segments=64,ring_count=32,location=(CX+r*math.cos(a),-.1,2.35+r*.8*math.sin(a)));o=bpy.context.object;bpy.ops.object.shade_smooth();o.data.materials.append(m)
# lights
def area(loc,tgt,size,en,col):
    l=bpy.data.lights.new('a','AREA');l.size=size;l.energy=en;l.color=srgb(col)[:3];o=bpy.data.objects.new('a',l);o.location=loc;o.rotation_euler=(Vector(tgt)-Vector(loc)).to_track_quat('-Z','Y').to_euler();sc.collection.objects.link(o)
area((-5,-7,6.5),(CX,0,2.4),2.4,900,'FFF1DD');area((5.5,-5,7),(3,0,2.2),3.5,260,'DCE4FF');area((CX,-6,1.2),(CX,.5,2.2),3,330,'FFFFFF')
W=bpy.data.worlds.new('w');sc.world=W;W.use_nodes=True;W.node_tree.nodes['Background'].inputs[0].default_value=srgb('8FA6E8');W.node_tree.nodes['Background'].inputs[1].default_value=.27
c=bpy.data.cameras.new('c');co=bpy.data.objects.new('c',c);sc.collection.objects.link(co);co.location=(0,-15,2.95);co.rotation_euler=(math.pi/2,0,0);c.sensor_width=36;c.lens=36*15/10.24;c.shift_y=-(2.95-2.5)/10.24;sc.camera=co
sc.render.engine='CYCLES';sc.cycles.samples=samples;sc.cycles.use_denoising=True;sc.cycles.max_bounces=6;sc.view_settings.view_transform='Standard'
sc.render.resolution_x=1024*scale;sc.render.resolution_y=500*scale;sc.render.filepath=S+'bl/bg.png';sc.render.image_settings.file_format='PNG'
bpy.ops.render.render(write_still=True)
