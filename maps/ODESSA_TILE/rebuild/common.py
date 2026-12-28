from pathlib import Path
import numpy as np,random,math,json,xml.etree.ElementTree as ET
from PIL import Image, ImageDraw
from math import cos,sin,pi
ROOT=Path(__file__).resolve().parent.parent
A=ROOT/'assets'
A.mkdir(exist_ok=True)
ID='ODESSA_TILE'
S=json.loads((ROOT/'rebuild/survey.json').read_text('utf8'))
W,H=S['size']
tw=32
SEED=100102
r=random.Random(SEED)
npr=np.random.default_rng(SEED)
TSETS=[]
layers={}
def sub(e,key,**attr):
    return ET.SubElement(e,key,{k:str(v) for k,v in attr.items()})
def props(elem,**kv):
    p=sub(elem,'properties')
    for k,v in kv.items():
        sub(p,'property',name=k,type={float:'float',int:'int'}.get(type(v),'string'),value=v)
def xml(t,path):
    ET.indent(t)
    ET.ElementTree(t).write(path,encoding='utf-8',xml_declaration=True)
def canvas(w,h=None):
    return Image.new('RGBA',(w,h or w))
def sheet(ims,cols):
    w,h=ims[0].size
    o=canvas(cols*w,math.ceil(len(ims)/cols)*h)
    for i,v in enumerate(ims):
        assert v.size==(w,h)
        o.paste(v,((i%cols)*w,(i//cols)*h))
    return o
def store(name,im,configure=None):
    path=ID+'_'+name
    im.save(A/(path+'.png'))
    cols=im.width//32; count=cols*(im.height//32)
    assert im.width%32==im.height%32==0
    t=ET.Element('tileset',version='1.10',name=path,tilewidth='32',tileheight='32',columns=str(cols),tilecount=str(count))
    sub(t,'image',source=path+'.png',width=im.width,height=im.height)
    if configure:configure(t)
    return register(path,t,count)
def register(path,t,count):
    xml(t,A/(path+'.tsx'))
    start=TSETS[-1][2]+TSETS[-1][1] if TSETS else 1


    TSETS.append((path,count,start))
    return start
def wang(t,label,indices,names,colors):
    sets=t.find('wangsets')
    if sets is None: sets=sub(t,'wangsets')
    w=sub(sets,'wangset',name=label,type='corner',tile=indices[0][0])
    for j,n in enumerate(names):
        sub(w,'wangcolor',name=n,color=colors[j],tile=indices[0 if len(names)>1 and not j else 15][0],probability=1)
    for i,m in indices:
        low=len(names)-1
        code=','.join('0,'+str(low+int(bool(m&k))) for k in (2,4,8,1))
        if m or low:sub(w,'wangtile',tileid=i,wangid=code)
def rgba(rgb,alpha=255):
    rgb=np.asarray(rgb)
    a=np.broadcast_to(alpha,rgb.shape[:2])
    return Image.fromarray(np.clip(np.dstack((rgb,a)),0,255).astype('uint8'))
def gray(c):
    return np.array([int(c[i:i+2],16) for i in (0,2,4)],float)
def paint(c,n):
    return gray(c)+np.expand_dims(n,-1)
def blend(a,b,x):
    t=np.clip(x,0,1)[...,None]
    return a*(1-t)+b*t
def smooth(x):
    v=np.clip(x,0,1)
    return v*v*(3-2*v)
def noise(w,h,n,m=None):
    m=m or n
    y,x=np.mgrid[0:h,0:w]
    u=x*n/(w-1);v=y*m/(h-1)
    i=u.astype(int); j=v.astype(int)
    a=smooth(u-i); b=smooth(v-j)
    table=npr.uniform(-1,1,(m,n))
    def z(p,q):return table[(j+q)%m,(i+p)%n]
    return (1-b)*((1-a)*z(0,0)+a*z(1,0))+b*((1-a)*z(0,1)+a*z(1,1))
def vary(w,h,n,m=None):
    return sum(noise(w,h,a,b)*k for a,b,k in n)
def mask(bits):
    return bits[:-1,:-1]+2*bits[:-1,1:]+4*bits[1:,1:]+8*bits[1:,:-1]
def stamp(layer,first,cols,x,y,i,j,w,h,skip=None):
    for yy in range(h):
        for xx in range(w):
            index=(j+yy)*cols+i+xx
            if (skip is None or index not in skip) and 0<=x+xx<W and 0<=y+yy<H:
                layer[y+yy,x+xx]=first+index
def empty():
    return np.zeros((H,W),int)
def split(img,key):
    # Curved stamps keep the artist's control points and a separate source strip.
    unique={}; cells=[]; grid=empty()
    for j in range(H):
        for i in range(W):
            tile=img.crop((32*i,32*j,32*i+32,32*j+32))
            if tile.getbbox():
                k=tile.tobytes()
                if k not in unique:
                    unique[k]=len(cells)+1; cells.append(tile)
                grid[j,i]=unique[k]
    s=store(key,sheet(cells,min(48,len(cells))))
    return np.where(grid,s+grid-1,0)
