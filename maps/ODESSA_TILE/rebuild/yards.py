"""Assemble continuous slabs on a half-cell lattice; inside every protected outline the apron is opaque."""
from common import *
from steel import BRIDGES
def surface(pattern,variant):
    def busy(x,y):return bool(pattern&(1<<((y+1)*4+x+1)))
    rng=np.random.default_rng(771+variant)
    yy,xx=np.mgrid[:32,:32]
    c=paint('8e877b',rng.normal(0,4.5,(32,32))+rng.uniform(-4,4))
    c[xx==0]-=20;c[yy==0]-=20;c[xx==1]+=11;c[yy==1]+=11
    tile=canvas(32)
    mat=rgba(c)
    for j in range(2):
        for i in range(2):
            if not busy(i,j):continue
            x=i*16;y=j*16
            tile.paste(mat.crop((x,y,x+16,y+16)),(x,y))
    d=ImageDraw.Draw(tile)
    for j in range(2):
        for i in range(2):
            if not busy(i,j):continue
            for dx,dy in [(0,-1),(1,0),(0,1),(-1,0)]:
                if busy(i+dx,j+dy):continue
                def point(u,v):
                    return (16*i+(15 if dx>0 else 0)-v*dx+u*abs(dy),
                            16*j+(15 if dy>0 else 0)-v*dy+u*abs(dx))
                for v,col in enumerate(['#4c4640','#706353','#b3a692','#a59783','#72695b']):
                    d.line((*point(0,v),*point(15,v)),col)
                d.line((*point(3,8),*point(12,8)),'#c1ad78',2)
                for u in [1,14]:d.point(point(u,2),'#64584e')
    return tile
