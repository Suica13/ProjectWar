"""Bake PVP_FOREST_PASS in the repo root. Pass the path to Tiled tmxrasterizer."""
from collections import deque
from itertools import groupby
from pathlib import Path
import json, shutil, subprocess, sys, tempfile, xml.etree.ElementTree as ET
from PIL import Image

ID = 'PVP_FOREST_PASS'
tmx = Path('maps') / ID / (ID + '.tmx')
out = Path('assets/maps') / ID
target = Path('data/maps')
renderer = sys.argv[1] if len(sys.argv) > 1 else 'tmxrasterizer'
doc = ET.parse(tmx).getroot()
w, h = int(doc.get('width')), int(doc.get('height'))
assert (w, h, doc.get('tilewidth'), doc.get('tileheight')) == (168, 96, '32', '32')
out.mkdir(parents=True, exist_ok=True)
layers = {l.get('name'):list(map(int,l.findtext('data').split(','))) for l in doc.findall('layer')}
groups = {g.get('name'):g.findall('object') for g in doc.findall('objectgroup')}
data = dict(id=ID, source=tmx.name, environment='ground', width=w*80, height=h*80,
            columns=w, rows=h, tileWidth=80, tileHeight=80, terrainChunks=[], sprites=[],
            obstacles=[], bases=[], points=[], spawns=[], headquartersReady=True, terraces=[], ramps=[])
for p in doc.findall('properties/property'):
    data[p.get('name')] = float(p.get('value')) if p.get('type')=='float' else p.get('value')
assert data['name']=='[M]森林战线'
def coords(o):
    return float(o.get('x'))*2.5, float(o.get('y'))*2.5
for team, label in enumerate(('West HQ','East HQ')):
    bases = sorted(groups[label], key=lambda obj:obj.get('name'))
    assert len(bases)==2
    for i,o in enumerate(bases):
        name = o.get('name')
        x,y = coords(o)
        b = dict(id='base-'+name, name=name, number=i+1, owner=team, x=x, y=y, angle=0)
        data['bases'].append(b)
        if not i:
            data['spawns'].append(b.copy())
for o in groups['Objectives']:
    x,y = coords(o)
    n = o.get('name')
    data['points'].append(dict(id='point-'+n,name=n,number=int(n),x=x,y=y,radius=180))
assert [p['number'] for p in data['points']]==list(range(1,8))

# Only the scenery goes in terrain pages. Each live object and ruin remains independent.
templates = {}
water = set()
for ref in doc.findall('tileset'):
    start = int(ref.get('firstgid'))
    ts = tmx.parent/ref.get('source')
    tileset = ET.parse(ts).getroot()
    for tile in tileset.findall('tile'):
        gid = start+int(tile.get('id'))
        if tile.get('type')=='Water':
            water.add(gid)
        if tile.get('type')=='Building':
            templates[gid] = (ts.parent,tile)
for ob in groups['Buildings']:
    folder,tile = templates[int(ob.get('gid'))]
    props = {p.get('name'):p.get('value') for p in tile.findall('properties/property')}
    img = tile.find('image')
    source,ruin = img.get('source'),props['destroyedFile']
    assert ruin==source[:-4]+'-ruin.png'
    for name in (source,ruin):
        shutil.copyfile(folder/name,out/name)
    x,y = coords(ob)
    a,b = float(ob.get('width')),float(ob.get('height'))
    assert (a,b)==(int(img.get('width')),int(img.get('height')))
    assert float(ob.get('rotation',0))==0
    key = ob.get('name') or 'structure-'+ob.get('id')
    prefix = 'maps/'+ID+'/'
    data['sprites'].append(dict(file=prefix+source, destroyedFile=prefix+ruin, buildingId=key,
        x=x+1.25*a, y=y-1.25*b, width=a*2.5, height=b*2.5, shadowLength=float(props['shadowLength'])))
    hit = tile.find('objectgroup/object')
    u,v,bw,bh = [float(hit.get(k)) for k in ('x','y','width','height')]
    data['obstacles'].append(dict(id=key,x=x+(u+bw/2)*2.5,y=y+(v+bh/2-b)*2.5,
                                  width=bw*2.5,height=bh*2.5,hp=int(props['hp'])))
assert sum(o['id'].startswith('wall-') for o in data['obstacles'])==24

def render(folder, label, *args):
    file = folder/(label+'.png')
    subprocess.run([renderer,'--no-smoothing',*args,str(tmx),str(file)],check=True)
    with Image.open(file) as image:
        assert image.size==(w*32,h*32)
        return image.convert('RGBA')

# A partial bank counts as water when its tile centre is submerged.
wet = ''.join('1' if gid in water and not layers['Deck'][i] else '0'
              for i,gid in enumerate(layers['Water']))
