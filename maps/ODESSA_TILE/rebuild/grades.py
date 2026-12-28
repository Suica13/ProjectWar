"""Read relief from Tiled corner stamps. Deck sets one shared height for both crossing directions."""
from common import *
from steel import BRIDGES

inside=[3,6,7,9,11,12,13,14,15]
def heightmap(grids,first):
    def corners(name,base):
        a=grids[name]
        assert np.all((a==0)|((a>=base)&(a<base+64))),name
        mask=np.where(a==0,0,(a-base)%16)
        assert np.all((mask[:,:-1]&2)//2==(mask[:,1:]&1)) and np.all((mask[:,:-1]&4)*2==(mask[:,1:]&8)),name
        assert np.all((mask[:-1,:]&8)//8==(mask[1:,:]&1)) and np.all((mask[:-1,:]&4)//2==(mask[1:,:]&2)),name
        return mask
    a=corners('Hills',first['slopes']); b=corners('Summits',first['slopes']+64)
    c=corners('UpperBench',first['bench']); corners('Caprock',first['caprock'])
    assert np.all((b==0)|(a==15)) and np.all((c==0)|(b==15))
    z=sum(10*np.isin(m,inside) for m in (a,b,c))
    for name,x,y,n in BRIDGES:
        ends=z[y-1:y+3,x-1:x+n+1]
        level=int(np.clip(round((ends[1:3,0].mean()+ends[1:3,-1].mean())/20),1,2))*10
        if ends.min()==0:level=10
        z[y:y+2,x:x+n]=level
        # The immediate approach may include a steep summit. Ease into the shared crossing level.
        for j in range(y-1,y+3):
            for i in range(x-1,x+n+1):
                z[j,i]=np.clip(z[j,i],level-10,level+10)
    for dy,dx in [(0,1),(1,0),(1,1),(1,-1)]:
        change=z[dy:,max(0,dx):W+min(0,dx)]-z[:H-dy,max(0,-dx):W-max(0,dx)]
        assert np.abs(change).max()<=10,('high step',np.argwhere(abs(change)>10)[:5])
    from ridge import lift
    return lift(z,grids['Ridge']>0)
