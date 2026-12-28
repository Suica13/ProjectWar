"""Rebuild the full editable source from the fixed mine survey and art kit. Never edit the older map."""
from common import *
import earth,steel,tracks,layout,yards,grades,sys,support,ridge
mapname=ROOT/(ID+'.tmx')
if mapname.exists() and '--rebuild' not in sys.argv:raise SystemExit('Use --rebuild on a spare copy to replace hand edits.')
b,f,hubs,points=layout.positions()
sites=hubs+points+[v[2:] for v in b+f if v[1] not in ('wall','cargo','tower','loader','tanks')]
slabs=yards.footprint(b,f,hubs)
support.clear_rock(slabs,S['Cliffs'])
S['Cliffs'][:]=[c for c in S['Cliffs'] if c['id'] not in ridge.REPLACED]
for c in S['Cliffs']:
    # Leave a walkable approach on both sides of the outermost breaching panels.
    if c['id']==105:
        c['w']-=64;c['x']+=32
    if c['id'] in (172,174,177):
        delta=c['x']+c['w']/2-72*32
        c['w']-=delta;c['x']-=delta/2
earth.build(sites,slabs|ridge.wall_grid().repeat(2,0).repeat(2,1))
steel.build()
tracks.build()
yards.build(slabs,points,hubs)
yards.blockers(slabs)
ts=layout.render_assets()
ridge.build()
z=grades.heightmap(layers,{key[len(ID)+1:]:n for key,_,n in TSETS})
support.validate(layers,{key[len(ID)+1:]:n for key,_,n in TSETS},z)
m=ET.Element('map',version='1.10',orientation='orthogonal',renderorder='right-down',width=str(W),height=str(H),tilewidth="32",tileheight="32",infinite="0",nextobjectid='900',nextlayerid='30')
props(m,name='[M]敖德萨矿山基地 [Tilemap]',environment='ground',weather='clear',lightAngle=-10.,worldTileSize=80,seed=SEED)
for name,count,first in TSETS:sub(m,'tileset',firstgid=first,source='assets/'+name+'.tsx')
order=['Ground','Hills','Summits','UpperBench','Caprock','Minerals','Oxide','Dust','Shade','Roads','RockCuts','Foothills','Ridge','Foundations','Aprons','HQMarkings','WallBed','Abutments','Deck','Bridges']
for idx,k in enumerate(order,1):
    t=sub(m,'layer',id=idx,name=k,width=W,height=H)
    sub(t,'data',encoding='csv').text='\n'+',\n'.join(','.join(map(str,q)) for q in layers[k])+'\n'
for idx,k in enumerate(['Props','Buildings','Cliffs','West HQ','East HQ','Objectives','BridgeCenters'],len(order)+1):
    g=sub(m,'objectgroup',id=idx,name=k)
    if k in ('Buildings','Props'):
        for n,typ,x,y,w,h in (b if k=='Buildings' else f):
            name=('shed' if k=='Buildings' else typ)+'-'+str(n)
            sub(g,'object',id=n,name=name,x=x-w/2,y=y+h/2,width=w,height=h,gid=ts[typ])
        if k=='Buildings':
            for n,name,x,y,w,h in ridge.modules():
                sub(g,'object',id=n,name=name,x=x-w/2,y=y+h/2,width=w,height=h,gid=ts['blastwall'])
        continue
    g.set('visible','0')
    if k=='Cliffs':
        for obj in S[k]:
            x,y,w,h=[obj[q] for q in ('x','y','w','h')]
            sub(g,'object',id=obj['id'],x=x-w/2,y=y-h/2,width=w,height=h)
    elif k=='BridgeCenters':
        for i,(label,x,y,n) in enumerate(steel.BRIDGES):
            sub(sub(g,'object',id=300+i,name=label,x=(x+n/2)*32,y=(y+1)*32),'point')
    else:
        for o in S[k]:sub(sub(g,'object',id=o['id'],name=o['name'],x=o['x'],y=o['y']),'point')
assert len({o.get('id') for o in m.iter('object')})==len(list(m.iter('object')))
xml(m,mapname)
(ROOT/'.gdignore').touch()
import catalog
print(len(b),'Buildings',len(f),'Props',len(TSETS),'atlases',sum(x[1] for x in TSETS),'ids',np.unique(z,return_counts=True))
