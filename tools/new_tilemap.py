"""Create a finite, editable Tiled ground map without modifying the room catalog."""
import argparse
import csv
import random
import re
import xml.etree.ElementTree as ET
from pathlib import Path

MAPS = Path(__file__).resolve().parents[1] / 'maps'
NY = MAPS / 'PVP_NY_1'
LIBRARY = NY / 'tilesets'
LAYERS = ('Ground', 'Greenbelts', 'Roads', 'Water', 'Ground 2', 'Deck', 'Bridges', 'Props')
OBJECTS = ('Buildings', 'West HQ', 'East HQ', 'Objectives')


def create(dest, width, height, sample=False, title=None):
    doc = ET.Element('map', version='1.10', orientation='orthogonal', renderorder='right-down',
                     width=str(width), height=str(height), tilewidth='32', tileheight='32', infinite='0')
    props = ET.SubElement(doc, 'properties')
    for key, kind, value in [('name', 'string', title or dest.stem), ('weather', 'string', 'clear'),
                             ('lightAngle', 'float', '-10'), ('timeMode', 'string', 'fixed'),
                             ('timeOfDay', 'string', 'day')]:
        ET.SubElement(props, 'property', name=key, type=kind, value=value)
    first = 1
    roles = ('terrain','roads','canal','structures','waterfront') if sample else (
        'terrain','roads','water','shore','deck','bridges','structures')
    for role in roles:
        name = 'PVP_NY_1_' + role
        ET.SubElement(doc, 'tileset', firstgid=str(first), source=f'../PVP_NY_1/tilesets/{name}.tsx')
        first += int(ET.parse(LIBRARY/f'{name}.tsx').getroot().get('tilecount'))
    layout = LAYERS if sample else ('Ground','Greenbelts','Water','Roads','Shore','Deck','Bridges','Props')
    cells = {name: [0]*(width*height) for name in layout}
    rng = random.Random(730021)
    cells['Ground'] = rng.choices([1,2,3,7], [4,1,1,1], k=width*height)
    if sample:
        add_stamps(cells, width)
    for i, (name, values) in enumerate(cells.items(), 1):
        layer = ET.SubElement(doc, 'layer', id=str(i), name=name, width=str(width), height=str(height))
        lines = [','.join(map(str,values[y:y+width])) for y in range(0,len(values),width)]
        ET.SubElement(layer, 'data', encoding='csv').text = '\n'+',\n'.join(lines)+'\n'
    for i, name in enumerate(OBJECTS, len(LAYERS)+1):
        group = ET.SubElement(doc, 'objectgroup', id=str(i), name=name)
        if title and title.startswith('[M]') and name in ('West HQ','East HQ'):
            east = name == 'East HQ'
            for k, letter in enumerate('XY' if east else 'AB'):
                obj = ET.SubElement(group, 'object', id=str(3+2*int(east)+k), name=letter,
                                    x=str(width*(29 if east else 3)), y=str(height*(8+16*k)))
                ET.SubElement(obj, 'point')
        if name == 'Buildings' and sample:
            for n, (x, y) in enumerate([(4,8),(12,16)]):
                ET.SubElement(group, 'object', id=str(n+1), gid=str(697+16+n), x=str(x*32),
                              y=str(y*32), width='128', height='128')
    ET.indent(doc)
    with dest.open('xb') as f:
        ET.ElementTree(doc).write(f, encoding='utf-8', xml_declaration=True)


def add_stamps(cells, width):
    # Four blocks sharing streets. N=1, E=2, S=4, W=8. Join only reciprocal exits.
    masks = [[6,10,14,10,12],[5,0,5,0,5],[7,10,15,10,13],[5,0,5,0,5],[3,10,11,10,9]]
    atlas = {}
    with (MAPS/'templates/stamps.tsv').open(encoding='utf-8-sig') as f:
        for row in csv.DictReader(f, delimiter='\t'):
            if row['类型'] == '道路':
                atlas.setdefault(int(row['掩码']), (int(row['左上列']), int(row['左上行'])))
    for y, row in enumerate(masks):
        for x, exits in enumerate(row):
            if not exits:
                continue
            left, top = atlas[exits]
            for j in range(4):
                for i in range(4):
                    cells['Roads'][(4*y+j)*width+4*x+i] = 57+left+i+16*(top+j)
    # Resolve a vertex grid with the same Wang definitions the Tiled terrain brush uses.
    wang = {}
    for t in ET.parse(LIBRARY/'PVP_NY_1_terrain.tsx').iter('wangtile'):
        wang.setdefault(tuple(t.get('wangid').split(',')[1::2]), []).append(1+int(t.get('tileid')))
    def vertex(u, v):
        return '2' if (5<=u<=7 or 13<=u<=15) and (5<=v<=7 or 13<=v<=15) else '1'

    for y in range(20):
        for x in range(20):
            key = (vertex(x+1,y),vertex(x+1,y+1),vertex(x,y+1),vertex(x,y))
            if '2' in key:
                choices = wang[key]
                cells['Greenbelts'][y*width+x] = choices[(x*3+y)%len(choices)]
    # Right half is a real bridge cross-section. Keep all wet/land tags, include the
    # map-specific atlas in the sample.
    source = ET.parse(NY/'PVP_NY_1.tmx')
    for layer in source.findall('layer'):
        name = layer.get('name')
        if name not in ('Ground','Water','Roads','Ground 2','Bridges'):
            continue
        a = [int(v) for v in layer.find('data').text.split(',')]
        for y in range(20):
            start = (64+y)*160+24
            cells[name][y*width+22:y*width+54] = a[start:start+32]


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('id', help='uppercase map ID or --sample output directory name')
    parser.add_argument('--size', nargs=2, type=int, default=(160,100), metavar=('W','H'))
    parser.add_argument('--title', help='room name, e.g. "[M]港区". [M] adds two HQ markers per side')
    parser.add_argument('--sample', action='store_true', help='make the 54x20 brush study instead')
    args = parser.parse_args()
    if not re.fullmatch('[A-Z][A-Z0-9_]{1,47}',args.id) or not all(1<=n<=512 for n in args.size):
        parser.error('Use an uppercase ID with 2..48 characters and tile dimensions from 1 to 512.')
    folder = MAPS/args.id
    if folder.exists() or (MAPS.parent/'data/maps'/f'{args.id}.json').exists():
        parser.error('Choose a new map ID. Existing maps are never overwritten.')
    folder.mkdir()
    (folder/'.gdignore').touch()
    dest = folder/(args.id+'.tmx')
    create(dest, *((54,20) if args.sample else args.size), sample=args.sample, title=(args.title or "").strip())
    print(dest)

