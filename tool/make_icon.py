#!/usr/bin/env python3
"""生成曦城学 App 图标：墨青底 + 珊瑚朝阳 + 米白书页。

输出：
  assets/icon/app_icon_1024.png
  android_icons/mipmap-*/ic_launcher.png（由 tool/setup_android.py 拷进 android 工程）
"""
from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets/icon"
MIP = ROOT / "android_icons"
SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}

INK = (32, 54, 60, 255)
INK_DEEP = (24, 42, 47, 255)
SUN = (238, 122, 84, 255)
SUN_LIGHT = (247, 165, 122, 255)
PAPER = (250, 244, 229, 255)
PAPER_DIM = (231, 219, 193, 255)
GOLD = (228, 190, 126, 255)


def render(size: int = 1024) -> Image.Image:
    s = size / 1024.0
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    def sc(*v):
        return [int(round(x * s)) for x in v]

    # 圆角底：墨青渐变（用几层半透明色带模拟）
    d.rounded_rectangle(sc(0, 0, 1024, 1024), radius=int(224 * s), fill=INK)
    d.rounded_rectangle(sc(0, 0, 1024, 560), radius=int(224 * s), fill=(38, 63, 70, 255))
    d.rectangle(sc(0, 360, 1024, 620), fill=(38, 63, 70, 255))
    d.rounded_rectangle(sc(0, 0, 1024, 1024), radius=int(224 * s), outline=INK_DEEP, width=int(10 * s))

    # 朝阳：外晕 + 实心圆
    cx, cy = 512, 420
    d.ellipse(sc(cx - 220, cy - 220, cx + 220, cy + 220), fill=(238, 122, 84, 40))
    d.ellipse(sc(cx - 168, cy - 168, cx + 168, cy + 168), fill=(238, 122, 84, 70))
    d.ellipse(sc(cx - 124, cy - 124, cx + 124, cy + 124), fill=SUN)
    d.ellipse(sc(cx - 92, cy - 102, cx + 40, cy + 20), fill=SUN_LIGHT)

    # 飞鸟 / 晨光刻线
    for i, (x, y, r) in enumerate([(690, 250, 26), (742, 300, 18), (654, 196, 15)]):
        d.arc(sc(x - r, y - r, x + r, y + r), 200, 340, fill=GOLD, width=int(10 * s))

    # 远山
    d.polygon([(0, 660), (180, 500), (330, 620), (452, 505), (610, 650), (1024, 560), (1024, 800), (0, 800)], fill=(44, 76, 84, 255))

    # 打开的书页
    d.polygon([(120, 690), (492, 640), (512, 830), (150, 880)], fill=PAPER)
    d.polygon([(904, 690), (532, 640), (512, 830), (874, 880)], fill=PAPER_DIM)
    d.polygon([(492, 640), (532, 640), (512, 830)], fill=(214, 199, 170, 255))
    d.line(sc(120, 690, 492, 640, 512, 830, 532, 640, 904, 690), fill=GOLD, width=int(8 * s), joint="curve")

    # 书页上的文字线（左页与右页）
    for i in range(4):
        y = 712 + i * 30
        d.line(sc(196, y, 430, y - 26), fill=(112, 118, 114, 200), width=int(11 * s))
        d.line(sc(590, y - 26, 828, y), fill=(112, 118, 114, 200), width=int(11 * s))

    # 书签笔：一支斜放的笔，象征「写作」
    d.polygon([(692, 548), (760, 590), (652, 760), (625, 782), (632, 742)], fill=GOLD)
    d.polygon([(625, 782), (632, 742), (652, 760)], fill=(140, 96, 58, 255))

    # 顶部小星点
    for (x, y) in [(300, 180), (352, 250), (238, 300), (860, 420), (150, 420)]:
        d.ellipse(sc(x - 8, y - 8, x + 8, y + 8), fill=(250, 244, 229, 190))

    return img


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    icon = render(1024)
    icon.save(OUT / "app_icon_1024.png")
    for folder, px in SIZES.items():
        p = MIP / folder
        p.mkdir(parents=True, exist_ok=True)
        icon.resize((px, px), Image.LANCZOS).save(p / "ic_launcher.png")
    print("icon written")


if __name__ == "__main__":
    main()
