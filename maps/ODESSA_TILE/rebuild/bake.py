"""Bake the saved TMX into a staging folder. No changes to other maps or the catalog."""
from common import *
import sys,subprocess,tempfile,shutil
from grades import heightmap
from steel import BRIDGES
import ridge
if len(sys.argv)<3:raise SystemExit('bake.py tmxrasterizer staging_directory [--baseline]')
strict='--baseline' in sys.argv
stage=Path(sys.argv[2]).resolve()
dest=stage/'assets/maps'/ID;dest.mkdir(parents=True,exist_ok=True)
db=stage/'data/maps';db.mkdir(parents=True,exist_ok=True)
prefix='maps/'+ID+'/'
renderer=sys.argv[1] if len(sys.argv)>1 else 'tmxrasterizer'
m=ET.parse(ROOT/(ID+'.tmx')).getroot()
preview=ROOT/'preview'
preview.mkdir(exist_ok=True)
layers={g.get('name'):np.array(list(map(int,g.findtext('data').strip().rstrip(',').split(',')))).reshape(H,W) for g in m.findall('layer')}
groups={g.get('name'):g.findall('object') for g in m.findall('objectgroup')}
sets={Path(n.get('source')).stem[len(ID)+1:]:(int(n.get('firstgid')),ET.parse(ROOT/n.get('source')).getroot()) for n in m.findall('tileset')}
def render(file,*flags):
    subprocess.run([renderer,'--no-smoothing',*flags,str(ROOT/(ID+'.tmx')),str(preview/file)],check=True)

assert all(m.get(key)==val for key,val in dict(width=str(W),height=str(H),orientation='orthogonal',tilewidth='32',tileheight='32',infinite='0').items())
def seams(kind,start,indices):
    atlas=np.array(Image.open(A/(ID+'_'+kind+'.png')))
    n=atlas.shape[1]//32
    edges={}
    for j,mask in enumerate(indices):
        a=start+j;u=a%n*32;v=a//n*32
        tile=atlas[v:v+32,u:u+32].copy()
        tile[tile[:,:,3]==0]=0
        for direction,sel,pixels in [(0,(1,2),tile[0]),(0,(8,4),tile[-1]),(1,(1,8),tile[:,0]),(1,(2,4),tile[:,-1])]:
            k=(direction,*[bool(mask&s) for s in sel])
            assert np.array_equal(edges.setdefault(k,pixels),pixels),(kind,a,k)
for k in (0,64):seams('slopes',k,list(range(16))*4)
seams('caprock',0,list(range(16))*4)
seams('terrain',0,list(range(16))+[15]*4+[0]*3)

seams('bench',0,list(range(16))*4)
z=heightmap(layers,{n:g for n,(g,ts) in sets.items()})
ridge.validate(layers['Ridge']>0)
assert not ((z>=60)&ridge.dilation(ridge.protected(layers))).any(),'high ground touching a site'
assert not ((layers['Foothills']>0)&ridge.protected(layers)).any(),'foothills under a site'
assert not np.any((layers['Ridge']>0)&((layers['Foundations']+layers['Aprons']+layers['Deck']+layers['WallBed'])>0))
assert np.array_equal(layers['WallBed']>0,ridge.wall_grid())
for _,x,y,n in ridge.WALLS:assert np.ptp(z[y:y+n*4,x-1:x+1])==0
doc=dict(id=ID,name='[M]敖德萨矿山基地 [Tilemap]',source=ID+'.tmx',environment='ground',weather='clear',lightAngle=-10,columns=W,rows=H,width=W*80,height=H*80,
    tileWidth=80,tileHeight=80,headquartersReady=True,obstacles=[],sprites=[],points=[],terraces=[],ramps=[],bases=[],spawns=[],terrainChunks=[],
    mountainTileMask=''.join('1' if a else '0' for a in z.flat))
for key in ('West HQ','East HQ'):
    for o in groups[key]:
        base=next(b.copy() for b in S['anchors']['bases'] if b['name']==o.get('name'))
        base.update(x=float(o.get('x'))*2.5,y=float(o.get('y'))*2.5)
        doc['bases'].append(base)
doc['spawns']=[next(b for b in doc['bases'] if b['id']==s['id']) for s in S['anchors']['spawns']]
for j,row in enumerate(z):
    x=0
    while x<W:
        e=x+1
        while e<W and row[e]==row[x]:e+=1
        if row[x]:doc['terraces'].append(dict(x=x*80,y=j*80,width=(e-x)*80,height=80,z=int(row[x])))
        x=e
for o in groups['Objectives']:
    doc['points'].append(dict(id='point-'+o.get('name'),name=o.get('name'),x=float(o.get('x'))*2.5,y=float(o.get('y'))*2.5,radius=180,number=int(o.get('name'))))
for o in groups['Cliffs']:
    x,y,a,b=[float(o.get(k))*2.5 for k in ('x','y','width','height')]
    doc['obstacles'].append(dict(id='rock-'+o.get('id'),x=x+a/2,y=y+b/2,width=a,height=b,hp=10**9))
