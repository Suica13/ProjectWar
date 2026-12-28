"""Odessa rim. The four surveyed spines leave the two bridges and two natural passes clear."""
from common import *
# Positions are fractional Tiled cells. The last component is the half-width at the bend.
ARCS=[
 [(45.8,49.1,1.33),(46.75,47.6,1.23),(47,44,1.6),(47.2,42.5,1.85),(50.2,38.5,2.0),(54.1,35.5,1.9),(56.6,29.7,1.8),(59.2,26.7,1.95),(64,26.75,1.8),(68.5,28,1.9),(76,26.8,2.15),(82,25.1,1.9),(86.2,22.6,2.2)],
 [(101.9,22,1.7),(106,23,2.1),(108.4,24.8,2.1),(112,29.1,1.8),(113.75,35.7,2.1),(113.9,41.2,1.65),(114.37,44.1,1.45),(116.4,45.1,1.32),(118.6,45.3,1.32)],
 [(44.2,55,1.5),(44.6,60.5,1.6),(44.9,63.4,1.65),(48.5,69.3,2.3),(54,74.5,1.95),(59.5,78.4,2.1),(64,81,1.45)],
 [(71.7,82.9,1.5),(74.8,82.6,1.57),(78.45,82.5,1.6),(80.28,82.1,1.55),(80.5,77.3,1.7),(83.8,74.7,1.9),(90,74.6,1.86),(97.4,74.4,1.8),(102.8,73.2,2.05),(109,70,2.15),(112,67.8,2),(113.5,65,1.8),(115,58.7,2.1),(116.5,54.85,1.4)]]
# Each wall is one continuous line of independently destructible four-cell spans.
WALLS=[('N',86,5,4),('S',75,84,3)]
WALL_HP=40000
def wall_grid():
    g=empty()
    for face,x,y,n in WALLS:g[y:y+n*4,x-1:x+1]=1
    return g.astype(bool)

def dilation(a):
    q=np.pad(a,1)
    return np.maximum.reduce([q[y:y+H,x:x+W] for y in range(3) for x in range(3)])

def protected(grids):
    return (grids['Foundations']>0)|(grids['Aprons']>0)

def trace(grids):
    yy,xx=np.mgrid[:H,:W]+.5
    gap=wall_grid()|(grids['Foundations']>0)|(grids['Deck']>0)|(grids['Aprons']>0)
    # Leave a full bridge approach including the rail and the open squares at each end.
    gap[50:54,28:47]=True;gap[50:54,113:132]=True
    gap[84:86,72:78]=True
    field=np.full((H,W),-4.)
    for arc in ARCS:
        for (x,y,r),(u,v,s) in zip(arc,arc[1:]):
            a=u-x;b=v-y
            t=np.clip(((xx-x)*a+(yy-y)*b)/(a*a+b*b),0,1)
            f=r+(s-r)*t-np.hypot(xx-(x+a*t),yy-(y+b*t))
            field=np.maximum(field,f)
    field+=.13*np.sin(xx*1.65+yy*.82)+.11*np.sin(yy*1.8-xx*.61)
    field[gap]=np.minimum(field[gap],-.68)
    # Reserve one whole walkable cell, including diagonal neighbours, at every apron.
    # Limit the gradient as well as the height so the rock contours turn smoothly.
    band=protected(grids)
    for ceiling in (-1.86,-.86,.55,1.55):
        field[band]=np.minimum(field[band],ceiling)
        band=dilation(band)
    field[21,85:87]=.8
    field[83,74:76]=.8
    return field
def validate(mask):
    assert not np.any(mask&wall_grid())
    remaining=set(map(tuple,np.argwhere(mask)))
    sizes=[]
    while remaining:
        nodes=[remaining.pop()]
        for y,x in nodes:
            for pt in [(y,x-1),(y,x+1),(y-1,x),(y+1,x)]:
                if pt in remaining:
                    nodes.append(pt);remaining.remove(pt)
        sizes.append(len(nodes))
    print('Ridge arcs',sorted(sizes),'cells',mask.sum())
    assert len(sizes)==4 and min(sizes)>50
    assert mask[21,85:87].all() and mask[83,74:76].all()
    assert not mask[50:54,30:47].any() and not mask[50:54,113:130].any()
    assert not mask[20:24,90:98].any() and not mask[79:85,66:70].any()
    for arc in ARCS:
        for x,y,_ in arc:
            assert mask[int(y)-1:int(y)+2,int(x)-1:int(x)+2].any()

def lift(z,mask):
    # A 30+ unit vertical step exceeds BattleRelief.STEP, unlike the graded mine roads.
    core=mask&~dilation(~mask)
    z[mask]=60;z[core]=80
    return z
