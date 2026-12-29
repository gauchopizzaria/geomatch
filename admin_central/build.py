#!/usr/bin/env python3
"""Monta o painel admin (GeoMatch Central) num arquivo único: public/admin/index.html.

Edite os arquivos de admin_central/src/ e rode:  python admin_central/build.py
"""
import pathlib, re

R = pathlib.Path(__file__).parent
src = R / 'src'
out_path = R.parent / 'public' / 'admin' / 'index.html'

read = lambda p: p.read_text(encoding='utf-8')
shell = read(src / 'shell.html')
leaflet = re.sub(r'url\(images/[^)]+\)', 'none', read(R / 'vendor' / 'leaflet.css'))  # ícones padrão não são usados
styles = read(src / 'styles.css')
data = read(src / 'data.js')
modules = ['core.js', 'mod-command.js', 'mod-growth.js', 'mod-revenue.js', 'mod-trust.js', 'mod-ops.js', 'mod-site.js']
app = '\n'.join(read(src / f) for f in modules) + '\nboot();\n'

out = (shell.replace('/*__LEAFLET_CSS__*/', leaflet)
            .replace('/*__STYLES__*/', styles)
            .replace('/*__DATA__*/', data)
            .replace('/*__APP__*/', app))
out_path.write_text(out, encoding='utf-8', newline='\n')
print(out_path.relative_to(R.parent), len(out) // 1024, 'KB')
