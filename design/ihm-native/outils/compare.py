#!/usr/bin/env python3
"""Compare le rendu du bureau natif (octets B G R x de scene.st) à la référence (bureau.html rendu par
Chromium) : écrit le rendu en PNG, une image côte à côte (référence | rendu | différence) et donne la
part des pixels qui diffèrent. Outil de travail de PLAN-theming.md (étape 0), pas un test.

usage : compare.py REF.png RENDU.bgra LARGEUR SORTIE_PREFIXE
"""
import sys

from PIL import Image, ImageChops


def main():
    ref_path, raw_path, width, out = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
    raw = open(raw_path, "rb").read()
    height = len(raw) // (4 * width)
    ours = Image.frombytes("RGB", (width, height), raw[: width * height * 4], "raw", "BGRX")
    ref = Image.open(ref_path).convert("RGB")
    # même cadre : le rendu (grille de cellules) peut être un peu plus petit que l'écran de référence
    canvas = Image.new("RGB", ref.size, (255, 0, 255))
    canvas.paste(ours, (0, 0))
    canvas.save(out + ".png")
    diff = ImageChops.difference(ref, canvas)
    mask = diff.convert("L").point(lambda v: 255 if v > 24 else 0)
    changed = sum(1 for v in mask.tobytes() if v)
    total = ref.size[0] * ref.size[1]
    # différence : la référence pâlie, les pixels qui diffèrent en rouge
    pale = Image.blend(ref, Image.new("RGB", ref.size, (255, 255, 255)), 0.7)
    pale.paste(Image.new("RGB", ref.size, (220, 0, 0)), (0, 0), mask)
    side = Image.new("RGB", (ref.size[0] * 3 + 16, ref.size[1]), (40, 40, 40))
    side.paste(ref, (0, 0))
    side.paste(canvas, (ref.size[0] + 8, 0))
    side.paste(pale, (2 * ref.size[0] + 16, 0))
    side.save(out + "-cote.png")
    print(f"{out}: {width}×{height}, {changed * 100 / total:.1f} % des pixels diffèrent")


if __name__ == "__main__":
    main()