# Isolated obstacles that are now part of the continuous high relief.
REPLACED={193,194,195,196,197,198,202,203,208,209,210,211,213,214,215,216}
def rockface(field):
    # Ground-space stratification and fractures anchored in the same stone as the mine walls.
    from ground_shader import albedo
    field=np.sign(field)*np.maximum(np.abs(field),.32)
    mask=field>0
    validate(mask)
    ring=dilation(dilation(mask));walls=wall_grid()
    pad=protected(layers)
    assert not (mask & dilation(pad)).any()
    shoulder=dilation(pad)
    nr=np.random.default_rng(2843)
    y,x=np.mgrid[:512,:512]
    knots=albedo(2,x+36,y+55).clip(-48,48)
    grit=albedo(3,x+63,y+52).clip(-45,45)
    # Continuous mineral displacement and chisel planes in four scales.
    large=vary(512,512,[(8,9,5),(15,19,4),(30,37,2.1)])
    flake=vary(512,512,[(47,44,1.75),(100,115,1.15),(180,155,.9)])
    table=nr.uniform(.1,.9,(32,32,3))
    fx=(x+.45*y+large)*16/512;fy=(y+large)*22/512
    u=np.floor(fx).astype(int);v=np.floor(fy).astype(int)
    best=x*0+10.;runner=best.copy();face=x*0.
    for a in [-1,0,1]:
        for b in [-1,0,1]:
            seed=table[(v+a)%22,(u+b)%16]
            dx=fx-u-b-seed[:,:,0];dy=fy-v-a-seed[:,:,1]
            dist=np.hypot(dx,dy)
            runner=np.minimum(runner,np.maximum(best,dist))
            face=np.where(dist<best,dx*11+dy*14+seed[:,:,2]*14-7,face)
            best=np.minimum(best,dist)
    joints=(runner-best)*17+.036*grit
    fracture=face-31*smooth((1.2-joints)/1.3)+14*smooth(1-abs(joints-1.42)/1.1)
    # Interpolate the signed crest distance, using a 1px guard on all four sides per tile.
    yy,xx=np.mgrid[-1:33,-1:33]
    fy=(yy+.5)/32-.5;fx=(xx+.5)/32-.5
    a=np.floor(fy).astype(int);b=np.floor(fx).astype(int)
    ty=fy-a;tx=fx-b
    def sample(j,i):
        return ((1-ty)*(field[j+a,i+b]*(1-tx)+field[j+a,i+b+1]*tx)+
                ty*(field[j+a+1,i+b]*(1-tx)+field[j+a+1,i+b+1]*tx))*32
    face_tiles=[];edge_tiles=[];core=empty();edges=empty()
    for j,i in zip(*np.where(ring)):
        key=((32*j+yy)%512,(32*i+xx)%512)
        d=sample(j,i);n=large[key];q=flake[key];t=knots[key];s=grit[key]
        h=d+n+q+.046*t
        dy,dx=np.gradient(d+.76*n+.33*q)
        # A dark toe, broken shelves and a pale narrow crest. Light arrives from the lower right.
        sun=np.clip(-.43*dx-.89*dy,-1.6,1.6)
        sided=22*sun+5*dx
        raw=h+.035*t+1.6*q
        phase=(raw%11)
        benches=3.1*np.floor(h/9)+10*np.cos((phase-3)*.46)-16*smooth(1-abs(phase-8)/2)
        foot=paint('443538',s*.44+q*3)
        face=paint('776257',sided+benches+t*.84+fracture[key]*.84+5*q)
        cap=paint('b39e86',s*.76+t*.24+fracture[key]*.75+sun*10+q*4)
        lip=h+2.35*n+1.1*q
        stone=blend(foot,face,smooth((h+4)/13))
        stone=blend(stone,cap,smooth((lip-22)/12))
        stone+=(25*smooth(1-abs(lip-32)/3)-17*smooth(1-abs(lip-23)/4)+
                11*smooth(1-abs(raw-7)/1.9)-16*smooth(1-abs(raw-3)/2.6))[...,None]
        # Loose stones sit on a variable shadow. Attenuate alpha at the outer edge.
        shade=paint('2c2025',n+q*3)
        rgb=blend(shade,stone,smooth((h+8)/7))
        opacity=np.maximum(smooth((h+9)/8),.56*smooth((h+24-6*sun)/21))
        if pad[j,i] or walls[j,i] or layers['Deck'][j,i]:continue
        if shoulder[j,i]:
            # Fade even the outer shadow before reaching the slab. Use world-space
            # offsets so a corner cannot cross an apron from a diagonal neighbour.
            dist=np.full(xx.shape,32.)
            for dj,di in np.argwhere(pad[j-1:j+2,i-1:i+2])-1:
                dist=np.minimum(dist,np.maximum(abs(xx-di*32-15.5),abs(yy-dj*32-15.5))-16)
            opacity*=smooth((dist-16)/15)
        im=rgba(rgb,255*opacity).crop((1,1,33,33))
        if mask[j,i]:
            face_tiles.append(im);core[j,i]=len(face_tiles)
        elif im.getbbox():
            edge_tiles.append(im);edges[j,i]=len(edge_tiles)
    for key,label,cells,g in [('foothills','Foothills',edge_tiles,edges),('ridge','Ridge',face_tiles,core)]:
        gid=store(key,sheet(cells,32))
        layers[label]=np.where(g,gid+g-1,0)

