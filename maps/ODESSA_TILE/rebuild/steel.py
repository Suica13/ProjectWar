from common import *
def lane(vertical,style=0):
    # 32 px deck plate. Centre wear and the outer expansion joints repeat with the beam.
    v,u=np.mgrid[:64,:128]; a=u%32;b=v%32
    metal=paint('5a5b58',np.random.default_rng(991).uniform(-7,7,(64,128)))
    def add(test,c):metal[test]+=c
    for test,c in [(b//16==1,-5),((a==0)|(a==31),-41),((b%16==0)|(b==31),-42),
            (a==1,34),(a==30,-18),(b%16==1,32),(b%16==15,-23),((a%4==0)&(a>2)&(a<30),-12),
            ((a%4==1)&(a>2)&(a<30),8),((a>1)&(a<30)&((b==3)|(b==13)|(b==19)|(b==29)),6),
            (((v<5)|(v>=59)),-28),(((v==6)|(v==57)),27)]:
        add(test,c)
    for y in (3,12,19,28,35,44,51,60):
        for x in (3,28,35,60,67,92,99,124):
            metal[y-1:y+1,x:x+2,:]=gray('283237')
            metal[y,x+1]=gray('b3b9a7')
    if style:
        n=noise(128,64,13,9)
        sel=(n>.35)&(u>4)&(u<124)
        metal[sel]+=[15,2,-11] if style==1 else [-12,-7,-5]
    for y in (0,63):
        metal[y]=gray('252c33')
    metal[:,127]=metal[:,0]
    im=rgba(metal)
    return im.transpose(Image.Transpose.TRANSPOSE) if vertical else im
def road(k):
    out=canvas(128)
    mask=k if k<16 else 10 if k<18 else 5
    style=0 if k<16 else 1+k%2
    if not k:return out
    if mask in (5,10):
        out.paste(lane(mask==5,style),(32,0) if mask==5 else (0,32))
        return out
    h,v=lane(False),lane(True)
    out.paste(h.crop((32,0,96,64)),(32,32))
    if mask&1:out.paste(v.crop((0,0,64,32)),(32,0))
    if mask&2:out.paste(h.crop((96,0,128,64)),(96,32))
    if mask&4:out.paste(v.crop((0,96,64,128)),(32,96))
    if mask&8:out.paste(h.crop((0,0,32,64)),(0,32))
    d=ImageDraw.Draw(out)
    for x,y in [(35,35),(86,35),(35,86),(86,86)]:
        d.rectangle((x,y,x+6,y+6),'#28303a')
        d.line((x+1,y+5,x+5,y+1),'#d99939',2)
    return out
def rail(k):
    vertical=k>=3;t=k%3
    o=canvas(128);d=ImageDraw.Draw(o)
    def rect(x,y,x2,y2,c):
        box=(y,x,y2,x2) if vertical else (x,y,x2,y2)
        d.rectangle(box,'#'+c if type(c)==str else c)
    for side in [0,1]:
        # coordinates u along beam, v measured out from free lane
        def b(x,y,u,v,c):
            rect(x,96+y if side else 31-v,u,96+v if side else 31-y,c)
        depth=(9 if vertical else 15) if side else 8
        if not side:
            b(0,8,127,15,(32,24,28,58));b(0,8,127,11,(31,21,20,78))
        b(0,0,127,depth,'1e262b')
        for j in range(0,128,16):
            b(j+1,1,j+14,depth-2,'465158')
            b(j+2,1,j+13,depth-3,'28323a')
            for u in range(1,15):
                a=2+int(abs(7-u)*(depth-5)/7)
                b(j+u,a,j+u,a+1,'576066')
            b(j+7,1,j+8,depth-2,'1f252a')
            b(j+8,2,j+8,depth-3,'768181')
        b(0,0,127,5,'293035')
        b(0,2,127,3,'866037')
        for j in range(0,128,32):
            b(j+2,1,j+29,4,'c59442'); b(j+2,4,j+29,4,'d8bb80')
            b(j+1,1,j+3,6,'4b5555');b(j+2,2,j+2,5,'bfc3b0')
            b(j+15,1,j+16,4,'af6b2c')
            if not j%64:
                b(j+4,0,j+10,depth,'222831')
                b(j+5,1,j+9,depth-2,'697374')
                b(j+5,depth-2,j+9,depth-2,'a9a687')
        if t!=1:
            def e(x,y,u,v,c):
                if t==0:b(x,y,u,v,c)
                else:b(127-u,y,127-x,v,c)
            e(0,0,28,depth+6,'352f30');e(1,1,27,depth+4,'6c6256')
            e(2,2,26,depth+1,'a99b80');e(3,2,25,8,'413935')
            for u in range(4,23):
                for j in range(2,9):
                    if (u+(1 if side else -1)*j)%9<4:e(u,j,u,j,'dcb468')
            for x in (4,20):
                e(x,10,x+2,12,'524941');e(x+1,11,x+2,12,'d5c4a3')
            e(29,1,38,11,'202833');e(30,2,37,8,'a34b27')
            e(31,3,36,6,'ffc452');e(32,4,35,5,'ffeb98')
    return o
BRIDGES=[('West',30,51,15),('East',115,51,15),('South',39,93,9),('North',111,6,9)]
def build():
    roads=[road(i) for i in range(20)]
    a=store('roads',sheet(roads,4))
    rails=[rail(i) for i in range(6)]
    b=store('bridges',sheet(rails,3))
    deck=empty();beams=empty()
    # Separate ambient contact only under the girder, along with abutments.
    stamps=[]
    for k in range(3):
        sh=canvas(32,160);d=ImageDraw.Draw(sh)
        for j in range(52):
            d.line((0,j,31,j),fill=(39,23,29,int(92*smooth((j+1)/9))))
        if k!=1:
            for y in [39,128]:
                d.rectangle((0,y,31,y+24),'#5d5144')
                d.rectangle((1,y+1,30,y+22),'#93816d')
                d.rectangle((3,y+3,28,y+20),'#b19f86')
                for x in [4,25]:
                    d.rectangle((x,y+5,x+2,y+7),'#443a34')
                    d.line((x,y+7,x+2,y+7),'#dbc9a5')
        stamps.append(sh)
    q=store('piers',sheet(stamps,3))
    bed=empty()
    for name,x,y,n in BRIDGES:
        for i in range(n):
            j=i if i<4 else (12+i-n if i>=n-4 else 4+i%4)
            stamp(deck,a,16,x+i,y,8+i%4,9,1,2)
            stamp(beams,b,12,x+i,y-1,j,0,1,4)
            stamp(bed,q,3,x+i,y-2,0 if i==0 else 2 if i==n-1 else 1,0,1,5)
    layers.update(Deck=deck,Bridges=beams,Abutments=bed)
