"""Read the user-provided Odessa level and the existing editable anchors. No writes to the original map."""
import json,math,sys,xml.etree.ElementTree as E
from pathlib import Path
P=Path(sys.argv[1])
src=P/'maps/ODESSA_01/ODESSA_01.tmx'
x,y,w,h=0,0,160,100
m=E.parse(src).getroot()
objects={}
for layer in m.findall('objectgroup'):
    name=layer.get('name')
    objects[name]=[]
    if name!='Buildings': layer.set('visible','0')
    for o in layer.findall('object'):
        u=float(o.get('x'))-32*x; v=float(o.get('y'))-32*y
        a=float(o.get('width','0'));b=float(o.get('height','0'))
        cy=v-b*.5 if name=='Buildings' else v+b*.5
        if name=='Cliffs' and u+a>0 and u<w*32 and v+b>0 and v<h*32:
            a=min(w*32,u+a)-max(0,u); b=min(h*32,v+b)-max(0,v); u=max(0,u); v=max(0,v); cy=v+b*.5
        if u+a/2<0 or u+a/2>=w*32 or cy<0 or cy>=h*32:
            layer.remove(o)
            continue
        o.set('x',str(u));o.set('y',str(v))
        objects[name].append(dict(id=int(o.get('id')),name=o.get('name',''),x=u+a*.5,y=cy,w=a,h=b,hp=next((int(p.get('value')) for p in o.findall('properties/property') if p.get('name')=='hp'),20000)))
points=[[-999.]*(w+1) for _ in range(h+1)]; verts=[]
obj=P/'临时文件夹/敖德萨矿山基地/敖德萨矿山基地.obj'
with obj.open(encoding='utf8') as fd:
 for s in fd:
    if s.startswith('o ') and int(s.strip().split('_')[-1])>=19:break
    if s.startswith('v '):
        a,b,z=map(float,s.split()[1:4]);verts.append(((320+a)/4-x,(208-b)/4-y,z))
    elif s.startswith('f '):
        (a,b,c),(p,q,r),(u,v,z)=[verts[int(t.split('/')[0])-1] for t in s.split()[1:4]]
        if max(a,p,u)<0 or min(a,p,u)>w or max(b,q,v)<0 or min(b,q,v)>h:continue
        det=(p-a)*(v-b)-(q-b)*(u-a)
        if abs(det)<1.e-6: continue
        for j in range(max(0,math.ceil(min(b,q,v))),min(h,math.floor(max(b,q,v)))+1):
            for i in range(max(0,math.ceil(min(a,p,u))),min(w,math.floor(max(a,p,u)))+1):
                t=((i-a)*(v-b)-(j-b)*(u-a))/det;l=((j-b)*(p-a)-(i-a)*(q-b))/det
                if min(t,l,1-t-l)>-1.e-5:points[j][i]=max(points[j][i],round(c+(r-c)*t+(z-c)*l,2))
# Static landmarks taken from projected object extents. Source images are not needed.
items=json.loads((P/'Tester/Odessa/items.json').read_text('utf8'))
fixed=[]
for o in items:
    if o is None or o['left']>=o['right']:continue
    key=o['name'].split('_')[-2]
    if key not in ['tunnel01A','mine01B','mine01A','bridge01A','bridge01B','build02A','wall01E','mChim01A','tower01A','build03A','crane01A']:continue
    fixed.append([o['id'],key,round((o['left']+o['right'])/2),round((o['top']+o['bottom'])/2),o['right']-o['left'],o['bottom']-o['top']])
meta=json.loads((P/'data/maps/ODESSA_01.json').read_text('utf8'))
out=dict(origin=[x,y],size=[w,h],elevation=points,fixed=fixed,anchors={k:meta[k] for k in ('bases','points','spawns')},**objects)
Path(__file__).with_name('survey.json').write_text(json.dumps(out,ensure_ascii=False,indent=1),encoding='utf8')
print(len(verts),'terrain vertices',len(fixed),'landmarks',len(out['Buildings']),'buildings')
