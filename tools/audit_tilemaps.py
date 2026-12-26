"""Check Project War maps with the Python 3.10+ standard library. No game writes."""
import argparse
import base64
import collections
import gzip
import json
import struct
import sys
import xml.etree.ElementTree as ET
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAPS = ROOT / 'maps'
DATA = ROOT / 'data/maps'
ASSETS = ROOT / 'assets'
MASK = 0x0fffffff


def read(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def png_size(path):
    with path.open('rb') as f:
        header = f.read(24)
    if header[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError(f'not a PNG: {path}')
    return struct.unpack('>II', header[16:])


def check(condition, reason):
    if not condition:
        raise ValueError(reason)


def decode(layer):
    data = layer.find('data')
    if data.get('encoding') == 'csv':
        return [int(n) for n in data.text.strip().rstrip(',').split(',')]
    if data.get('encoding') == 'base64':
        raw = base64.b64decode(data.text)
        unpack = {'zlib': zlib.decompress, 'gzip': gzip.decompress, None: lambda s: s}
        raw = unpack[data.get('compression')](raw)
        return [v for v, in struct.iter_unpack('<I', raw)]
    return [int(tile.get('gid', 0)) for tile in data.findall('tile')]


def pair(path):
    ruin = path.with_name(path.stem + '-ruin.png')
    check(png_size(path) == png_size(ruin), f'ruin size: {path}')
    check(path.read_bytes() != ruin.read_bytes(), f'unchanged ruin: {path}')
    return ruin


def tilesets(path, source):
    gids, water, structures = set(), set(), {}
    for ref in source.findall('tileset'):
        first = int(ref.get('firstgid'))
        file = path.parent / ref.get('source') if 'source' in ref.attrib else path
        ts = ET.parse(file).getroot() if file != path else ref
        for img in ts.iter('image'):
            texture = file.parent / img.get('source')
            size = png_size(texture)
            check(size == (int(img.get('width')), int(img.get('height'))), f'image size: {texture}')
        if ts.find('image') is not None:
            count, cols = int(ts.get('tilecount')), int(ts.get('columns'))
            pad, gap = int(ts.get('margin', 0)), int(ts.get('spacing', 0))
            capacity = [(d-2*pad+gap)//(int(ts.get(a))+gap) for d, a in zip(size, ('tilewidth','tileheight'))]
            check(cols == capacity[0] and count <= cols*capacity[1], f'atlas size: {file}')
            ids = set(range(first, first+count))
        else:
            ids = {first+int(t.get('id')) for t in ts.findall('tile')}
        check(not gids & ids, f'overlapping GIDs: {file}')
        gids.update(ids)
        for t in ts.findall('tile'):
            gid = first + int(t.get('id'))
            if t.get('class', t.get('type')) == 'Water':
                water.add(gid)
            if file.name.lower() == 'structures.tsx' or file.name.endswith('_structures.tsx'):
                image = (file.parent / t.find('image').get('source')).resolve()
                prefix = file.stem[:-len('structures')]
                if prefix:
                    check(image.name.startswith(prefix), f'wrong scene prefix: {image}')
                # The library also contains a standalone ruin, never a live building.
                if image.name != prefix + 'ruin.png':
                    ruin = pair(image)
                    if file.resolve() == MAPS / 'PVP_NY_1/tilesets/PVP_NY_1_structures.tsx':
                        asset = ASSETS / 'maps/PVP_NY_1' / image.name.removeprefix(prefix)
                        check(image.read_bytes() == asset.read_bytes() and
                              ruin.read_bytes() == pair(asset).read_bytes(), f'stale NY pair: {image}')
                        image = asset
                    structures[gid] = image
        for wang in ts.findall('wangsets/wangset'):
            if wang.get('type') == 'corner' and len(wang.findall('wangcolor')) == 2:
                combinations = collections.Counter()
                for tile in wang.findall('wangtile'):
                    corners = tuple(map(int, tile.get('wangid').split(',')[1::2]))
                    check(len(corners) == 4 and set(corners) <= {1, 2}, f'invalid corners: {file}')
                    combinations[corners] += 1
                check(len(combinations) == 16, f'incomplete corner set: {file}')
    return gids, water, structures


def tiled(path, m=None):
    path = path.resolve()
    source = ET.parse(path).getroot()
    w, h = int(source.get('width')), int(source.get('height'))
    check(source.get('orientation') == 'orthogonal' and source.get('infinite','0') == '0', 'grid type')
    gids, water, structures = tilesets(path, source)
    layers = {}
    for layer in source.findall('layer'):
        name = layer.get('name')
        check(name not in layers, f'duplicate layer {name}')
        check((int(layer.get('width')),int(layer.get('height'))) == (w,h), f'layer extent {name}')
        check(not any(float(layer.get(k,0)) for k in ('x','y','offsetx','offsety')), f'offset {name}')
        values = decode(layer)
        check(len(values) == w*h, f'cell count {name}')
        unknown = {n & MASK for n in values} - gids - {0}
        check(not unknown, f'unknown tiles {name}: {sorted(unknown)[:5]}')
        layers[name] = values
    for obj in source.iter('object'):
        check(not obj.get("gid") or int(obj.get("gid")) & MASK in gids, f'unknown object tile {obj.get("id")}')
    if path.parent == MAPS/'UC_09':
        # Legacy harbour stamps replace the base across their whole rectangular footprint.
        check(all(any(stack) for stack in zip(*layers.values())), 'empty UC09 cells')
    elif path.parent == MAPS/'HK_CITY':
        check(list(layers)==['Terrain','Roads'] and all(layers['Terrain']), 'Hong Kong base and road layers')
    elif 'Ground' in layers:
        check(all(layers['Ground']), 'holes in Ground')
    elif 'Deep space' in layers:
        check(all(layers['Deep space']), 'holes in Deep space')
    else:
        raise ValueError('missing ground layer')
    if 'Water' in layers:
        for name in ('Ground 2', 'Deck', 'Bridges'):
            if name in layers:
                check(list(layers).index(name) > list(layers).index('Water'), f'layer order {name}')
    if structures:
        for obj in source.findall("./objectgroup[@name='Buildings']/object"):
            check(int(obj.get('gid',0)) in structures and float(obj.get('rotation',0)) == 0,
                  f'invalid building tile or rotation at object {obj.get("id")}')
    title = source.find("./properties/property[@name='name']")
    if title is not None and title.get('value','').strip().startswith('[M]'):
        if source.find("./objectgroup[@name='West HQ']") is not None or source.find("./objectgroup[@name='East HQ']") is not None:
            check(all(len(source.findall(f"./objectgroup[@name='{side}']/object"))==2 for side in ('West HQ','East HQ')), '[M] each side requires two bases')
    if not m:
        return layers
    mid = m['id']
    scale = 5 if mid == 'ORBITAL_FRONT_3BASE' else 2.5
    check((w*int(source.get('tilewidth'))*scale, h*int(source.get('tileheight'))*scale)
          == (m['width'], m['height']), 'world scale')
    groups = {g.get('name'): g.findall('object') for g in source.findall('objectgroup')}
    if mid == 'ORBITAL_FRONT_3BASE':
        check(len(groups['Orbit']) == len(m['sprites']), 'orbit object count')
        check(len(groups['Bases']) == len(m['bases']), 'ship count')
        check(len(groups['Points']) == len(m['points']), 'point count')
        return layers
    check(len(groups['West HQ'])+len(groups['East HQ']) == len(m['bases']), 'HQ count')
    check(len(groups['Objectives']) == len(m['points']), 'point count')
    buildings = {s['buildingId']: s for s in m['sprites'] if s.get('buildingId')}
    check(len(groups['Buildings']) == len(buildings), 'building count')
    if mid=='PVP_FOREST_PASS':
        check(len(groups["Portals"])+len(groups["BackPortals"])==6, "mountain portals")
        check(len(groups["BridgeCenters"])==10, "forest bridge count")
        check(sum(k.startswith("wall-") for k in buildings)==24, "forest wall count")
        for i,gid in enumerate(layers["Water"]):
            check((gid in water and not layers["Deck"][i]) == (m["waterTileMask"][i]=="1"), "stale forest water")
    if mid not in ('PVP_NY_1','PVP_RIVER_DAY'):
        return layers
    river = mid == 'PVP_RIVER_DAY'
    for obj in groups['Buildings']:
        key = ('river-' if river else 'ny-') + obj.get('id')
        sprite = buildings[key]
        check(float(obj.get('rotation',0)) == 0 and structures[int(obj.get('gid'))] ==
              ASSETS / sprite['file'], f'building tile {key}')
        x, y, bw, bh = [float(obj.get(k)) for k in ('x','y','width','height')]
        for k, val in zip(('x','y','width','height'),(x+bw/2, y-bh/2, bw, bh)):
            check(abs(sprite[k]-val*scale) < 0.01, f'building {key} {k}')
    dry = ['Ground 2','Deck'] if river else ['Bridges']
    for i, gid in enumerate(layers['Water']):
        wet = bool(gid) if river else gid & MASK in water
        wet = wet and not any(layers[k][i] for k in dry)
        check(wet == (m['waterTileMask'][i] == '1'), f'water mismatch ({i%w},{i//w})')
    return layers


def runtime(m, legacy):
    mid = m['id']
    width, height = m['width'], m['height']
    w, h = m['columns'], m['rows']
    check((w*m['tileWidth'], h*m['tileHeight']) == (width, height), 'grid extent')
    for k in ('waterTileMask', 'forestTileMask', 'mountainTileMask'):
        if k in m:
            check(len(m[k]) == w*h and set(m[k]) <= {'0','1'}, k)
    for k in ('points','bases','obstacles'):
        check(len({obj['id'] for obj in m[k]}) == len(m[k]), f'duplicate id {k}')
    for obj in m['points']+m['bases']+m['spawns']:
        check(0 <= obj['x'] < width and 0 <= obj['y'] < height, 'objective outside map')
    check({s['owner'] for s in m['bases']} == {0,1}, 'base ownership')
    if m.get("name","").startswith("[M]"):
        check(collections.Counter(b["owner"] for b in m["bases"]) == {0:2,1:2},
              "[M] maps require two bases on each side")
        anchors = {(b['owner'],b['id'],b['x'],b['y']) for b in m['bases']}
        check({b['owner'] for b in m['spawns']} == {0,1} and all(
            (s['owner'],s['id'],s['x'],s['y']) in anchors for s in m['spawns']), 'stale spawn')
    chunks = m['terrainChunks']
    for item in chunks + m['sprites']:
        check((ASSETS / item['file']).is_file(), f'missing {item["file"]}')
        if item.get('destroyedFile'):
            check((ASSETS / item['destroyedFile']).is_file(), f'missing {item["destroyedFile"]}')
    if not m.get('training'):
        # Each horizontal slab must be covered exactly once, including cropped edge pages.
        edges = {0,height}
        for c in chunks:
            edges.update([c['y'], c['y']+c['height']])
        check(min(edges)==0 and max(edges)==height, 'chunk y range')
        for y in sorted(edges)[:-1]:
            x = 0
            for c in sorted(chunks, key=lambda c:c['x']):
                if c['y'] <= y < c['y']+c['height']:
                    check(c['x']==x, f'gap/overlap ({x},{y})')
                    x += c['width']
            check(x == width, f'chunk row {y}')
    instances = [s for s in m['sprites'] if s.get('buildingId')]
    ids = {s['buildingId'] for s in instances}
    check(len(ids) == len(instances) and ids <= {o['id'] for o in m['obstacles']}, 'building IDs')
    styles = {s['file'] for s in instances}
    if mid not in ('ODESSA_01','ORBITAL_FRONT_3BASE'):
        for style in styles:
            ruin = pair(ASSETS/style)
            check(all(ASSETS/s['destroyedFile']==ruin for s in instances if s['file']==style), style)
    path = MAPS/mid/(mid+'.tmx')
    if m.get('cityStyle')=='hongkong':
        path = MAPS/'HK_CITY'/'HK_CITY.tmx'
        layers = tiled(path)
        check(layers == {l['name']:l['tiles'] for l in m['layers']}, 'stale HK tiles')
        check((w,h,m['tileWidth'],m['tileHeight']) == (240,150,40,40), 'HK scale')
        source = 'TMX HK'
        xml = ET.parse(path)
        bases = {o.get("name"):(float(o.get("x"))*4,float(o.get("y"))*4) for o in
                 xml.findall("./objectgroup[@name='Gameplay']/object") if o.get("name","").startswith("base-")}
        check(bases=={b["id"]:(b["x"],b["y"]) for b in m["bases"]}, "stale HK bases")
        objects = xml.findall("./objectgroup[@name='Decorations']/object")
        props = [(o.get('name'),float(o.get('x'))*4,float(o.get('y'))*4) for o in objects]
        check(props == [(o['kind'],o['x'],o['y']) for o in m['decorations'] if not o.get('season')], 'stale HK fixtures')
        for o in m['decorations']:
            if o['kind']=='fir':
                check(all(abs(s['x']-o['x'])>s['width']/2+50 or abs(s['y']-o['y'])>s['height']/2+70 for s in m['sprites']), 'obstructed tree')
        if mid=='HK_XMAS':
            check(m['holiday']=='christmas' and m['holiday'] in m['holidays'] and
                  (m['weather'],m['timeMode'],m['timeOfDay'])==('snow','fixed','night'), 'Christmas environment')
        elif mid=='HK_NEWYEAR':
            check(m['holiday']=='newyear' and m['holiday'] in m['holidays'] and
                  (m['weather'],m['timeMode'],m['timeOfDay'])==('clear','fixed','night'), 'New Year environment')
            check(not any(o['kind']=='fir' for o in m['decorations']), 'unexpected Christmas tree')
        else:
            check(not m.get('holiday') and m==read(DATA.parent/'new_city.json'), 'regular city or fallback')
    elif path.exists():
        tiled(path, m)
        source = 'TMX'
    elif m.get('training'):
        source = 'procedural'
    else:
        source = 'import'
        for l in m['layers']:
            check(len(l['tiles']) == w*h, f'import layer {l["name"]}')
        if legacy:
            xml = ET.parse(legacy/m['source']).getroot()
            check((int(xml.get('width')),int(xml.get('height'))) == (w,h), 'legacy grid')
            imported = {l['name']:l['tiles'] for l in m['layers']}
            for layer in xml.findall('layer'):
                raw = decode(layer)
                check(len(raw) == w*h, 'legacy cells')
                if layer.get('name') == 'Ground':
                    check(raw == imported['Ground'], 'legacy Ground mismatch')
                elif layer.get('name') == 'Items':
                    # Importers extract some markers and trees from the tile layer.
                    items = imported['Items']
                    removed = sum(a != b for a,b in zip(raw,items))
                    print(f'{mid} Items changed on import: {removed} cells')
            source += f' TMX {xml.get("tilewidth")}px'
    print(f'{mid:22} {source:16} {w}x{h}  chunks={len(chunks)}  HQ={len(m["bases"])} '
          f'points={len(m["points"])}  destructibles={len(instances)}  styles={len(styles)}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--legacy', type=Path, help='optional source directory of original imported TMX files')
    parser.add_argument('--tmx', type=Path, help='validate a new project TMX only, before baking')
    args = parser.parse_args()
    if args.tmx:
        layers = tiled(args.tmx)
        print(args.tmx, 'OK', ', '.join(layers))
        return 0
    entries = read(DATA/'catalog.json')
    failures = 0
    check(len(set(e['id'] for e in entries))==len(entries), 'duplicate catalog IDs')
    for row in entries + [{'id':'TRAINING'}]:
        try:
            m = read(DATA/(row['id']+'.json'))
            for key, value in row.items():
                check(m.get(key, 'ground' if key == 'environment' else None)==value, f'catalog {key}')
            runtime(m, args.legacy)
        except (OSError, ValueError, KeyError, IndexError, ET.ParseError) as exc:
            failures += 1
            print('FAIL', row['id'], exc)
    day, night = [tiled(MAPS/'UC_09'/f'UC09_{time}.tmx') for time in ['Day','Night']]
    check(day == night, 'UC09 day/night tile layout mismatch')
    for name in ('city','peninsula'):
        tiled(MAPS/'templates'/(name+'.tmx'))
    print(f'UC09 day/night layout and Tiled examples OK. Failures: {failures}')
    return int(bool(failures))


if __name__ == '__main__':
    sys.exit(main())

