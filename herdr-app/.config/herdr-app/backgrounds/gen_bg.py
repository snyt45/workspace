#!/usr/bin/env python3
"""herdr-app の背景の絵（案 C: 土のサイドバーと夜空のタブの列）を PNG で作る。

作る物:  このフォルダに PNG を6枚。layouts/main-mods.json が、節の background にこの名前で指している
         c-side-top-v2.png   サイドバーの上の段（夜空と草、月）        181×46
         c-side-dirt.png     サイドバーの Spaces と Agents の下の土     181×1600
         c-side-foot.png     サイドバーの下の段（黒地にクリームの二重線） 181×32
         c-tabs-sky-v2.png   タブの列（夜空と草）                       6000×46
         c-margin-right.png  シートの右の余白の土                       8×1600
         c-margin-bottom.png シートの下の余白の土                       6000×8
材料:    src/ の SVG（1ドット = 2px の四角だけでできたドット絵）。そのままの画素で並べる
動かし方: python3 gen_bg.py （標準ライブラリだけ。どのフォルダから打ってもこのフォルダに書く）
しくみ:  レイアウトの背景画像は fit "cover" で、節の幅か高さのどちらかが絵と同じなら拡大されない（実機で確かめた）。
         なので、寸法が決まっている向きは節と同じに、決まっていない向きは長めに作る。長い向きは真ん中が切り出される
限界:    ・サイドバーの絵は、サイドバーの幅 181px で作った（保存されたクリックの値。レイアウトのファイルの 268 ではない）。
           幅が変わると絵が拡大・縮小されてドットの大きさがそろわない。幅を変えたら SIDE を直して作り直す
         ・同じ名前の画像を作り直しても、herdr-app を開いている間は前の絵のまま（レイアウトを保存し直しても変わらない）。
           絵を変えたら、下の書き出しの名前を変え（-v2 → -v3 など）、main-mods.json の指す先も同じ名前に直す
         ・縦に長い絵は真ん中が見えるので、ウィンドウの高さで見える層が変わる。層は上の端が浅く、下の端が深くなるように分けた
"""

from __future__ import annotations

import random
import re
import struct
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
SRC = HERE / "src"
SIDE = 181  # サイドバーの幅（px）
LONG = 6000  # 横に長い絵（タブの列・下の余白）。ウィンドウの幅より長ければよい
TALL = 1600  # 縦に長い絵（サイドバー・右の余白）。ウィンドウの高さより長ければよい
BLOCK = 24  # 土ブロック1つの大きさ（px）

Pixel = tuple[int, int, int]


def rgb(hex_color: str) -> Pixel:
    return (int(hex_color[1:3], 16), int(hex_color[3:5], 16), int(hex_color[5:7], 16))


class Picture:
    """画素の並び。行ごとの list で持つ"""

    def __init__(self, width: int, height: int, color: Pixel = (0, 0, 0)) -> None:
        self.width, self.height = width, height
        self.rows = [[color] * width for _ in range(height)]

    def fill(self, box: tuple[int, int, int, int], color: Pixel) -> None:
        x0, y0, x1, y1 = box
        for y in range(max(y0, 0), min(y1, self.height)):
            self.rows[y][max(x0, 0) : min(x1, self.width)] = [color] * (
                min(x1, self.width) - max(x0, 0)
            )

    def paste(self, other: Picture, x: int, y: int) -> None:
        """other を (x, y) に置く。はみ出した所は切る"""
        for dy, row in enumerate(other.rows):
            if 0 <= y + dy < self.height:
                part = row[: max(self.width - x, 0)]
                self.rows[y + dy][x : x + len(part)] = part

    def crop(self, box: tuple[int, int, int, int]) -> Picture:
        x0, y0, x1, y1 = box
        out = Picture(x1 - x0, y1 - y0)
        out.rows = [row[x0:x1] for row in self.rows[y0:y1]]
        return out

    def save(self, name: str) -> None:
        raw = b"".join(b"\x00" + bytes(c for p in row for c in p) for row in self.rows)

        def chunk(kind: bytes, data: bytes) -> bytes:
            body = kind + data
            return (
                struct.pack(">I", len(data))
                + body
                + struct.pack(">I", zlib.crc32(body))
            )

        header = struct.pack(">IIBBBBB", self.width, self.height, 8, 2, 0, 0, 0)
        png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
        png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
        (HERE / name).write_bytes(png)