ids=set()
for o in groups['Buildings']:
    base,sheet=sets['structures']
    ti=sheet.find(f"./tile[@id='{int(o.get('gid'))-base}']")
    meta={p.get('name'):p.get('value') for p in ti.findall('properties/property')}
    im=ti.find('image')
    x,y,a,b=[float(o.get(k))*2.5 for k in ('x','y','width','height')]
    wall=im.get('source')==ID+'_blastwall.png'
    key=o.get('name') if wall else 'shed-'+o.get('id')
    if not wall:ids.add(int(o.get('id')))
    assert int(im.get('width'))*2.5==a and int(im.get('height'))*2.5==b
    if strict and not wall:
        idx=next(d for d in S['Buildings'] if d['id']==int(o.get('id')))
        assert (x+a/2,y-b/2)==(idx['x']*2.5,idx['y']*2.5)
    if wall:
        mod=next(r for r in ridge.modules() if r[1]==key)
        assert (x+a/2,y-b/2)==(mod[2]*2.5,mod[3]*2.5) and int(meta['hp'])==ridge.WALL_HP
    t=ti.find('./objectgroup/object')
    u,v,p,q=[float(t.get(k))*2.5 for k in ('x','y','width','height')]
    if wall:
        # CityMap grows navigation bounds by 42 units. At the very end of the line
        # the neighbouring steep cell starts 40 units from its centre. Keep that
        # cell out of the destructible footprint while retaining all panel joints.
        col=int((x+a/2)//80)
        if z[int((y-b)//80)-1,col]>=60:
            v+=2.5;q-=2.5
        if z[int(y//80),col]>=60:q-=2.5
    doc['obstacles'].append(dict(id=key,x=x+u+p/2,y=y-b+v+q/2,width=p,height=q,hp=int(meta['hp'])))
    prefix='maps/'+ID+'/'
    doc['sprites'].append(dict(file=prefix+im.get('source'),destroyedFile=prefix+meta['destroyedFile'],buildingId=key,
        x=x+a/2,y=y-b/2,width=a,height=b,shadowLength=float(meta['shadowLength'])))

    for asset in (im.get('source'),meta['destroyedFile']):
        assert Path(asset).name==asset and Image.open(A/asset).size==(a/2.5,b/2.5)
        if not (dest/asset).exists() or not (dest/asset).read_bytes()==(A/asset).read_bytes():shutil.copyfile(A/asset,dest/asset)
if strict:
    assert len(ids)==94 and len(groups['Props'])==74 and len(groups['Cliffs'])==123-len(ridge.REPLACED)
    assert len(doc['sprites'])==94+len(ridge.modules())
    for k,v in S['anchors'].items():assert doc[k]==v,k
for i,a in enumerate(doc['obstacles']):
    for b in doc['obstacles'][:i]:
        assert abs(a['x']-b['x'])*2>=a['width']+b['width'] or abs(a['y']-b['y'])*2>=a['height']+b['height'],(a['id'],b['id'])
for i,a in enumerate(doc['sprites']):
    for b in doc['sprites'][:i]:
        assert abs(a['x']-b['x'])*2>=a['width']+b['width'] or abs(a['y']-b['y'])*2>=a['height']+b['height']

from support import validate
validate(layers,{n:g for n,(g,ts) in sets.items()},z)
assert 'Uphill' not in layers and 'uphill' not in sets
print('PASS seams, geometry and marker-free ground',flush=True)
with tempfile.TemporaryDirectory() as tmp:
    tmp=Path(tmp)
    render(tmp/'pad.png','--show-layer','Foundations')
    a=np.asarray(Image.open(tmp/'pad.png').convert('RGBA'))[:,:,3]
    assert a.min()==0 and a.max()==255
    render(tmp/'rocks.png','--show-layer','RockCuts','--show-layer','Caprock','--show-layer','Ridge','--show-layer','Foothills')
    rocks=np.asarray(Image.open(tmp/'rocks.png').convert('RGBA'))[:,:,3]
    assert not np.any((a>0)&(rocks>0)),'rock under a platform'
    render(tmp/'rim.png','--show-layer','Ridge','--show-layer','Foothills')
    rim=np.asarray(Image.open(tmp/'rim.png').convert('RGBA'))[:,:,3]
    render(tmp/'sites.png','--show-layer','Foundations','--show-layer','Aprons')
    lots=np.asarray(Image.open(tmp/'sites.png').convert('RGBA'))[:,:,3]
    # The guard band includes all partially transparent pixels, even corner shadows.
    expanded=lots>0
    for axis in (0,1):
        for step in (1,2,4,8,1):
            expanded=expanded|np.roll(expanded,step,axis)|np.roll(expanded,-step,axis)
    assert not ((rim>0)&expanded).any(),'rim entered the 16-pixel shoulder'
    render(tmp/'barriers.png','--show-layer','WallBed')
    beds=np.asarray(Image.open(tmp/'barriers.png').convert('RGBA'))[:,:,3]
    assert not np.any((rim>0)&(beds>0)),'rock on the destructible wall foundation'
    print('PASS ridge and scree outside 16px shoulders and wall beds',flush=True)
    for o in groups['Cliffs']:
        x,y,w,h=[float(o.get(k)) for k in ('x','y','width','height')]
        assert not a[math.floor(y):math.ceil(y+h),math.floor(x):math.ceil(x+w)].any(),o.get('id')
    def margin(x,y,w,h):
        l=math.floor(x);r=math.ceil(x+w);t=math.floor(y);b=math.ceil(y+h)
        for j in range(81):
            if l<j or t<j or not (a[t-j:b+j,l-j:r+j]==255).all():return j-1
        return 80
    for group in ('Buildings','Props'):
        margins=[]
        for o in groups[group]:
            if o.get('name','').startswith('wall-') and group=='Buildings':continue
            x,y,w,h=[float(o.get(k)) for k in ('x','y','width','height')]
            margins.append(margin(x,y-h,w,h))
            assert margins[-1]>=12,(group,o.get('id'),margins[-1])
        print(group,len(margins),'minimum opaque clearance',min(margins),flush=True)
    hq=[margin(o['x']/2.5-97.2,o['y']/2.5-97.2,194.4,194.4) for o in doc['bases']]
    assert min(hq)>=20,hq
    walls=[margin(o['x']/2.5+140.8*(1 if o['owner']==0 else -1)-20,o['y']/2.5+68*f-30,40,60) for o in doc['bases'] for f in (-1,1)]
    assert min(walls)>=14,walls
    print('HQ margins',hq,'wall margins',walls,flush=True)
    render(tmp/'base.png','--hide-layer','Buildings')
    plane=np.asarray(Image.open(tmp/'base.png').convert('RGBA'))
    assert plane.shape==(H*32,W*32,4) and plane[:,:,3].min()==255
    terrain=np.pad(plane[:,:,:3],((2,2),(2,2),(0,0)),mode='edge')
    render(tmp/'all.png')
    whole=Image.open(tmp/'all.png').convert('RGB')
    w=np.asarray(whole)
    r=np.asarray(Image.open(A/(ID+'_roads.png')).convert('RGB'))[288:352,256:384]
    expected=empty()
    for name,x,y,n in BRIDGES:
        expected[y:y+2,x:x+n]=1
        assert np.array_equal(w[32*y:32*(y+2),32*x:32*(x+n)],np.tile(r,(1,4,1))[:,:n*32]),name
        assert np.ptp(z[y:y+2,x:x+n])==0
    assert np.array_equal(expected,layers['Deck']>0)
    print('PASS',expected.sum(),'deck cells, no obstructions on deck artwork',flush=True)
    whole.resize((1600,1000),Image.Resampling.LANCZOS).save(preview/'overview.png')
    whole.resize((1280,800),Image.Resampling.LANCZOS).save(dest/'preview.png')
    doc['preview']=prefix+'preview.png'
    for y in range(0,H*32,1024):
        for x in range(0,W*32,1024):
            right=min(W*32,x+1024);bottom=min(H*32,y+1024)
            name=f'terrain-{x//1024}-{y//1024}.webp'
            page=terrain[y:bottom+4,x:right+4]
            Image.fromarray(page).save(dest/name,lossless=True,method=3)
            assert np.array_equal(np.asarray(Image.open(dest/name)),page),name
            doc['terrainChunks'].append(dict(file=prefix+name,x=x*2.5,y=y*2.5,width=(right-x)*2.5,height=(bottom-y)*2.5,padding=2))
(db/(ID+'.json')).write_text(json.dumps(doc,ensure_ascii=False,separators=(',',':')),encoding='utf8')
data=dict(grids={k:v.ravel().tolist() for k,v in layers.items()},sheets=[],objects=[],city=doc,elev=z.ravel().tolist())
for name,(gid,ts) in sets.items():
    img=ts.find('image')
    if img is not None and name not in ('water','shore'):
        data['sheets'].append([gid,int(ts.get('columns')),int(ts.get('tilecount')),img.get('source')])
for o in groups['Props']:
    gid,ts=sets['props']
    tile=ts.find(f"./tile[@id='{int(o.get('gid'))-gid}']")
    data['objects'].append([tile.find('image').get('source')]+[float(o.get(k)) for k in ['x','y','width','height']])
(preview/'tiles.js').write_text('const sector='+json.dumps(data,separators=(',',':'),ensure_ascii=False)+';',encoding='utf8')
print('PASS',len(ids),'buildings',len(ridge.modules()),'gates',len(groups['Cliffs']),'rock rectangles',len(groups['Props']),'props. Surface cells',np.unique(z,return_counts=True))

print('PASS',len(doc['terrainChunks']),'lossless chunks verified')