def footprint(b,f,hubs):
    rows,cols=2*H,2*W
    g=np.zeros((rows,cols),bool)
    def cover(x,y,w,h,pad):
        left=max(0,int((x-w/2-pad)//16));top=max(0,int((y-h/2-pad)//16))
        right=min(cols,math.ceil((x+w/2+pad)/16));bottom=min(rows,math.ceil((y+h/2+pad)/16))
        g[top:bottom,left:right]=True
    for _,k,x,y,w,h in b+f:
        cover(x,y,w,h,24 if k=='warehouse' else 14)
    for x,y,w,h in hubs:
        cover(x,y,w,h,20)
        # Godot adds two wall sprites at the front, beyond the footprint of the HQ.
        side=1 if x<W*16 else -1
        for flank in (-1,1):cover(x+140.8*side,y+68*flank,40,60,18)
    # Fill one-slab gaps between neighbouring bays. Retain connections across a shared yard.
    for _ in range(2):
        g[1:-1]|=g[:-2]&g[2:]
        g[:,1:-1]|=g[:,:-2]&g[:,2:]
    return g

def build(g,objectives,hubs):
    p=np.pad(g,1)
    table={}; cells=[]; out=empty()
    for y,x in zip(*np.where(g.reshape(H,2,W,2).any(axis=(1,3)))):
        region=p[2*y:2*y+4,2*x:2*x+4].copy()
        region[0,0]=region[3,0]=region[0,3]=region[3,3]=False
        code=sum(1<<j for j,v in enumerate(region.flat) if v)
        variant=(x*11+y*7+x*y)%5 if code==32767-1-8-4096 else 0
        key=code,variant
        if key not in table:
            table[key]=len(cells)+1;cells.append(surface(*key))
        out[y,x]=table[key]
    a=store('foundations',sheet(cells,16))
    layers['Foundations']=np.where(out,a+out-1,0)
    # Open centre for the game's point model. Four broken sectors form the safety ring.
    apron=canvas(192)
    y,x=np.mgrid[:192,:192];dist=np.hypot(x-95.5,y-95.5)
    c=paint('9b917f',npr.normal(0,5,(192,192)))
    c[((x%32==0)|(y%32==0))]-=24
    t=np.arctan2(y-95.5,x-95.5)
    c[abs(dist-85)<2]=gray('61594e')
    c[(abs(dist-78)<2)&(np.cos(t*24)>.0)]=gray('d6b87d')
    c[(abs(dist-66)<3)&(np.cos(t*4)>.81)]=gray('d1c8ad')
    apron=rgba(c,smooth((93-dist)/4)*255)
    def centered(key,im,boxes):
        out=empty(); parts=[];n=im.width//32+1
        for x,y,w,h in boxes:
            local=canvas(n*32)
            left,top=int(x-im.width/2),int(y-im.height/2)
            local.paste(im,(left%32,top%32));parts.append(local)
        base=store(key,sheet(parts,3))
        for i,(x,y,w,h) in enumerate(boxes):
            stamp(out,base,n*3,int(x-im.width/2)//32,int(y-im.height/2)//32,n*(i%3),n*(i//3),n,n)
        return out
    layers['Aprons']=centered('points',apron,objectives)
    # Painted safety corners around the game's 194.4 px HQ art, on the larger slab below it.
    mark=canvas(256);d=ImageDraw.Draw(mark)
    for i in (-1,1):
        for j in (-1,1):
            x=128+117*i;y=128+117*j
            d.line((x-i*47,y,x,y,x,y-j*47),'#5c554c',6)
            d.line((x-i*47,y,x,y,x,y-j*47),'#d6bf88',3)
            for k in range(7):
                d.line((x-i*(k*6),y-5*j,x-i*(k*6+3),y-10*j),'#bda067',2)
    layers['HQMarkings']=centered('base_markings',mark,hubs)

def blockers(slabs):
    # Narrow bedrock obstructions use their true rectangles as anchors. No fake steel spans.
    from ground_shader import albedo
    im=canvas(32*W,32*H)
    for o in S['Cliffs']:
        if o['id']<189: continue
        w,h=int(o['w'])+30,int(o['h'])+30
        y,x=np.mgrid[:h,:w];rng=np.random.default_rng(98210+o['id'])
        t=albedo(2,x+rng.integers(80,138),y+rng.integers(82,135)).clip(-55,55)
        grit=albedo(3,x+69,y+77).clip(-52,52)
        n=vary(w,h,[(w//21,h//21,1),(w//10,h//10,.6),(w//4,h//4,.23)])
        u,v=x-w/2,y-h/2
        d=np.minimum.reduce([w/2-16-abs(u),h/2-16-abs(v),(.5*(w+h)-43-abs(u)-abs(v))*.7])+n*7+t*.045
        # Jointed shale fragments, with independent strike, tilt and mineral grain.
        nearest=np.full((h,w),1e4);second=nearest.copy();tone=nearest*0
        for j in range(-6,h+28,22):
            for i in range(-9,w+40,29):
                dx=x-i-rng.integers(-11,12)+n*2.2
                dy=y-j-rng.integers(-9,10)+n*2.1
                dist=np.hypot(dx*.76+.43*dy,dy)
                second=np.minimum(second,np.maximum(nearest,dist))
                tone=np.where(dist<nearest,rng.uniform(-13,12)+.34*dx+.66*dy,tone)
                nearest=np.minimum(nearest,dist)
        joints=second-nearest+.036*t
        face=paint('89796c',tone+.64*t+.24*grit+n*11-29*smooth((2.6-joints)*.6)+13*smooth(1-abs(3-joints)*.58))
        talus=paint('55443f',.68*t+.35*grit+n*13+np.clip(d,0,12)*2.25+np.sin(.98*d+.24*n)*5)
        wall=blend(talus,face,smooth((d-3)/7))
        wall+=(25*smooth(1-abs(d-8)/2.8)-18*smooth(1-abs(d+.7)/4))[...,None]
        ox,oy=int(o['x']-w/2),int(o['y']-h/2)
        # Taper loose scree on the earth side of the apron, including fractional tile edges.
        opacity=smooth((d+12)/13)*240*smooth(np.minimum.reduce([x,y,w-1-x,h-1-y])/5)
        yy,xx=y+oy,x+ox
        for distance in (7,4,2,0):
            near=np.logical_or.reduce([slabs[(yy+j)//16,(xx+i)//16] for j in (-distance,distance) for i in (-distance,distance)])
            opacity[near]*=distance/8
        im.alpha_composite(rgba(wall,opacity),(ox,oy))
    layers['RockCuts']=split(im,'cuts')
