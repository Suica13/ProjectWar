from common import *
from buildings import *
def pipe(d,x,y,u,v,w=7):
    # Painted steel conveyor on timber sleepers, texture tied to distance.
    dx=u-x;dy=v-y;dist=math.hypot(dx,dy);a=dx/dist;b=dy/dist
    for du,dv,c,size in [(-2,-3,'#544642',w+2),(0,0,'#2b3030',w+2),(0,0,'#858077',w),(0,0,'#453d37',w-4),(1,1,'#5e5d56',w-6)]:
        d.line((x+du,y+dv,u+du,v+dv),c,size)
    for t in range(3,int(dist),8):
        i=x+t*a;j=y+t*b;l=w*.5
        d.line((i-b*l,j+a*l,i+b*l,j-a*l),'#a79c8b',1)
        d.line((i-b*l+a,j+a*l+b,i+b*l+a,j-a*l+b),'#4a4b45',1)
def hopper():
    im=canvas(136,154);d=ImageDraw.Draw(im)
    for x,y in [(8,15),(64,4),(100,87),(31,120)]:
        d.rectangle((x-3,y-3,x+25,y+25),'#64594c'); d.rectangle((x,y,x+24,y+24),'#86786a')
        d.rectangle((x+3,y+3,x+22,y+20),'#625f55')
    pipe(d,21,30,42,130,9);pipe(d,42,130,114,98,8)
    pipe(d,114,98,74,18,11);pipe(d,75,18,54,94,8)
    for x,y in [(21,28),(76,19),(113,97),(44,130)]:
        paint_metal(im,x-11,y-10,21,19,'916f5b',True)
        d.rectangle((x-6,y-6,x+6,y+6),'#ccb993')
        d.rectangle((x-5,y-5,x+5,y+5),'#4b423b')
        d.line((x-4,y-4,x+4,y+4),'#8a7566',2)
        d.line((x+4,y-4,x-4,y+4),'#8a7566',2)
    # Short visible walls beneath the headhouse. The surrounding conveyor stays in plan.
    d.rectangle((36,104,70,116),'#483b33')
    paint_metal(im,35,78,37,29,'986953',False,True,True)
    d.line((36,107,70,107),'#b49270')
    for i in (39,47,55,63):
        d.rectangle((i,109,i+5,113),'#302e2b')
        d.line((i+1,110,i+4,110),'#81837a')
    d.line((36,115,70,115),'#a38560')
    paint_metal(im,35,113,16,9,'846851')
    fan(d,46,90,7);fan(d,62,96,7)
    for x,y in [(13,42),(98,108),(79,25),(39,112)]:
        d.rectangle((x,y,x+3,y+3),'#c49c50')
    return im
def tanks():
    im=canvas(96,104);d=ImageDraw.Draw(im)
    pipe(d,22,68,70,32,7)
    d.rectangle((36,66,60,74),'#5c493c')
    d.rectangle((41,69,55,74),'#3b3730')
    paint_metal(im,35,33,27,34,'916953',False,True,True)
    for x,y in [(23,78),(73,23)]:
        for j in range(4,-1,-1):
            d.ellipse((x-20,y-20+j,x+20,y+20+j),'#524138' if j==4 else '#725643')
        y-=2
        for rad,c in [(20,'#59463b'),(19,'#7d6860'),(16,'#4c4340'),(15,'#b3947d'),(13,'#947765')]:
            d.ellipse((x-rad,y-rad,x+rad,y+rad),c)
        for t in np.arange(0,2*pi,pi/6):
            d.line((x,y,x+14*cos(t),y+14*sin(t)),'#68554a')
            d.line((x,y+1,x+14*cos(t),y+1+14*sin(t)),'#c1a288')
        d.ellipse((x-3,y-3,x+3,y+3),'#5a4b41')
    return im
def cargo():
    im=canvas(80,76);d=ImageDraw.Draw(im)
    for i,c in enumerate(('665b4f','735046','595950')):
        x=4+i*19
        paint_metal(im,x,6,17,42,c,True)
        d.rectangle((x+2,7,x+5,9),'#aa9c81')
    paint_metal(im,13,50,43,17,'58544c')
    for y in (12,26,40):
        d.ellipse((61,y-1,69,y+7),'#473b34');d.ellipse((62,y,68,y+6),'#9a733f')
        d.point((65,y+2),'#ccb386')
    return im
def bunker(k):
    # Model both orientations facing the camera. Rotating a vertical sprite would turn the door sideways.
    if k:return shed(112,76,'989689',hangar=True,wide=True)
    return shed(76,112,'989689',hangar=True)
def wall():
    im=canvas(130,53);d=ImageDraw.Draw(im)
    for size,off,col in [(8,-3,'#433931'),(6,0,'#736b5c'),(4,2,'#ada594')]:
        d.line((4,10+off,88,10+off,124,45+off),col,size)
    for i in range(4,121,14):
        y=10+max(0,i-88)
        d.rectangle((i-2,y-3,i+2,y+3),'#574e44')
        d.rectangle((i-1,y-1,i+1,y+2),'#b1a894')
    return im