assert '1' in wet and '0' in wet
data['waterTileMask'] = wet
# Derive ground height from Tiled corner brushes, independently of tree or tunnel art.
starts = {Path(t.get('source')).stem:int(t.get('firstgid')) for t in doc.findall('tileset')}
slope = starts[ID+'_slopes']
yards = starts[ID+'_yards']
for point in data['points']:
    number = point['number']
    x, y = int(point['x']//80), int(point['y']//80)
    assert (x*80, y*80) == (point['x'], point['y']), f'Off-grid objective {number}'
    layer = layers['ControlApron' if number == 4 else 'Aprons']
    size, stamp = (8, 440) if number in (1,2,6,7) else (4, 448)
    for dy in range(size):
        for dx in range(size):
            i = (y-size//2+dy)*w + x-size//2+dx
            assert layer[i] == yards+stamp+dy*20+dx, f'Objective {number} is not centred on its apron'

def corner_mask(name, base):
    masks = []
    for i, gid in enumerate(layers[name]):
        assert not gid or base <= gid < base+64, f'Wrong slope brush at {name} {i%w},{i//w}'
        m = (gid-base)%16 if gid else 0
        if i%w:
            left = masks[i-1]
            assert (left&2)>>1 == m&1 and (left&4)<<1 == m&8, f'Open {name} west edge at {i%w},{i//w}'
        if i >= w:
            above = masks[i-w]
            assert (above&8)>>3 == m&1 and (above&4)>>1 == m&2, f'Open {name} north edge at {i%w},{i//w}'
        masks.append(m)
    return masks

lower = corner_mask('Hills', slope)
upper = corner_mask('Summits', slope+64)
elev = []
for i, (lo, hi) in enumerate(zip(lower, upper)):
    assert not hi or lo == 15, f'Unsupported summit at {i%w},{i//w}'
    assert not lo or not any(layers[k][i] for k in ('Aprons','Water','Shore','Deck','Bridges','ControlApron')), i
    # At least half of the tile must be inside the contour. Opposite corners leave a saddle.
    inside = (3,6,7,9,11,12,13,14,15)
    z = 20 if hi in inside else 10 if lo in inside else 0
    for j in (i-w-1, i-w, i-w+1, i-1):
        if 0 <= j < i and abs(i%w-j%w) <= 1:
            assert abs(z-elev[j]) <= 10, f'Missing intermediate step at {i%w},{i//w}'
    elev.append(z)
mount = data['mountainTileMask'] = ''.join('1' if z else '0' for z in elev)
for y in range(h):
    x = 0
    for z, run in groupby(elev[y*w:y*w+w]):
        length = len(list(run))
        if z:
            data['terraces'].append(dict(x=x*80, y=y*80, width=length*80, height=80, z=z))
        x += length

with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)
    alpha = render(tmp,'forest','--show-layer','Forest').getchannel('A')
    cover = alpha.resize((w,h),Image.Resampling.BOX)
    bits = ''.join('1' if cover.getpixel((i%w,i//w))>=60 and wet[i]=='0'
                   and not any(layers[k][i] for k in ('Deck','Aprons','ControlApron','Roads'))
                   else '0' for i in range(w*h))
    assert '1' in bits
    data['forestTileMask'] = bits
    terrain = render(tmp,'terrain','--hide-layer','Buildings').convert('RGB')
    for y in range(0,h*32,1024):
        for x in range(0,w*32,1024):
            a,b = min(w*32,x+1024),min(h*32,y+1024)
            page = terrain.crop((x-2,y-2,a+2,b+2))
            name = f'terrain-{x//1024}-{y//1024}.webp'
            page.save(out/name,lossless=True,method=3)
            data['terrainChunks'].append(dict(file=prefix+name,x=x*2.5,y=y*2.5,width=(a-x)*2.5,height=(b-y)*2.5,padding=2))
    render(tmp,'overview').resize((1344,768),Image.Resampling.LANCZOS).save(out/'preview.png')
    data['preview']=prefix+'preview.png'

def idx(x,y):
    return int(y//80)*w+int(x//80)
bridges = groups['BridgeCenters']
assert len(bridges)==10
for ob in bridges:
    i=idx(*coords(ob))
    assert layers['Deck'][i] and layers['Water'][i] and wet[i]=='0'
goals = {o['id']:idx(o['x'],o['y']) for o in data['bases']+data['points']}
for ob in bridges:
    goals['bridge-'+ob.get('name')]=idx(*coords(ob))
walk = {i for i in range(w*h) if wet[i]==mount[i]=='0'}
for o in data['obstacles']:
    for y in range(int((o['y']-o['height']/2)//80),int((o['y']+o['height']/2)//80)+1):
        for x in range(int((o['x']-o['width']/2)//80),int((o['x']+o['width']/2)//80)+1):
            if 0<=x<w and 0<=y<h:
                walk.discard(y*w+x)
start = next(iter(goals.values()))
assert start in walk
q,seen = deque([start]),{start}
while q:
    i=q.popleft()
    for j in (i+1,i-1,i+w,i-w):
        if j in walk and j not in seen and abs(i%w-j%w)<=1:
            seen.add(j)
            q.append(j)
fail=[label for label,i in goals.items() if i not in seen]
assert not fail,fail
(target/(ID+'.json')).write_text(json.dumps(data,ensure_ascii=False,separators=(',',':')),encoding='utf8')
index = target/'catalog.json'
catalog = json.loads(index.read_text(encoding='utf-8-sig'))
row = {key:data[key] for key in ('id','name','environment','width','height')}
row['wip'] = True
catalog = [item for item in catalog if item['id']!=ID]+[row]
index.write_text(json.dumps(catalog,ensure_ascii=False,separators=(',',':')),encoding='utf8')
print(ID,'dry goals',len(goals),'HQ',len(data['bases']),'structures',len(data['sprites']),'chunks',len(data['terrainChunks']))

