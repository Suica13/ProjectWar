from common import *
# Original wheel paths in the 1280 x 800 survey, with tangent anchors at the bridge ends.
LINES=[
 [(198,136),(211,136),(251,158),(299,178),(328,206),(336,237),(325,272),(302,327),(293,368),(292,428),(330,476),(345,526),(373,573),(405,600),(468,629)],
 [(299,178),(347,184),(401,177),(459,159),(540,190),(616,151),(659,118)],
 [(904,86),(929,118),(923,163),(896,194),(935,247),(955,304),(977,345),(989,384),(986,429),(965,484),(963,538),(941,576),(881,614),(830,620),(758,604),(692,645),(653,667)],
 [(941,576),(960,607),(1010,644),(1060,666)],
 [(353,416),(367,416),(414,401),(442,406),(466,448),(479,472),(459,524),(474,564),(507,586),(572,604),(622,590),(691,566),(748,542),(812,501),(853,417),(899,416),(926,416)],
 [(250,416),(220,416),(186,429),(158,436)],
 [(1030,416),(1062,416),(1102,404)],
 [(888,56),(867,56),(831,80),(798,113),(744,121),(659,118)],
 [(950,56),(958,60),(965,73),(984,81),(1015,94),(1118,146),(1180,166)],
 [(320,752),(294,752),(247,716),(167,654),(100,636)],
 [(378,752),(410,752),(459,717),(530,686),(591,675),(653,667)],
 [(106,636),(163,577),(185,506),(186,429)],
 [(1102,404),(1127,343),(1180,166)],
 [(468,629),(518,630),(591,675)],
 [(922,151),(882,145),(798,113)],
 [(358,539),(377,608),(356,673),(354,747)],
 [(927,56),(930,81),(929,118)],
 [(853,417),(863,385),(853,308),(832,267),(856,208),(896,194)]]
def ribbon():
    y,x=np.mgrid[:100,:256];a=(y-49.5)
    low=vary(256,100,[(7,6,1),(28,17,.56),(70,44,.37),(185,80,.27)])
    grit=noise(256,100,255,99)
    f=np.abs(a)+low*2.9
    rgb=paint('baa792',low*6+grit*6)
    rgb=blend(rgb,gray('978270'),smooth((f-27)/9)*.78)
    chrome=smooth((47-f)/14)
    # Parallel tires, narrow inner rib and staggered diagonal lugs.
    p=np.abs(np.abs(a)+.64*low-19)
    t=np.abs(((x+abs(a)*.88+np.sign(a)*4+low*.8)%9)-4)
    tread=(1-smooth((p-2)/4))*(.60+.22*(t<1.8)+.1*(p<.85))
    rgb=blend(rgb,paint('786252',grit*6),tread)
    rgb=blend(rgb,paint('d9c9ae',grit*3),((p>4.1)&(p<5.3))*.35)
    return rgba(rgb,(83+18*low+grit*12+tread*88)*chrome)
def line_samples(points):
    p=np.array(points)*4
    p=np.vstack((p[0],p,p[-1]))
    out=[]
    for i in range(1,len(p)-2):
        a,b,c,d=p[i-1:i+3]
        for t in np.linspace(0,1,11,endpoint=False):
            out.append(.5*(2*b+(-a+c)*t+(2*a-5*b+4*c-d)*t*t+(-a+3*b-3*c+d)*t*t*t))
    return np.vstack((*out,p[-2]))
def path(pts,strip):
    # Approximate arclength only within a narrow ribbon, using the closest sample segment.
    origin=np.maximum(np.floor(pts.min(0)-54).astype(int),0)
    wide,high=np.minimum(np.ceil(pts.max(0)+54).astype(int),[W*32,H*32])-origin
    pts=pts-origin
    dst=np.full((high,wide),10000.)
    uv=np.zeros((high,wide,2),np.float32)
    s=0.
    for p,q in zip(pts,pts[1:]):
        x0,y0=np.maximum([0,0],np.floor(np.minimum(p,q)-55).astype(int))
        x1,y1=np.minimum([wide,high],np.ceil(np.maximum(p,q)+55).astype(int))
        v=q-p;length=np.linalg.norm(v); a,b=v/length
        if x0<x1 and y0<y1:
            y,x=np.mgrid[y0:y1,x0:x1];x=x-p[0]+.5;y=y-p[1]+.5
            t=(a*x+b*y).clip(0,length);delta=(x-a*t)**2+(y-b*t)**2
            field=dst[y0:y1,x0:x1];mask=delta<field
            field[mask]=delta[mask]
            coord=uv[y0:y1,x0:x1]
            coord[mask,0]=s+t[mask];coord[mask,1]=np.copysign(np.sqrt(delta[mask]),a*y[mask]-b*x[mask])
        s+=length
    valid=dst<2500
    u,v=uv[valid].T
    buf=np.zeros((high,wide,4),'uint8')
    buf[valid]=np.asarray(strip)[(v+50).astype(int).clip(0,99),u.astype(int)%256]
    return Image.fromarray(buf),tuple(map(int,origin))
def build():
    strip=ribbon()
    strip.save(ROOT/'rebuild/ODESSA_WEST_track_sample.png')
    im=canvas(W*32,H*32)
    for l in LINES:im.alpha_composite(*path(line_samples(l),strip))
    layers['Roads']=split(im,'bends')
