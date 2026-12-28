from common import *
import support
from ground_shader import brush as material, strata
Y,X=np.mgrid[0:32,0:32]/31
edge_noise= noise(32,32,29)*6
distort=noise(32,32,7)*.1
def build(sites,slabs):
    def terrain(ts):
        wang(ts,'Sand • Ballast',list(enumerate(list(range(16))+[15]*4+[0]*3)),['Sand','Ballast'],['#c1a37b','#ab8968'])
    t=store('terrain',sheet([material(m,i%4,0) for i,m in enumerate(list(range(16))+[15]*4+[0]*3)],8),terrain)
    base=noise(W+1,H+1,17,10)+noise(W+1,H+1,39,26)*.5
    b=mask((base>.45).astype(int))
    layers['Ground']=t+np.where(b==0,npr.choice([0,20,21,22],(H,W)),np.where(b==15,npr.choice([15,16,17,18,19],(H,W)),b))
    def cfg(ts):
        for i in range(128):
            ti=sub(ts,'tile',id=i);props(ti,corners=i%16,level=1+i//64)
        for i,text in enumerate(('Cut bank','Bench')):
            wang(ts,text,[(i*64+j,j%16) for j in range(64)],[text],[['#a07c60','#8e7060'][i]])
    s=store('slopes',sheet([material(m,v,k) for k in (1,2) for v in range(4) for m in range(16)],16),cfg)
    def capcfg(ts):
        wang(ts,'Cap rock',[(i,i%16) for i in range(64)],['Cap rock'],['#ca986a'])
    cr=store('caprock',sheet([material(m,v,3) for v in range(4) for m in range(16)],16),capcfg)
    def ledgecfg(ts):
        wang(ts,'High terrace',[(i,i%16) for i in range(64)],['Bench edge'],['#9f8a76'])
    hb=store('bench',sheet([material(m,v,4) for v in range(4) for m in range(16)],16),ledgecfg)
    z=np.array(S['elevation'])
    for y,x in zip(*np.where(z<-100)):
        local=z[max(0,y-1):y+2,max(0,x-1):x+2]
        z[y,x]=np.median(local[local>-100])
    def falloff(z):
        n=np.pad(z,1,mode="edge")
        return sum(n[j:j+H+1,i:i+W+1]*a*b for j,a in enumerate([.25,.5,.25]) for i,b in enumerate([.25,.5,.25]))
    sm=falloff(falloff(z))
    # Cut flat sites into the survey, feathering the transition around their outer walkways.
    sy,sx=np.mgrid[:H+1,:W+1]*32
    for x,y,w,h in sites:
        dist=np.maximum(abs(sx-x)-w*.5,abs(sy-y)-h*.5)
        blend=smooth(1-(dist-18)/51)
        sm+=blend*(np.median(sm[dist<=21])-sm)
    lo=sm>-4.45
    hi=sm>2.9
    bench=sm>10.8
    # Cliff faces follow the original solid perimeter and central massif, including the ravine gaps.
    solid=empty()
    for o in S['Cliffs']:
        if o['id']>=189:continue
        l,t,w,h=[int(q//32) for q in (o['x']-o['w']/2,o['y']-o['h']/2,o['w'],o['h'])]
        solid[t:t+h,l:l+w]=1
    p=np.pad(solid,1,mode='edge')
    cap=sum(p[j:j+H+1,i:i+W+1] for i in range(2) for j in range(2))>=2
    lo,hi,bench,cap,sm=support.level(slabs,lo,hi,bench,cap,sm)
    # Quantise lighting at vertex anchors, interpolating inside reusable corner stamps.
    # North and west of an ascending rim are in shade. Flat surfaces remain open.
    elevation=falloff(sm)
    dy,dx=np.gradient(elevation)
    dark=np.maximum(0,dy+.18*dx)*2.8+np.hypot(dx,dy)*1.15+np.maximum(0,falloff(elevation)-elevation)*7
    shade=np.clip(np.rint(dark+1.8*noise(W+1,H+1,6,5)),0,18)
    vals=np.array([0,3,7,12,18])
    steps=np.argmin(abs(shade[:,:,None]-vals),axis=2)
    seen={}; fade=[]; lay=empty()
    for j in range(H):
        for i in range(W):
            key=tuple(steps[j:j+2,i:i+2].flat)
            if max(key)==0:continue
            if key not in seen:
                seen[key]=len(fade)+1
                a,b,c,d=vals[list(key)]
                v=((1-Y)*(a*(1-X)+b*X)+Y*(c*(1-X)+d*X))
                fade.append(rgba(paint('201723',v*0),v*6.7))
            lay[j,i]=seen[key]
    contact=store('shade',sheet(fade,16))
    layers['Shade']=np.where(lay,contact+lay-1,0)
    for name,first,corners in [('Hills',s,lo),('Summits',s+64,hi),('UpperBench',hb,bench),('Caprock',cr,cap)]:
        m=mask(corners.astype(int))
        layers[name]=np.where(m,first+m+16*npr.integers(0,4,(H,W)),0)
    strata(layers["Hills"],layers["Summits"],layers["Caprock"])
    # Reusable large-scale translucent dust and horizontal outwash textures.
    films=[]
    for w,h in [(416,352),(352,288)]:
        p=vary(w,h,[(4,5,1),(12,15,.53),(35,57,.32),(100,128,.22),(220,320,.20)])
        n=np.floor(p*3)*.33
        film=np.where((n>0)[...,None],gray('ecdec6'),gray('412838'))
        films.append(rgba(film,np.clip(abs(n)*18,0,55)))
    for label,im in zip(['Oxide','Dust'],films):
        a,b=im.width//32,im.height//32
        sp=store(label.lower(),im)
        layers[label]=np.fromfunction(lambda j,i:sp+i%a+(j%b)*a,(H,W),dtype=int)
    # Reusable rippled reservoir and transparent shoreline stamps (dry map, spare kit).
    water=[]
    for i in range(3):
        y,x=np.mgrid[:128,:128]
        ramp=np.minimum.reduce([x,127-x,y,127-y,0*x+15])/15
        if not i:rim=vary(128,128,[(5,12,6),(12,30,5),(20,90,4)])
        n=rim*(1-ramp)+vary(128,128,[(6,10,5),(9,36,5),(19,91,4)])*ramp
        water.append(rgba(paint('497275',n+np.where(n>7,17,0))))
    def wc(ts):
        for i in range(48):sub(ts,'tile',id=i,type='Water')
    store('water',sheet(water,3),wc)
    coast=[]
    for i in range(16):
        u,v=X,Y
        for _ in range(i%4):u,v=v,1-u
        if i<4:d=.5-v
        elif i<8:d=np.hypot(1-u,v)-.53
        elif i<12:d=.53-np.hypot(1-u,v)
        else:d=(u-v)*.7
        d+=distort*.46
        coast.append(rgba(np.where((d>0)[...,None],gray('b9d3bb'),gray('dfb378'))+edge_noise[...,None],np.where(d>0,165,221)*smooth(1-abs(d)*5)))
    store('shore',sheet(coast,4))
