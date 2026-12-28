"""Cut flat, continuous building lots into the mine. No foundation may straddle a hillside."""
from common import *

def cells(slabs):
    return slabs.reshape(H,2,W,2).any(axis=(1,3))

def groups(bits):
    remaining=set(zip(*np.where(bits)))
    while remaining:
        q=[remaining.pop()]
        for y,x in q:
            for j in range(y-1,y+2):
                for i in range(x-1,x+2):
                    if (j,i) in remaining:
                        remaining.remove((j,i));q.append((j,i))
        yield tuple(zip(*q))

def vertices(a):
    b=np.zeros((H+1,W+1),bool)
    for j in range(2):
        for i in range(2):b[j:j+H,i:i+W]|=a
    return b

def spread(a,op):
    b=np.pad(a,1,mode='edge')
    return op.reduce([b[j:j+H+1,i:i+W+1] for j in range(3) for i in range(3)])

def level(slabs,lo,hi,bench,cap,sm):
    hi &= spread(lo,np.minimum)
    bench &= spread(hi,np.minimum)
    old=lo.astype(int)+hi+bench
    limits=old.copy()
    sites=cells(slabs)
    pinned=vertices(sites)
    for indices in groups(sites):
        patch=np.zeros_like(sites)
        patch[indices]=True
        zone=vertices(patch)
        limits[zone]=np.bincount(old[zone]).argmax()
    # Clamp the free terrain to the two envelopes reachable by a single step per tile.
    lower=np.where(pinned,limits,0)
    upper=np.where(pinned,limits,3)
    for _ in range(3):
        lower=np.maximum(lower,spread(lower,np.maximum)-1)
        upper=np.minimum(upper,spread(upper,np.minimum)+1)
    assert not (lower>upper).any(),np.argwhere(lower>upper)
    z=np.clip(old,lower,upper)
    assert (spread(z,np.maximum)-z<=1).all()
    # Keep the plateau under the slab plus a shoulder. No dark rock lip under a roof.
    cap &= ~pinned
    for indices in groups(sites):
        patch=np.zeros_like(sites);patch[indices]=True
        zone=vertices(patch)
        sm[zone]=np.median(sm[zone])
    sm[~pinned]+=6*(z-old)[~pinned]
    return z>0,z>1,z>2,cap,sm

def clear_rock(slabs,cliffs):
    # Recess the central massif in whole cells. Short rock strips have separate collision bounds.
    left={135:2176,137:2176,147:2080,150:2080,155:2240,156:2304}
    cuts={190:(984,1784,1032,1876),191:(1198,1984,1242,2224),
          192:(1276,2268,1324,2440),193:(1436,1384,1484,1544),
          196:(1832,952,1892,1116),199:(2532,948,2580,1120),
          204:(3792,680,3840,912),205:(3858,1096,3906,1300),211:(2416,2640,2656,2684)}
    for c in cliffs:
        i=c['id']
        x,y,w,h=[c[k] for k in ('x','y','w','h')]
        l,t,r,b=x-w/2,y-h/2,x+w/2,y+h/2
        if i in left:l=left[i]
        if i==120:r=2464
        if i in cuts:l,t,r,b=cuts[i]
        c.update(x=(r+l)/2,y=(b+t)/2,w=r-l,h=b-t)
        gap=11 if i>=189 else 0
        region=slabs[max(0,int((t-gap)//16)):math.ceil((b+gap)/16),max(0,int((l-gap)//16)):math.ceil((r+gap)/16)]
        assert not region.any(),('rock clearance',i)
    for i,a in enumerate(cliffs):
        for b in cliffs[:i]:
            assert abs(a['x']-b['x'])*2>=a['w']+b['w'] or abs(a['y']-b['y'])*2>=a['h']+b['h'],('rock overlap',a['id'],b['id'])

def validate(layers,first,z):
    slab=layers['Foundations']>0
    count=0
    for indices in groups(slab):
        assert np.ptp(z[indices])==0,('sloping foundation',np.unique(z[indices]))
        count+=1
    for key,name in [('Hills','slopes'),('Summits','slopes'),('UpperBench','bench')]:
        grid=layers[key][slab]
        assert np.all((grid==0)|((grid-first[name])%16==15)),key
    assert not layers['Caprock'][slab].any()
    print('PASS',count,'continuous level foundations /',slab.sum(),'cells free of slope and cliff faces')
