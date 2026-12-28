"""Building and prop placement in 5120 x 3200 source pixels."""
from common import *
from steel import BRIDGES
from tracks import LINES,line_samples
from buildings import shed,ruin,paint_metal,fan,roller
from objects import bunker,cargo,hopper,tanks,wall

# Relative centre, dimensions, metal and roof profile are fixed on both states.
MODELS={'shed':(44,76,'a9a397',0),'workshop':(44,76,'838987',1),'store':(56,44,'8a8073',2),
        'pump':(56,36,'89705e',2),'switchroom':(48,42,'928c7e',1),
        'narrow':(38,54,'989387',0),'utility':(38,54,'818789',1),'annex':(40,40,'877c70',1),
        'warehouse':(296,444,'96978f',3)}
west={4:'pump',10:'switchroom',11:'shed',20:'shed',24:'workshop',25:'workshop',40:'store',44:'shed',58:'store',
      59:'workshop',84:'workshop',85:'shed',92:'store'}
def kind(o):
    n=o['id']
    if n==19:return 'annex'
    if n in west:return west[n]
    if n>=93:return 'warehouse'
    if n<=10:return 'pump' if n<=4 else 'switchroom'
    if o['w']>50:return 'store'
    return 'workshop' if n%3==0 else 'shed'
def texture_depot(w,h):
    # A large, twin-bay maintenance hall with north lights, exhaust stacks and sliding steel doors.
    im=canvas(w,h);d=ImageDraw.Draw(im)
    d.rectangle((3,5,w-4,h-4),'#504b43')
    for col in range(2):
        x=5+col*144
        paint_metal(im,x,6,142,h-47,'91928a',False,True,True)
        for i in range(7):
            y=18+i*54
            d.rectangle((x+3,y,x+138,y+2),'#595a53')
            d.line((x+3,y+3,x+138,y+3),'#b1ae99')
            for j in range(2):
                xx=x+9+j*72
                d.rectangle((xx-1,y+9,xx+53,y+20),'#55544d')
                d.rectangle((xx,y+10,xx+53,y+17),'#9f9e90')
                for u in range(6):
                    x1=xx+2+9*u
                    d.rectangle((x1,y+10,x1+6,y+16),'#606d6c')
                    d.line((x1,y+10,x1+6,y+10),'#c7c6b5')
                    d.line((x1,y+14,x1+6,y+14),'#718180')
            d.line((x+1,y+30,x+140,y+30),'#575952')
            d.line((x+1,y+31,x+140,y+31),'#b0af9e')
        for dx in (2,67,133):
            d.rectangle((x+dx,7,x+dx+4,h-44),'#56584f')
            d.line((x+dx+3,8,x+dx+3,h-43),'#c6bfb0',2)
        for j in (59,221,329):
            paint_metal(im,x+55,j-13,30,28,'777369',True)
            fan(d,x+70,j,11)
        for i in range(2):
            xx=x+10+68*i
            roller(d,xx,h-34,xx+52,h-6,True)
            d.rectangle((xx-2,h-42,xx+54,h-37),'#473e36')
            for k in range(0,51,8):
                d.line((xx+k,h-37,xx+k+4,h-41),'#cf9e54',3)
    d.line((3,h-4,w-4,h-4),'#372f2b',2)
    return im
def tower():
    im=canvas(48,52);d=ImageDraw.Draw(im)
    for a,c in [(2,'#4f4840'),(5,'#9e927e'),(8,'#615e54')]:
        d.rectangle((a,a+3,47-a,50-a),c)
    fan(d,23,25,15)
    for x in (4,39):
        for y in (7,40):d.rectangle((x,y,x+4,y+4),'#c4a478')
    return im
def items():
    return {'portal_a':bunker(0),'portal_b':bunker(1),'cargo':cargo(),'tanks':tanks(),'loader':hopper(),'wall':wall(),'tower':tower()}
