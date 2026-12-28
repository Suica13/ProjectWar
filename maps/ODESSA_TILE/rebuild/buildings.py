from common import *
def paint_metal(im,x,y,w,h,color='827d72',flip=False,fluting=True,roof=False):
    # Procedural weathered corrugated metal. All heights are screen-normal.
    rows,cols=np.mgrid[0:h,0:w];a,b=(rows,cols) if flip else (cols,rows)
    width=h if flip else w
    n=noise(w,h,4,3)*7+npr.normal(0,5,(h,w))
    if fluting:n+=np.where(a%4<1,-18,np.where(a%4==1,13,0))
    if roof:n+=np.where(a<width/2,-17,10)-np.abs(a-width/2)*.36
    n+=(noise(w,h,5,3)<-.17)*(-6)
    n+=(b%16==0)*(-10)+(b%16==1)*7
    p=paint(color,n)
    for k,amount in [(0,-45),(1,-15),(2,24),(-3,-16),(-2,23),(-1,-56)]:
        if w>6:p[:,k]+=amount
        if h>6:p[k]+=amount
    im.paste(rgba(p),(x,y))
def fan(d,x,y,rad,light=False):
    for j,c in [(0,'#3b3734'),(1,'#b0a797'),(2,'#595655'),(3,'#302f2e')]:
        k=rad-j
        d.ellipse((x-k,y-k,x+k,y+k),c)
    for q in range(7):
        a=q*pi*2/7
        d.line((x,y,x+int((rad-3)*cos(a)),y+int((rad-3)*sin(a))),'#716e65',2)
    d.ellipse((x-1,y-1,x+1,y+1),'#afa799')
def roller(d,left,y,right,bottom,variant):
    """A recessed bay with a narrow header, guides and a flush threshold."""
    d.rectangle((left-1,y-1,right+1,bottom),'#373431')
    d.rectangle((left,y,right,bottom-1),'#454440')
    for j in range(y+2,bottom-1):
        tone=['#454845','#73736a','#5b5c56'][j%3]
        d.line((left+1,j,right-1,j),tone)
    d.line((left-1,y,left-1,bottom-1),'#352f2b')
    d.line((right+1,y,right+1,bottom-1),'#a39b85')
    if variant and bottom-y>=9:
        for i in range(left+3,right-1,5):
            d.rectangle((i,y+3,min(i+2,right-1),y+4),'#272e2e')
            d.line((i,y+3,min(i+2,right-1),y+3),'#828b82')
    d.line((left-1,bottom,right+1,bottom),'#a09987')
    for x in (left-3,right+2):
        for j in range(bottom-4,bottom):
            d.line((x,j,x+1,j),'#c69750' if j%3 else '#453f37')

