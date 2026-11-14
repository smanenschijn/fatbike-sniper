#!/usr/bin/env python3
"""Copy the Poly Haven (CC0) PBR sets the squares use into godot/assets/textures/pbr/<id>/ and measure
average colours, so world.gd can keep the cartoon palette: final albedo = texture * (cartoon avg / texture avg).

Sources: the NOIR project's downloads (../fatbike-sniper-noir/assets/textures, fetched from polyhaven.com).
Writes godot/assets/textures/pbr/avg.json: {"pbr": {id: [r,g,b]}, "orig": {png name: [r,g,b]}} in linear 0..1.
Usage: tools/pbr_textures.py
"""
import json
import os
import shutil
import subprocess

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
SRC = os.path.abspath(os.path.join(ROOT, '..', 'fatbike-sniper-noir', 'assets', 'textures'))
DST = os.path.join(ROOT, 'godot', 'assets', 'textures', 'pbr')
# id -> max size in px (ground close to the camera gets 2k)
SETS = {
    'red_brick_pavers': 2048, 'concrete_pavers_02': 2048, 'square_concrete_pavers': 1024, 'herringbone_pavement_03': 1024,
    'red_bricks_04': 1024, 'large_red_bricks': 1024, 'medieval_red_brick': 1024, 'brick_wall_02': 1024,
    'white_plaster_rough_01': 1024, 'grey_plaster_02': 1024, 'damaged_plaster': 1024, 'concrete_tile_facade': 1024,
    'distressed_painted_planks': 1024, 'wood_planks_grey': 1024, 'painted_metal_shutter': 1024, 'metal_plate': 1024,
    'tarred_gravel': 1024, 'corrugated_iron_02': 1024,
}


def avg(path):
    """Mean colour as linear RGB (ffmpeg scales the image to one pixel)."""
    raw = subprocess.run(['ffmpeg', '-loglevel', 'error', '-i', path, '-vf', 'scale=1:1:flags=area', '-f', 'rawvideo',
                          '-pix_fmt', 'rgb24', '-'], capture_output=True, check=True).stdout
    return [round(((c / 255.0 + 0.055) / 1.055) ** 2.4 if c > 10 else c / 255.0 / 12.92, 4) for c in raw[:3]]


def main():
    out = {'pbr': {}, 'orig': {}}
    for sid, px in SETS.items():
        d = os.path.join(DST, sid)
        os.makedirs(d, exist_ok=True)
        for kind in ('albedo', 'normal', 'arm'):
            src = os.path.join(SRC, sid, kind + '.jpg')
            dst = os.path.join(d, kind + '.jpg')
            shutil.copyfile(src, dst)
            subprocess.run(['sips', '-Z', str(px), dst], capture_output=True, check=True)
        out['pbr'][sid] = avg(os.path.join(d, 'albedo.jpg'))
    tdir = os.path.join(ROOT, 'assets', 'textures')
    for f in sorted(os.listdir(tdir)):
        if f.endswith('.png') and not f.endswith('_n.png') and '_ao_' not in f:
            out['orig'][f] = avg(os.path.join(tdir, f))
    json.dump(out, open(os.path.join(DST, 'avg.json'), 'w'), indent=1)
    print('copied', len(SETS), 'sets; measured', len(out['orig']), 'original textures')


if __name__ == '__main__':
    main()