def build():
    rockface(trace(layers))

def modules():
    return [(700+i+4*int(side=='S'),'wall-'+side+'-'+str(i+1).zfill(2),x*32,(y+i*4+2)*32,64,128)
            for side,x,y,n in WALLS for i in range(n)]

def fortifications(ts):
    # A breakable precast curtain with steel cap, truss joints, red service lamps and flush bed.
    rng=np.random.default_rng(202701)
    def block(im,l,t,r,b,base,amount=4):
        noise=rng.normal(0,amount,(b-t+1,r-l+1))
        im.paste(rgba(paint(base,noise)),(l,t))
    bed=canvas(64,128)
    block(bed,0,0,63,127,'938877',6)
    d=ImageDraw.Draw(bed)
    for x in [0,63]:
        for i,col in enumerate(['#4b433a','#b5aa95','#706960','#a99d89']):
            d.line((abs(x-i),0,abs(x-i),127),col)
    for y in range(0,128,16):
        for x in [5,58]:d.line((x,y+2,x,y+11),'#e4c580',2)
        d.line((8,y,55,y),'#736a5e')
    a=store('wallbed',bed);out=empty()
    for _,_,x,y,_,_ in modules():stamp(out,a,2,x//32-1,y//32-2,0,0,2,4)
    layers['WallBed']=out
    live=canvas(64,128);d=ImageDraw.Draw(live)
    d.rectangle((4,0,59,127),(33,28,26,84))
    block(live,8,0,55,127,'373431')
    for x in [9,47]:
        block(live,x,0,x+7,127,'817968')
        d.line((x+1,0,x+1,127),'#c1b79f',2)
        d.line((x+6,0,x+6,127),'#4b443b',2)
    for y in [0,64]:
        block(live,17,y,46,y+63,'4a4840')
        block(live,18,y+4,45,y+60,'8f8c7e',7)
        block(live,21,y+5,41,y+58,'aea997',6)
        for j in [10,33]:
            d.rectangle((24,y+j,39,y+j+19),'#53524d')
            block(live,25,y+j+2,38,y+j+18,'78766b')
            for x in [26,37]:
                for k in [4,16]:d.rectangle((x,y+j+k,x+1,y+j+k+1),'#444540')
            d.line((28,y+j+5,28,y+j+15),'#908c7f',2)
        for x in [11,47]:
            d.rectangle((x,y+14,x+5,y+49),'#353536')
            for k in range(15,46,7):
                d.line((x,y+k+3,x+5,y+k),'#d39f53',3)
        d.rectangle((7,y,56,y+8),'#373b3b')
        block(live,8,y+1,55,y+6,'646763')
        d.line((9,y+1,54,y+1),'#b0b0a0')
        for x in [9,48]:
            d.rectangle((x,y+2,x+6,y+5),'#6c3526')
            d.rectangle((x+1,y+2,x+5,y+4),'#e56231')
            d.line((x+1,y+2,x+4,y+2),'#ffc98a')
    ruin=canvas(64,128);d=ImageDraw.Draw(ruin)
    for j in range(235):
        x=rng.integers(4,16) if j%2 else rng.integers(48,60)
        if j%9==0:x=rng.integers(14,50)
        y=rng.integers(2,125);size=rng.integers(1,6) if x<16 or x>47 else 1
        d.polygon([(x-size,y+1),(x,y-size),(x+size,y),(x+1,y+size)],['#534b43','#776c5d','#9c9483','#423e39'][j%4])
        d.line((x-size,y,x,y-size),'#c0b39a')
    for x in (8,51):
        for y in (6,59,114):
            d.rectangle((x,y,x+4,y+8),'#4d4b44')
            d.line((x+1,y,x+3,y+6),'#ae9060')
    base=ID+'_blastwall'
    live.save(A/(base+'.png'));ruin.save(A/(base+'-ruin.png'))
    idx=len(ts.findall('tile'))
    ts.set('tilecount',str(idx+1))
    ti=sub(ts,'tile',id=idx,type='Building')
    props(ti,hp=WALL_HP,shadowLength=8.,destroyedFile=base+'-ruin.png')
    sub(ti,'image',width=64,height=128,source=base+'.png')
    sub(sub(ti,'objectgroup',id=1),'object',id=1,x=8,y=0,width=48,height=128)
    return idx