def shed(w,h,color,t=0,hangar=False,wide=False):
    # Camera pitch only. Even-width canvases have their centre between two pixel columns.
    assert w%2==0
    im=canvas(w,h); d=ImageDraw.Draw(im)
    tall=h>60
    front=(21 if tall else 16) if hangar else (14 if tall else 10 if h>=42 else 9)
    base=h-4
    eave=base-front
    l=2;end=w-1-l;mid=w//2
    rise=5 if hangar else 3
    if wide:rise=0
    top=2+rise
    # Narrow contact line along the slab. Long shadows belong to the game.
    d.rectangle((l,base-1,end,base+1),(49,41,37,202))
    d.line((l+1,base+2,end-1,base+2),(49,40,34,92))
    # Warm concrete pilasters, eave shadow and a clad gable above the doors.
    d.rectangle((l+1,eave-rise,end-1,base),'#554c40')
    for j in range(front):
        d.line((l+1,eave+j,end-1,eave+j),['#3d3833','#51483d','#62594d','#8c7d68'][min(3,j)])
        for x in range(l+2,mid,4):
            for col in (x,w-1-x):
                d.point((col,eave+j),'#574d43' if j>2 else '#403833')
    d.line((l+1,base,end-1,base),'#423a32',2)
    for x in (l+1,end-1):
        d.line((x,eave,x,base),'#4b4239')
    if rise:
        d.line((mid-3,eave,mid+2,eave),'#2f3431')
    bays=2 if hangar and wide or (t==2 and w>=52) else 1
    span=(w-12)//bays
    for k in range(bays):
        cx=6+k*span+span//2
        half=int(span*(.35 if hangar else .30 if t!=1 else .265))
        roller(d,cx-half,eave+(5 if front>=13 else 3),cx+half-1,base-1,hangar or t==0)
    if front>=13:
        for a in (l+2,end-4):
            d.rectangle((a,eave+5,a+2,base-2),'#534c41')
            d.line((a,eave+5,a+2,eave+5),'#bca777')
        d.line((mid-3,eave+3,mid+2,eave+3),'#c9b590')
    # Corrugation follows the projected roof planes and changes lighting at the ridge.
    metal=gray(color)
    for x in range(l,end+1):
        f=abs(x+.5-mid)/(mid-l-.5)
        offset=round(rise*f)
        y1=2+offset;y2=eave-rise+offset
        for j in range(y1,y2+1):
            grain=((x*1259+j*719+j*x*13)^(j*47+x*613))%11-5
            tint=(-20 if x<mid else 9) if not wide else (-13 if j<eave//2 else 9)
            ribs=(-16,9,-2,2)[(j if wide else x)%4]
            patch=3*math.sin(.28*x+.17*j)+3*math.sin(.6*x-.11*j)
            rgb=tuple(max(0,min(255,int(v+grain+tint+ribs+patch))) for v in metal)
            d.point((x,j),rgb)
        if not wide:
            for j in range(y1+4,y2-2,19 if hangar else 15):
                d.point((x,j),'#615c51')
                d.point((x,j+1),'#bbb4a1' if x>=mid else '#a29d90')
                if x%6==0:d.point((x,j),'#534a40')
        d.point((x,y1),'#5a554e')
        d.point((x,y2-1),'#c5bba6' if x>mid else '#a39987')
        d.point((x,y2),'#413c36')
    for x in (l,end):
        d.line((x,top,x,eave),'#524c45')
        d.line((x+1 if x==l else x-1,top,x+1 if x==l else x-1,eave-1),'#aca390')
    if wide:
        crown=(eave+2)//2
        for j,c in [(-1,'#47443d'),(0,'#bdb6a0'),(1,'#918a7a')]:
            d.line((l+1,crown+j,end-1,crown+j),c)
        for x in range(l+7,end-8,17):
            d.line((x,3,x,eave-2),'#6e6a5e')
            d.line((x+1,3,x+1,eave-2),'#ada790')
            for v in (crown-10,crown+4):
                d.rectangle((x+3,v,x+10,v+5),'#515451')
                d.rectangle((x+4,v+1,x+9,v+3),'#87948e')
    else:
        d.rectangle((mid-1,2,mid,eave-rise),'#635c50')
        d.line((mid,2,mid,eave-rise-1),'#c9c1a9')
        if hangar or t==0:
            half=4 if hangar else 2
            for x in ((l+mid)//2,w-(l+mid)//2):
                for y in range(10,eave-11,19 if hangar else 15):
                    d.rectangle((x-half-1,y-1,x+half,y+8),'#52534f')
                    d.rectangle((x-half,y,x+half-1,y+6),'#81908d')
                    for j in [0,4,7]:d.line((x-half,y+j,x+half-1,y+j),'#b5b4a8')
        if t==1:
            for y in ([12,eave-19] if tall else [10]):
                paint_metal(im,6,y,12,9,'777668',True)
                fan(d,end-9,y+5,6)
        if t==2:
            for x in (11,mid-1,w-12):fan(d,x,12,6)
    # A poured sill runs the full width under the facade. Keep all contact inside the sprite.
    for x in (l,end):
        d.line((x,eave+1,x,base),'#4c4338')
        sign=1 if x==l else -1
        d.line((x+sign,eave+2,x+sign,base-1),'#9d907d')
        d.line((x-sign,top+2,x-sign,base+1),(44,36,33,98))
        d.line((x-2*sign,top+4,x-2*sign,base+1),(44,36,33,42))
    d.line((l,base,end,base),'#8e836f')
    d.line((l-1,base+1,end+1,base+1),'#413a32')
    d.line((l-1,base+2,end+1,base+2),(42,34,28,154))
    d.line((l,base+3,end,base+3),(47,39,33,67))
    for x in range(l+2,end-2,8):
        for col in (x,w-1-x):d.point((col,base),'#615647')
    shape=np.asarray(im)[:,:,3]
    assert np.array_equal(shape,shape[:,::-1]), 'Off-centre shed silhouette'
    return im

def ruin(w,h,col):
    o=canvas(w,h);d=ImageDraw.Draw(o)
    d.rectangle((3,4,w-4,h-4),'#685e53')
    d.rectangle((4,5,w-5,h-5),'#857a69')
    d.polygon([(6,5),(w-5,9),(w-8,h-8),(9,h-10)],'#393330')
    for i in range(w*h//9):
        x=r.randrange(4,w-4);y=r.randrange(4,h-4); s=r.randint(1,4)
        c=r.choice(['#594e45','#554842','#85735e','#918271','#645952','#3e3936'])
        d.polygon([(x-s,y),(x,y-2),(x+s,y+2),(x+1,y+2)],c)
        d.point((x,y+1),'#ada18b')
    for x in (3,w-6):
        for y in range(6,h-6,11):
            if r.random()>.2:
                d.rectangle((x,y,x+2,y+6),'#473d3a');d.rectangle((x+1,y,x+2,y+3),'#a5998c')
    for i in range(3):
        x=r.randint(4,w-19);y=r.randint(7,h-16)
        for j in range(11):
            d.line((x+j,y-j//2,x+j+4,y+6-j//2),'#'+col if j%3 else '#504540')
    for i in range(4):
        x,y=r.randrange(4,w//2),r.randrange(7,h-7)
        u,v=r.randrange(w//2,w-3),int(np.clip(y+r.randrange(-16,17),4,h-5))
        d.line((x,y-1,u,v-1),'#383033',3); d.line((x,y,u,v),'#986146',2)
        d.line((x,y+1,u,v+1),'#c2a37b')
    return o
