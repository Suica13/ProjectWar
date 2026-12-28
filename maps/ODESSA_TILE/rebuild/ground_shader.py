"""Material shader for the dry mine. The imagegen sheet is an immutable texture input."""
from common import *
SOURCE=np.asarray(Image.open(ROOT/'rebuild/ODESSA_WEST_material.png'))[:,:,:3].astype(float)
def channel(material,u,v):
    side=SOURCE.shape[0]//2
    return SOURCE[side*(material//2)+v,side*(material%2)+u]
def albedo(k,u,v):
    return channel(k,u,v).mean(-1)-[172,133,109,188][k]
def grain(k,side=448):
    # Blend repeating mineral detail in UV space. No source grid points on quadrant boundaries.
    y,x=np.mgrid[:side,:side]
    u=x+72;v=y+72
    s=albedo(k,u,v)
    a=(.5-.5*np.cos(x*2*np.pi/side))
    b=(.5-.5*np.cos(y*2*np.pi/side))
    u2=72+(x+side//2)%side;v2=72+(y+side//2)%side
    value=(s*a+albedo(k,u2,v)*(1-a))*b+(albedo(k,u,v2)*a+albedo(k,u2,v2)*(1-a))*(1-b)
    value-=value.mean()
    return value
def strata(lo,hi,cap):
    # Flat, reusable dust & fissure stamps with unchanged relief underlay.
    data=[]
    for k in range(4):
        g=grain(k)
        rgb=np.where((g>0)[...,None],gray('f1eae1'),gray('27212a'))
        a=np.minimum(abs(g)*[2.6,1.75,1.6,2.35][k],114)
        data.append(rgba(rgb,a))
    s=store('minerals',sheet(data,2))
    p=np.fromfunction(lambda y,x:(x%14)+(y%14)*28,(H,W),dtype=int)
    typ=np.where(cap,3,np.where(hi,2,np.where(lo,1,0)))
    layers['Minerals']=s+p+(typ%2)*14+(typ//2)*392
def brush(m,v,level):
    if not m and level:return canvas(32)
    y,x=np.mgrid[:32,:32]
    u=x/31;w=y/31
    edge=smooth(np.minimum.reduce([x,y,31-x,31-y])/5)
    a,b,c,d=[int(bool(m&k)) for k in (1,2,4,8)]
    f=(a*(1-u)+b*u)*(1-w)+(d*(1-u)+c*u)*w
    # Perimeter sample and facet tilt depend only on the two shared corners.
    du=((b-a)*(1-w)+(c-d)*w)*smooth(np.minimum(x,31-x)/5)
    dv=((d-a)*(1-u)+(c-b)*u)*smooth(np.minimum(y,31-y)/5)
    light=.86*dv+.35*du
    seed=41+v*93
    def texture(k):
        g=albedo(k,seed+x,105+(m%8)*51+y)
        h=albedo(k,80+(x%31),82+(y%31))
        return (edge*g+(1-edge)*h).clip(-42,42)
    grit=texture(1 if level==4 else level)
    cracks=texture(2)
    ruff=cracks*.0023+grit*.0015+edge*vary(32,32,[(2,2,.045),(6,7,.036),(14,13,.022)])
    # Allow taper at corners, with an inset second band of chipped shale.
    z=(f-.5+ruff*(4*f*(1-f) if level else 1))*32
    if level==0:
        earth=paint('b5a692',grit*.56)
        gravel=paint('a69785',grit*.62+cracks*.22)
        return rgba(blend(earth,gravel,smooth(z/7+.5)))
    top=paint(['','907f73','7c6e69','b7a590','9c8875'][level],grit*[0,.34,.30,.53,.40][level])
    if m==15:return rgba(top)
    span=[0,1.13,1.17,1.24,1.18][level]
    z=z/span
    tints=['','77665c','74635d','594843','7f6654']
    rock=paint(tints[level],.87*cracks-10*light+1.5*np.floor(z))
    rim=np.sin(2.1*z+.035*cracks)*4
    ridge=np.where((z>0)&(z<1.6),12,-1)+rim
    ridge-=12*smooth(1-abs(z+2.3)*.65)+11*smooth(1-abs(z-3.7))
    ridge+=np.where((cracks>15)&(z>0),11,0)
    ridge-=smooth((-z+4.5)*.18)*[0,17,16,36,18][level]
    raw=rock+ridge[...,None]
    c=blend(raw,top,smooth((z-3)/5))
    c+=np.where((z>4.8)&(z<6.25),10,0)[...,None]
    # Sunlit broken upper lip, with three narrow strata running parallel to the slope.
    highrim=43*smooth(1-abs(z-5.85)/2.8)+17*smooth(1-abs(z-7.9)/3.2)
    shadow=30*smooth(1-abs(z+3.2)/5.4)+10*smooth(1-abs(z+.8)/1.2)
    c+=((highrim-shadow)*(.85 if level==3 else 1.07))[...,None]*np.array([1.08,1,.80])
    alpha=smooth((z+12)/10.5)
    return rgba(c,alpha*255)
