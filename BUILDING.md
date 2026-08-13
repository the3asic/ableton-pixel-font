# 这套字体是怎么做出来的

记录 `fonts/` 里 4 个 TTF 的完整生成过程,供复现、修改或移植到别的 app。

## 流水线总览

```
Fusion Pixel 12px M zh_hans (v2025.12.25, unitsPerEm=1200)
  │
  ① 改内部名 ×4        (2026-05-15, fontTools 改 name 表)
  ② 对齐官方垂直度量     (2026-05-15, 官方值 × 1.2)
  ③ 基线上移 26 单位     (2026-06-02, 视觉对齐微调)
  ④ 光学放大 ~4.3%      (2026-06-02, unitsPerEm 1200→1150)
  ⑤ 补 U+2044 分数斜杠  (Ableton 拍号中的 4⁄4)
  │
  └→ fonts/ 里的 4 个文件(= 我 Live 12.4.1 实际在用的版本)
```

## 材料

- **源字体**:[Fusion Pixel Font](https://github.com/TakWolf/fusion-pixel-font) 的 `fusion-pixel-12px` **等宽(monospaced)简中(zh_hans)**变体,内部版本号 `2025.12.25`,单一 TTF。
  sha256 `c3e7c45c3ecf3a6143ce901f8712b5bcde8c690650309fdb17545b4efbfad125`
- **工具**:Python [fontTools](https://github.com/fonttools/fonttools)(`pip install fonttools`)。
- **改名逻辑出处**:[madebycm/ableton-font-replacer](https://github.com/madebycm/ableton-font-replacer) 的内嵌 Python(本地版本加了"按参考字体对齐度量"的扩展),后续度量值用 fontTools 实测确认。

## ① 改内部名

Live 按内部名(name 表)而非文件名识别字体。同一个源字体复制 4 份,分别改 nameID 1/2/4/6(以及存在时的 16/17):

| 输出文件 | Family (ID1) | Subfamily (ID2) | PostScript (ID6) |
|---|---|---|---|
| AbletonSans-Light.ttf | `AbletonSans` | `Light` | `AbletonSans-Light` |
| AbletonSansSmall-Regular.ttf | `AbletonSans Small` | `Regular` | `AbletonSansSmall-Regular` |
| AbletonSansSmall-Bold.ttf | `AbletonSans Small` | `Bold` | `AbletonSansSmall-Bold` |
| AbletonSansSmall-RegularItalic.ttf | `AbletonSans Small` | `Regular Italic` | `AbletonSansSmall-RegularItalic` |

注:官方原版的 Family 写法其实是 `Ableton Sans Light` + Subfamily `Regular` 这种结构,和上表不同,但 PostScript 名一致、文件名一致,Live 照样识别——推测匹配键是文件名/PS 名。斜体槽位用的也是直立字形(像素字体斜体会糊),Live 里没有违和感。

## ② 对齐官方垂直度量

源字体的行高节奏和官方 AbletonSans 不同,直接换会上下错位。做法:把官方字体的垂直度量按 unitsPerEm 比例(1200/1000 = 1.2)抄过来:

| 度量 | 官方 (upm 1000) | ×1.2 后 (upm 1200) |
|---|---|---|
| hhea.ascent | 940 | 1128 |
| hhea.descent | -260 | -312 |
| OS/2.sTypoAscender | 750 | 900 |
| OS/2.sTypoDescender | -250 | -300 |
| OS/2.sTypoLineGap | 200 | 240 |
| usWinAscent / usWinDescent | 940 / 260 | 1128 / 312 |

## ③ 基线微调

实际使用发现文字在 UI 里偏低,把基线以上空间整体减 26 单位、基线以下加 26 单位(行高总量 1440 不变),相当于文字上移 26/1200 em ≈ 2.2%:

ascent 1128→1102,descent -312→-338;sTypoAscender 900→874,sTypoDescender -300→-326。

## ④ 光学放大

12px 点阵在 Live 里略小。trick:**只把 unitsPerEm 从 1200 降到 1150,字形轮廓和字宽(hmtx)完全不动**——字形相对 em 变大,渲染时字和字间距同步放大 1200/1150 ≈ 4.3%;同时把③的垂直度量 ×(1150/1200) 缩回去,保持行高物理尺寸不变(这就是最终值:ascent 1056、descent -324、typoAsc 838、typoDesc -312、typoGap 230)。

## ⑤ 补 Ableton 拍号的分数斜杠

Ableton 的拍号用 U+2044 `⁄` (FRACTION SLASH),不是键盘上的 U+002F `/`。源字只有 U+002F,所以 `4⁄4` 中间会留白。在所有 Unicode cmap 表中把 U+2044 指向现有 U+002F 点阵字形;不复制轮廓,也不改字宽。已生成的四个字体可直接用:

```bash
python3 -m pip install fonttools
python3 scripts/add_fraction_slash.py
```

## 度量演化总表(以 AbletonSans-Light 为例,四个文件相同)

| | upm | hhea asc/desc | typoAsc/Desc/Gap | winAsc/Desc |
|---|---|---|---|---|
| 官方原版 | 1000 | 940 / -260 | 750 / -250 / 200 | 940 / 260 |
| ①+② (2026-05-15) | 1200 | 1128 / -312 | 900 / -300 / 240 | 1128 / 312 |
| ③ 垂直微调 | 1200 | 1102 / -338 | 874 / -326 / 240 | 1102 / 338 |
| ④ 光学放大(最终) | **1150** | **1056 / -324** | **838 / -312 / 230** | **1056 / 324** |

最终文件 sha256(`fonts/` 内):

```
ba26f384f4bcce1097b9689e5124822ea308b0d31b82d87cb2ebdb5280841942  AbletonSans-Light.ttf
543d65998bf4b8b874dc6c3ef8bc6e3f2ed865895150cd1354ae0ab5f15b2d15  AbletonSansSmall-Bold.ttf
68d452bed66c85ef667648d53342d1de9d96ee5a8bb202cc02ca630c86e0eb0f  AbletonSansSmall-Regular.ttf
3ca4afac57003bf7a8d6276797a13c1803beeab02cf214647706487146a26f8f  AbletonSansSmall-RegularItalic.ttf
```

## 一步复现

从源字体直接产出最终度量(把①-⑤合成一步,不需要官方字体文件):

```python
from fontTools.ttLib import TTFont

SRC = "fusion-pixel-12px.ttf"  # Fusion Pixel 12px M zh_hans v2025.12.25
TARGETS = [
    ("AbletonSans-Light.ttf",              "AbletonSans",       "Light"),
    ("AbletonSansSmall-Regular.ttf",       "AbletonSans Small", "Regular"),
    ("AbletonSansSmall-Bold.ttf",          "AbletonSans Small", "Bold"),
    ("AbletonSansSmall-RegularItalic.ttf", "AbletonSans Small", "Regular Italic"),
]
for fname, fam, sub in TARGETS:
    f = TTFont(SRC)
    full, ps = f"{fam} {sub}", f"{fam}-{sub}".replace(" ", "")
    for r in f["name"].names:
        if   r.nameID == 1:  r.string = fam
        elif r.nameID == 2:  r.string = sub
        elif r.nameID == 4:  r.string = full
        elif r.nameID == 6:  r.string = ps
        elif r.nameID == 16: r.string = fam
        elif r.nameID == 17: r.string = sub
    f["head"].unitsPerEm = 1150          # 光学放大:字形/字宽不动,em 变小
    hh = f["hhea"]; hh.ascent, hh.descent, hh.lineGap = 1056, -324, 0
    o = f["OS/2"]
    o.sTypoAscender, o.sTypoDescender, o.sTypoLineGap = 838, -312, 230
    o.usWinAscent, o.usWinDescent = 1056, 324
    for cmap in f["cmap"].tables:
        if cmap.isUnicode() and 0x002F in cmap.cmap:
            cmap.cmap[0x2044] = cmap.cmap[0x002F]  # Ableton time signature slash
    f.save(fname)
    print("ok", fname)
```

产物和 `fonts/` 里的文件不保证字节级一致(fontTools 序列化细节),但名字和上表度量一致,渲染效果相同。

验证(对任意一个文件 dump 关键值):

```python
from fontTools.ttLib import TTFont
f = TTFont("AbletonSans-Light.ttf")
print(f["head"].unitsPerEm, f["hhea"].ascent, f["hhea"].descent,
      {r.nameID: r.toUnicode() for r in f["name"].names if r.nameID in (1, 2, 6)})
# 期望:1150 1056 -324 {1: 'AbletonSans', 2: 'Light', 6: 'AbletonSans-Light'}
```
