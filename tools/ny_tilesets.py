"""Publish the portable Tiled library from the original NY sources, without changing GIDs."""
import argparse
import csv
import io
from pathlib import Path
import xml.etree.ElementTree as ET

MAPS = Path(__file__).resolve().parents[1] / 'maps'
SCENE = 'PVP_NY_1'
SOURCE = MAPS / SCENE
PACK = SOURCE / 'tilesets'
PREFIX = SCENE + '_'
SHEETS = {'city': 'terrain', 'roads': 'roads', 'canal': 'canal',
          'structures': 'structures', 'waterfront': 'waterfront'}


# Layered sheets use the new ports. The legacy canal keeps its old local IDs.
def layers(files):
    from tilemap_layout import LAYOUTS, tileset
    rows = []
    for kind in ('water', 'shore', 'deck', 'bridges'):
        name = PREFIX + kind
        if kind == 'deck':
            cols, side, labels = 2, 4, ['横桥面', '纵桥面']
            root = ET.Element('tileset', version='1.10', name=name, tilewidth='32',
                              tileheight='32', tilecount='32', columns='8')
            ET.SubElement(root, 'image', source=name+'.png', width='256', height='128')
        else:
            cols, side, labels = LAYOUTS[kind]
            root = tileset(name, kind)
        for i, label in enumerate(labels):
            rows.append([name+'.tsx', label, i%cols*side, i//cols*side, side, side, '',
                         'Deck 覆盖通行' if kind == 'deck' else kind])
        ET.indent(root)
        files[name+'.tsx'] = ET.tostring(root, encoding='utf-8', xml_declaration=True) + b'\n'
        files[name+'.png'] = (SOURCE/'layers'/(name+'.png')).read_bytes()
    return rows


def crossing(files):
    """Playable-layer convention in a small, portable Tiled brush study."""
    width, height = 24, 16
    doc = ET.Element('map', version='1.10', orientation='orthogonal', renderorder='right-down',
                     width=str(width), height=str(height), tilewidth='32', tileheight='32', infinite='0')
    first = 1
    sheets = {}
    for role in ('terrain','water','shore','roads','deck','bridges'):
        file = PREFIX + role + '.tsx'
        ts = ET.fromstring(files[file])
        ET.SubElement(doc,'tileset', firstgid=str(first), source=file)
        sheets[role] = (first, int(ts.get('columns')))
        first += int(ts.get('tilecount'))
    cells = {name:[0]*(width*height) for name in ('Ground','Water','Roads','Shore','Deck','Bridges')}

    def stamp(layer, sheet, x, y, left, top, side=4):
        gid, cols = sheets[sheet]
        for j in range(side):
            for i in range(side):
                # The wet mask uses occupied cells, including fully transparent ones.
                if layer == 'Deck' and j not in (1,2):
                    continue
                cells[layer][(y+j)*width+x+i] = gid+(top+j)*cols+left+i

    cells['Ground'] = [1]*(width*height)
    for y in range(0,height,4):
        for x in (8,12):
            stamp('Water','water',x,y,4*((x+y)//4%3),0)
    for y in range(height):
        if y not in (7,8):
            stamp('Shore','shore',7,y,1,0,1)
            stamp('Shore','shore',16,y,3,0,1)
    for x in range(0,width,4):
        if x in (0,4,16,20):
            stamp('Roads','roads',x,6,0,0)
        if 4<=x<=16:
            stamp('Deck','deck',x,6,0,0)
    for x in (6,10,14):
        stamp('Bridges','bridges',x,6,0 if x==6 else 8 if x==14 else 4,0)
    for i,(name,data) in enumerate(cells.items(),1):
        node=ET.SubElement(doc,'layer',id=str(i),name=name,width=str(width),height=str(height))
        ET.SubElement(node,'data',encoding='csv').text='\n'+',\n'.join(
            ','.join(map(str,data[n:n+width])) for n in range(0,len(data),width))+'\n'
    ET.indent(doc)
    return ET.tostring(doc,encoding='utf-8',xml_declaration=True)+b'\n'


def contents():
    # This is a build product for Tiled, not a second Godot import of the same art.
    files = {}
    for legacy, role in SHEETS.items():
        name = PREFIX + role
        ts = ET.parse(SOURCE / (legacy + '.tsx'))
        root = ts.getroot()
        root.set('name', name)
        if role == 'structures':
            for tile in root.findall('tile'):
                image = tile.find('image')
                original = (SOURCE / image.get('source')).resolve()
                image.set('source', PREFIX + original.name)
                files[PREFIX + original.name] = original.read_bytes()
                if original.name != 'ruin.png':
                    ruin = original.with_name(original.stem + '-ruin.png')
                    files[PREFIX + ruin.name] = ruin.read_bytes()
        else:
            image = root.find('image')
            files[name + '.png'] = (SOURCE / image.get('source')).read_bytes()
            image.set('source', name + '.png')
        ET.indent(ts)
        files[name + '.tsx'] = ET.tostring(root, encoding='utf-8', xml_declaration=True) + b'\n'

    # Keep the coordinates available when copying just the tilesets directory.
    with (MAPS / 'templates/stamps.tsv').open(encoding='utf-8-sig') as f:
        rows = csv.reader(f, delimiter='\t')
        index = io.StringIO()
        writer = csv.writer(index, delimiter='\t', lineterminator='\n')
        writer.writerow(['图集', *next(rows)[1:]])
        for path, *fields in rows:
            if path.startswith(SCENE + '/'):
                sheet = Path(path).name
                if sheet not in files:
                    raise ValueError(f'Unknown stamp sheet: {path}')
                writer.writerow([sheet, *fields])
        writer.writerows(layers(files))
    files[PREFIX + 'crossing.tmx'] = crossing(files)
    files[PREFIX + 'stamps.tsv'] = index.getvalue().encode('utf-8-sig')
    return files


def publish(write=False):
    files = contents()
    if write:
        PACK.mkdir(exist_ok=True)
    for name, expected in files.items():
        target = PACK / name
        if target.exists():
            actual = target.read_bytes()
            if name.endswith(('.tsx', '.tsv', '.tmx')):
                actual = actual.replace(b'\r\n', b'\n')
            if actual == expected:
                continue
        if not write:
            raise ValueError(f'Missing or stale {target}. Run python tools/ny_tilesets.py --write')
        target.write_bytes(expected)
    refs = ET.parse(SOURCE / (SCENE + '.tmx')).findall('tileset')
    expected = {f'tilesets/{PREFIX}{role}.tsx': gid
                for role, gid in zip(SHEETS.values(), [1, 57, 313, 697, 717], strict=True)}
    if len(refs) != len(expected) or {r.get('source'): int(r.get('firstgid')) for r in refs} != expected:
        raise ValueError('NY library changed: check source names and firstgid values')
    print(f'{SCENE}: {len(files)} portable files verified')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write', action='store_true', help='refresh generated files under maps/PVP_NY_1/tilesets')
    publish(parser.parse_args().write)