def render_assets():
    key=ID+'_structures'
    ts=ET.Element('tileset',version='1.10',name=key,tilewidth='296',tileheight='444',columns='0',tilecount=str(len(MODELS)),objectalignment='bottomleft')
    sub(ts,'grid',orientation='orthogonal',width=1,height=1)
    for i,(kind,(w,h,col,v)) in enumerate(MODELS.items()):
        base=ID+'_'+kind
        im=texture_depot(w,h) if v==3 else shed(w,h,col,v)
        im.save(A/(base+'.png'))
        debris=ruin(w,h,col)
        if v==3:
            d=ImageDraw.Draw(debris)
            for y in range(12,430,54):
                for x in (10,148):
                    u=x+r.randrange(35)
                    paint_metal(debris,u,y+6,r.randint(43,95),r.randint(11,27),'68645e')
                    d.line((x,y,x+128,y+r.randint(-8,19)),'#433932',6)
                    d.line((x,y+1,x+128,y+r.randint(1,18)),'#976d53',3)
        debris.save(A/(base+'-ruin.png'))
        tile=sub(ts,'tile',id=i,type='Building')
        props(tile,hp=50000 if v==3 else 20000,shadowLength=40.0 if v==3 else 22.0,destroyedFile=base+'-ruin.png')
        sub(tile,'image',width=w,height=h,source=base+'.png')
        sub(sub(tile,'objectgroup',id=1),'object',id=1,x=4,y=5,width=w-8,height=h-10)
    from ridge import fortifications
    wall_id=fortifications(ts)
    first=register(key,ts,len(MODELS)+1)
    assets=items()
    ts=ET.Element('tileset',version='1.10',name=ID+'_props',tilewidth='144',tileheight='167',columns='0',tilecount=str(len(assets)),objectalignment='bottomleft')
    sub(ts,'grid',orientation='orthogonal',width=1,height=1)
    for i,(key,im) in enumerate(assets.items()):
        ext=canvas(im.width+8,im.height+13)
        alpha=np.asarray(im)[:,:,3].astype(float)
        # Keep the contact shadow attached to the walls, including on narrow sheds.
        for dx,dy,amount in [(0,-4,.13),(0,-2,.18),(-2,0,.17),(2,0,.17),(0,2,.21)]:
            shadow=rgba(paint('302723',alpha*0),alpha*amount)
            ext.alpha_composite(shadow,(4+dx,6+dy))
        ext.alpha_composite(im,(4,6))
        name=ID+'_'+key+'.png';ext.save(A/name)
        ti=sub(ts,'tile',id=i)
        sub(ti,'image',source=name,width=ext.width,height=ext.height)
    decor=register(ID+'_props',ts,len(assets))
    return {k:first+i for i,k in enumerate(MODELS)}|{k:decor+i for i,k in enumerate(assets)}|{'blastwall':first+wall_id}

