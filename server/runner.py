"""Roda um script bpy gerado pela IA numa cena vazia e exporta o resultado em .glb.
Uso: python runner.py script.py saida.glb  (processo separado, com tempo limite dado por quem chama)"""
import sys

import bpy

bpy.ops.wm.read_factory_settings(use_empty=True)
source = open(sys.argv[1], encoding="utf-8").read()
exec(compile(source, "script_gerado", "exec"), {"__name__": "__main__", "bpy": bpy})
if not [o for o in bpy.data.objects if o.type == "MESH"]:
    sys.exit("o script não criou nenhum objeto")
bpy.ops.export_scene.gltf(filepath=sys.argv[2], export_format="GLB", export_apply=True)