def tile(name: str) -> Picture:
    """src/ の SVG（<rect> の並び）を、そのままの画素で読む"""
    s = (SRC / f"{name}.svg").read_text()
    found = re.search(r'viewBox="0 0 (\d+) (\d+)" width="(\d+)"', s)
    assert found, name
    vw, vh, w = (int(v) for v in found.groups())
    k = w // vw
    pic = Picture(vw * k, vh * k)
    rect = r'<rect x="(\d+)" y="(\d+)" width="(\d+)" height="(\d+)" fill="(#\w+)"'
    for x, y, rw, rh, color in re.findall(rect, s):
        x0, y0 = int(x) * k, int(y) * k
        pic.fill((x0, y0, x0 + int(rw) * k, y0 + int(rh) * k), rgb(color))
    return pic


rnd = random.Random(7)  # 種を決めて、何度作っても同じ絵にする
KINDS = ["plain-0", "plain-1", "plain-2"] * 4 + ["n1", "n2", "n3", "m1", "m2", "moss"]
blocks = {
    (layer, kind): tile(f"block-{layer}-{kind}")
    for layer in (1, 2, 3, 4)
    for kind in sorted(set(KINDS))
}


def layer_at(y: int) -> int:
    """深さの層。切り出されるのは絵の真ん中なので、上の端は 1、下の端は 4 になるように分ける"""
    return 1 if y < 560 else 2 if y < 800 else 3 if y < 1040 else 4


def dirt(width: int, height: int, layer: int | None = None) -> Picture:
    """24px のブロックを敷き詰める。layer を決めなければ深さで変える"""
    pic = Picture(width, height)
    for y in range(0, height, BLOCK):
        for x in range(0, width, BLOCK):
            block = blocks[(layer or layer_at(y), rnd.choice(KINDS))]
            pic.paste(block if height >= BLOCK else block.crop((0, 16, 24, 24)), x, y)
    return pic


def lowered(pic: Picture, d: int = 4) -> Picture:
    """草を d px 下げる（タブの文字は 22〜33px にあり、草の先が 30px まで伸びると重なる。実機で測った）"""
    out = pic.crop((0, 0, pic.width, pic.height))
    out.paste(pic.crop((0, 0, pic.width, pic.height - d)), 0, d)
    return out


def sky(width: int) -> Picture:
    tiles = [lowered(tile(f"surface-{i}")) for i in range(3)]
    pic = Picture(width, 46)
    for x in range(0, width, 48):
        pic.paste(rnd.choice(tiles), x, 0)
    return pic


def footer(width: int) -> Picture:
    """左下の窓: 黒地にクリームの二重線"""
    pic = Picture(width, 32, rgb("#0d0805"))
    for inset, color in ((2, "#eadfc8"), (5, "#cdb894")):
        a, b = inset, width - inset
        for box in (
            (a, inset, b, inset + 1),
            (a, 32 - inset - 1, b, 32 - inset),
            (a, inset, a + 1, 32 - inset),
            (b - 1, inset, b, 32 - inset),
        ):
            pic.fill(box, rgb(color))
    return pic


# 書き出し。順番を変えると乱数の並びが変わり、絵も変わる
top = sky(SIDE)
top.paste(lowered(tile("surface-moon")), min(96, SIDE - 48), 0)
top.save("c-side-top-v2.png")
dirt(SIDE, TALL).save("c-side-dirt.png")
footer(SIDE).save("c-side-foot.png")
sky(LONG).save("c-tabs-sky-v2.png")
dirt(8, TALL).save("c-margin-right.png")
dirt(LONG, 8, layer=4).save("c-margin-bottom.png")