def positions():
    blocks=[]; placed=[]; fixed=[]; objectives=[]; hubs=[]
    def protect(x,y,w,h):blocks.append((x,y,w,h))
    for c in S['Cliffs']:
        if c['id']==191:c['x']+=48
        protect(c['x'],c['y'],c['w'],c['h'])
    for name,x,y,n in BRIDGES:protect((x+n/2)*32,(y+1)*32,n*32+20,116)
    for k in ('West HQ','East HQ','Objectives'):
        for o in S[k]:
            size=256 if k!='Objectives' else 176
            box=(o['x'],o['y'],size,size)
            protect(*box)
            (objectives if k=='Objectives' else hubs).append(box)
    def fits(x,y,w,h,gap=4,static=False):
        if min(x-w/2,y-h/2,W*32-x-w/2,H*32-y-h/2)<18:return False
        return all(abs(x-u)>=(w+a)/2+gap or abs(y-v)>=(h+b)/2+gap for u,v,a,b in blocks)
    offsets=[(0,0)]+sorted([(i,j) for i in range(-80,81,2) for j in range(-80,81,2) if i or j],key=lambda p:p[0]**2+p[1]**2)
    # Use the full-size prototype wherever possible. Tighter industrial rows use a shorter module.
    # Find the largest stock module that fits without displacing the source pivot.
    def compact(k):
        return {'shed':'narrow','workshop':'utility','store':'annex','switchroom':'annex'}.get(k,k)
    by_id={o['id']:kind(o) for o in S['Buildings']}
    for n,o in enumerate(S['Buildings']):
        for q in S['Buildings'][:n]:
            a,b=by_id[o['id']],by_id[q['id']]
            def close(a,b):
                return all(2*abs(o[k]-q[k])<MODELS[a][idx]+MODELS[b][idx]+2 for idx,k in enumerate(('x','y')))
            if not close(a,b):continue
            if not close(compact(a),b):by_id[o['id']]=compact(a)
            elif not close(a,compact(b)):by_id[q['id']]=compact(b)
            else:by_id[o['id']]=compact(a);by_id[q['id']]=compact(b)
    for o in sorted(S['Buildings'],key=lambda o:(0 if o['id'] in west else 1 if o['id']>=93 else 2,o['id'])):
        x,y,n=o['x'],o['y'],o['id'];k=by_id[n]
        alt={'shed':'narrow','workshop':'utility','store':'annex','switchroom':'annex','pump':'annex'}.get(k,k)
        choice=None
        for dx,dy in offsets:
            if choice and dx*dx+dy*dy>=choice[0]:break
            for typ in {k:0,alt:1}:
                w,h=MODELS[typ][:2]
                score=dx*dx+dy*dy+(90 if typ!=k else 0)
                if (not choice or score<choice[0]) and fits(x+dx,y+dy,w,h,1):
                    choice=score,typ,x+dx,y+dy,w,h
        assert choice,('no building space',n)
        _,typ,u,v,w,h=choice
        placed.append((n,typ,u,v,w,h));protect(u,v,w,h)
    lines=np.concatenate([line_samples(line) for line in LINES])
    def prop(typ,x,y,w,h,reach=48,track=False):
        for dx,dy in offsets:
            if dx*dx+dy*dy>reach**2:break
            u=x+dx;v=y+dy
            if not fits(u,v,w,h,5):continue
            if track and np.any((abs(lines[:,0]-u)<w*.5+34)&(abs(lines[:,1]-v)<h*.5+34)):continue
            protect(u,v,w,h);fixed.append((500+len(fixed),typ,u,v,w,h))
            return True
        return False
    # West-bridge placements match the accepted kit, including the small horizontal hangar.
    for x,y,w,h in [(156,639,66,92),(519,922,76,110),(1121,721,74,106),(1200,683,74,106),
        (270,1076,74,107),(349,1075,74,107),(1233,1025,75,112),(1313,1025,75,112),
        (602,479,54,118),(1362,612,46,137)]:
        prop('portal_a',x+768,y+960,w,h,70)
    prop('portal_b',1441,1570,114,74,70)
    for i,k,x,y,w,h in S['fixed']:
        if k!='tunnel01A' or (768<=x<2304 and 960<=y<2240):continue
        if not prop('portal_b' if w>h else 'portal_a',x,y,114 if w>h else 72,74 if w>h else 106,65,True):
            prop('portal_a',x,y,60,82,66)
    for i,k,x,y,w,h in S['fixed']:
        if k=='mine01B':prop('loader',x,y,126 if w>100 else 96,148 if h>100 else 99,80)
        if k=='mine01A':prop('tanks',x,y,86,100,62)
        if k=='tower01A':prop('tower',x,y,46,53,44,True)
    for x,y,w,h in [(361,516,77,67),(1068,639,80,75),(523,33,76,60),(1196,31,72,62),
                    (342,1162,78,54),(259,1150,57,47),(1157,594,48,45),(1477,1157,54,81)]:
        prop('cargo',x+768,y+960,w,h,48,True)
    for i,k,x,y,w,h in S['fixed']:
        if k=='wall01E':prop('wall',x,y,107,46,32,True)
        if k not in ('build02A','build03A') or (768<=x<2304 and 960<=y<2240):continue
        if any(abs(u-x)<85 and abs(v-y)<82 for _,_,u,v,a,b in fixed):continue
        prop('cargo',x,y,65,58,35,True)
    # Re-site two fixed props on their own side of the mine rim, leaving the road and
    # the shoulder of the mountain free. No destructible or objective moves with them.
    setbacks={538:('portal_a',3758,1314,64,94),549:('loader',2434,2508,96,99)}
    for j,(n,k,x,y,w,h) in enumerate(fixed):
        if n not in setbacks:continue
        typ,u,v,sw,sh=setbacks[n]
        assert k==typ
        blocks.remove((x,y,w,h))
        w,h=sw,sh
        assert fits(u,v,w,h,5)
        assert not np.any((abs(lines[:,0]-u)<w*.5+32)&(abs(lines[:,1]-v)<h*.5+32)),n
        protect(u,v,w,h)
        fixed[j]=(n,k,u,v,w,h)
    return sorted(placed),fixed,hubs,objectives
