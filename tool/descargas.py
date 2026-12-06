#!/usr/bin/env python3
"""Suma las descargas de los releases de GitHub a un historial que no se pierde al podar releases viejos.

Uso: GH_REPO=dueño/repo GH_TOKEN=... python3 tool/descargas.py <carpeta>

En <carpeta> (la rama `stats`) deja:
- downloads.json: por release y por archivo, el contador más alto que se vio (un release borrado conserva el último),
  y los totales; el cartel del README lee `total` de acá.
- history.csv: una fila por día con los totales (si se corre dos veces el mismo día, se reemplaza la fila).
"""
import csv
import datetime
import json
import os
import sys
import urllib.request


def releases(repo, token):
    page = 1
    while True:
        req = urllib.request.Request(f'https://api.github.com/repos/{repo}/releases?per_page=100&page={page}')
        req.add_header('Accept', 'application/vnd.github+json')
        if token:
            req.add_header('Authorization', f'Bearer {token}')
        with urllib.request.urlopen(req, timeout=30) as r:
            batch = json.load(r)
        if not batch:
            return
        yield from batch
        page += 1


def kind(name):
    for ext, k in (('.deb', 'linux'), ('.apk', 'android'), ('.exe', 'windows')):
        if name.endswith(ext):
            return k
    return 'other'


def main():
    out = sys.argv[1]
    path = os.path.join(out, 'downloads.json')
    data = {'releases': {}}
    if os.path.exists(path):
        with open(path) as f:
            data = json.load(f)
    seen = data.setdefault('releases', {})
    for rel in releases(os.environ['GH_REPO'], os.environ.get('GH_TOKEN')):
        if rel.get('draft'):
            continue
        assets = seen.setdefault(rel['tag_name'], {})
        for a in rel.get('assets', []):
            assets[a['name']] = max(assets.get(a['name'], 0), a['download_count'])

    by_kind = {'linux': 0, 'android': 0, 'windows': 0, 'other': 0}
    for assets in seen.values():
        for name, n in assets.items():
            by_kind[kind(name)] += n
    data['total'] = sum(by_kind.values())
    data['by_platform'] = by_kind
    now = datetime.datetime.now(datetime.timezone.utc)
    data['updated'] = now.strftime('%Y-%m-%dT%H:%M:%SZ')
    data['releases'] = dict(sorted(seen.items(), reverse=True))
    with open(path, 'w') as f:
        json.dump(data, f, indent=2)
        f.write('\n')

    hist = os.path.join(out, 'history.csv')
    fields = ['date', 'total', 'linux', 'android', 'windows', 'other']
    rows = []
    if os.path.exists(hist):
        with open(hist) as f:
            rows = [r for r in csv.DictReader(f)]
    today = now.strftime('%Y-%m-%d')
    rows = [r for r in rows if r['date'] != today]
    rows.append({'date': today, 'total': data['total'], **by_kind})
    with open(hist, 'w', newline='') as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        w.writerows(rows)
    print(f"Descargas: {data['total']} ({', '.join(f'{k} {v}' for k, v in by_kind.items())})")


if __name__ == '__main__':
    main()
