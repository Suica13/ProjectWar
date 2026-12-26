"""Extract the embedded HK tiles verbatim. Build the playable Hong Kong variants.
Native tile size is 10 pixels (40 world units), not the editor's 32 pixels.
"""
import argparse, base64, collections, gzip, json, struct
from pathlib import Path
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT/'maps/HK_CITY'
MAPS = ROOT/'data/maps'
SHEET = 'HK_CITY_legacy.png'
# Tile pairs, top first. Reconstruct the unoccupied pavement/median underneath.
LIGHTS = {
    50: ('twin', 40,60), 51: ('twin',65,65),
    87: ('street',141,161), 126: ('street',140,140), 127: ('street',80,121),
    363: ('signal_n',141,161), 365: ('signal_s',80,121),
    367: ('signal_e',142,142), 368: ('signal_w',140,140),
}
ROAD = {0,1,5,6,25,40,60,80}
PROPS = ('x','y','width','height','angle','buildingId','file','id','name','owner','number','radius','hp')

def props(parent, data):
    node=ET.SubElement(parent,'properties')
    for k,v in data.items(): ET.SubElement(node,'property',name=k,value=str(v))

def extract(path):
    if (SRC/'HK_CITY.tmx').exists():
        raise ValueError('Source already converted. Run without --extract to rebuild the maps.')
    src=ET.parse(path)
    ground=src.find(".//layer[@name='Ground']")
    assert (ground.get("width"),ground.get("height"))==("240","150")
    gids=list(struct.unpack('<36000I',gzip.decompress(base64.b64decode(ground.findtext("data")))))
    old=json.loads((MAPS/'NEWCITY_01.json').read_text(encoding='utf-8-sig'))
    assert gids==old['layers'][0]['tiles'], "The source is not the original NewCity 3v3 layout"
    sheet=src.find(".//tileset[@name='tile_3']")
    assert int(sheet.get('firstgid'))==139
    SRC.mkdir(exist_ok=True)
    (SRC/'.gdignore').touch()
    (SRC/SHEET).write_bytes(base64.b64decode(sheet.find("properties/property[@name='embedded_png']").get('value')))
    ids=[n-139 for n in gids]
    assert min(ids)>=0 and max(ids)<400
    fixtures=[]
    for i,k in enumerate(ids):
        if k not in LIGHTS:continue
        assert ids[i+240]==k+20
        kind,ids[i],ids[i+240]=LIGHTS[k]
        fixtures.append(dict(kind=kind,x=(i%240)*40+20,y=(i//240)*40+40))
    assert len(fixtures)==459
    root=ET.Element('map',version='1.10',orientation='orthogonal',renderorder='right-down',
                    width='240',height='150',tilewidth='10',tileheight='10',infinite='0')
    ts=ET.SubElement(root,'tileset',firstgid='1',name='HK_CITY_legacy',tilewidth='10',tileheight='10',tilecount='400',columns='20')
    ET.SubElement(ts,'image',source=SHEET,width='200',height='200')
    for name,values in [('Terrain',[142 if k in ROAD else k+1 for k in ids]),
                        ('Roads',[k+1 if k in ROAD else 0 for k in ids])]:
        layer=ET.SubElement(root,'layer',name=name,width='240',height='150')
        ET.SubElement(layer,'data',encoding="csv").text=',\n'.join(','.join(map(str,values[i:i+240]))for i in range(0,len(values),240))
    uid=0
    for name,objects in [('Decorations',fixtures),('Buildings',[s for s in old['sprites'] if s.get('buildingId') or s.get('canopy')]),
                         ('Gameplay',old['bases']+old['points'])]:
        group=ET.SubElement(root,'objectgroup',name=name)
        for o in objects:
            uid+=1
            title=o.get('kind') or o.get('buildingId') or o.get('id') or o['file'].split('/')[-1]
            obj=ET.SubElement(group,'object',id=str(uid),name=title,x=str(o['x']/4),y=str(o['y']/4))
            ET.SubElement(obj,'point')
            props(obj,{k:o[k] for k in PROPS if k in o and k not in ('x','y')})
    ET.indent(root)
    ET.ElementTree(root).write(SRC/'HK_CITY.tmx',encoding='utf-8',xml_declaration=True)
    # Source gameplay metadata is kept outside the release map catalog.
    (SRC/'gameplay.json').write_text(json.dumps({k:old[k] for k in ('obstacles','bases','points','spawns','sprites')},
            ensure_ascii=False),encoding='utf8')
    print(collections.Counter(o['kind'] for o in fixtures))

def build():
    root=ET.parse(SRC/'HK_CITY.tmx')
    source=json.loads((SRC/'gameplay.json').read_text(encoding='utf8'))
    layers=[dict(name=l.get('name'),tiles=list(map(int,l.findtext('data').split(',')))) for l in root.findall('layer')]
    assert all(len(l['tiles'])==36000 and all(0<=t<=400 for t in l['tiles']) for l in layers)
    source['layers']=layers
    source['decorations']=[]
    buildings={s['buildingId']:s for s in source['sprites'] if 'buildingId' in s}
    obs={s['id']:s for s in source['obstacles']}
    markers={o.get("name") for o in root.findall("./objectgroup[@name='Gameplay']/object") if o.get("name","").startswith("base-")}
    assert markers=={b["id"] for b in source["bases"]} and len(markers)==4
    assert all(sum(b["owner"]==side for b in source["bases"])==2 for side in (0,1))
    assert all(s["id"] in markers for s in source["spawns"])
    actors={s['id']:s for s in source['points']+source['bases']}
    trees=iter([s for s in source['sprites'] if s.get('canopy')])
    for group in root.findall('objectgroup'):
        for o in group.findall('object'):
            p=dict(x=float(o.get("x"))*4,y=float(o.get("y"))*4)
            key=o.get('name')
            if group.get('name')=='Decorations':
                source['decorations'].append(dict(kind=key,**p))
            elif key in actors:
                actors[key].update(p)
                for s in source['spawns']:
                    if s['id']==key:s.update(p)
            elif key in buildings:
                buildings[key].update(p)
                obs[key].update(p)
            else:next(trees).update(p)
    source['sprites']=[s for s in source['sprites'] if s.get('buildingId') or s.get('canopy')]
    for key,o in buildings.items():
        family=int(o['file'].split('_')[-1].split('.')[0])
        # No seasonal props on garages or service sheds. Lamps are normalized roof coordinates.
        o['lighting']=[dict(u=.48,v=.9,color='ffcf81',radius=90,power=.65,mode='night')]
        if family in (1,3,4,5,7):o['holidays']=['christmas','newyear']
        o["windows"]=True
        o['shadowLength']=24
    source.update(source='HK_CITY.tmx',width=9600,height=6000,columns=240,rows=150,tileWidth=40,tileHeight=40,
        headquartersReady=True,environment='ground',cityStyle='hongkong',holidays=['christmas','newyear'],
        tilesets=[dict(firstgid=1,tileWidth=10,tileHeight=10,columns=20,file='maps/HK_CITY/'+SHEET)],
        weatherIntensity=.85,dayLengthSeconds=1200,lightAngle=-10,
        terrainChunks=[dict(file='maps/HK_CITY/HK_CITY_ground_%d_%d.png'%(x,y),x=x*4800,y=y*3000,
                        width=4800,height=3000,padding=2) for y in range(2) for x in range(2)])
    variants=[('NEWCITY_01','[M]新都市',''),('HK_XMAS','[M]新都市[圣诞夜]','christmas'),('HK_NEWYEAR','[M]新都市[新年]','newyear')]
    for id,name,season in variants:
        m=dict(source,id=id,name=name,holiday=season,weather={'christmas':'snow','newyear':'clear'}[season] if season else 'clear,fog,rain,snow',
               timeMode='fixed' if season else 'cycle',timeOfDay='night' if season else 'random')
        if season=='christmas':
            # Optional foreground set pieces on sidewalks. No collisions or capture logic.
            trees=[(1260,1860),(6940,1860),(3940,4820),(8780,4540),(4700,2860),(4940,3380)]
            m['decorations']=source['decorations']+[dict(kind='fir',x=x,y=y,season=season) for x,y in trees]
        (MAPS/(id+'.json')).write_text(json.dumps(m,ensure_ascii=False,separators=(',',':')),encoding='utf8')
    (ROOT/'data/new_city.json').write_bytes((MAPS/'NEWCITY_01.json').read_bytes())
    index=MAPS/'catalog.json'
    catalog=json.loads(index.read_text(encoding='utf-8-sig'))
    spot=next(i for i,row in enumerate(catalog) if row['id']=='NEWCITY_01')
    catalog=[row for row in catalog if row['id'] not in {v[0] for v in variants}]
    catalog[spot:spot]=[dict(id=key,name=name,environment='ground',width=9600,height=6000) for key,name,_ in variants]
    index.write_text(json.dumps(catalog,ensure_ascii=False,separators=(',',':')),encoding='utf8')
    print('HK source rebuilt,',len(buildings),'buildings',len(source['decorations']),'fixtures')

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--extract',type=Path,help='first conversion only, points to the original TMX')
    args=parser.parse_args()
    if args.extract:extract(args.extract)
    build()

