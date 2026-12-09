# SPDX-License-Identifier: MIT
# Builds the spell icons from game_data/icons/ULANA_<Name>_<size>.png into the mod folder (run after changing an icon;
# the generated files are committed, so the build does not need Pillow):
#   Public/ULANA_BG3/Assets/Textures/Icons/ULANA_BG3_Icons.dds        hotbar atlas, 64 px icons (BC3)
#   Public/ULANA_BG3/GUI/ULANA_BG3_Icons.lsx                          the atlas' UVs (like Public/Shared/GUI/Icons_Skills.lsx)
#   Public/ULANA_BG3/Content/UI/[PAK]_UI/_merged.lsx                  the atlas texture resource (build.ps1 makes the .lsf)
#   Public/Game/GUI/Assets/Tooltips/Icons/<Name>.DDS                  tooltip icons, 380 px
#   Public/Game/GUI/Assets/ControllerUIIcons/skills_png/<Name>.DDS    controller icons, 144 px
#
#   python tools/make_icons.py        (needs Pillow 11.2 or later for BC3 / DXT5 output)
import pathlib
from collections import deque
from PIL import Image

ICONS = ["ULANA_Generic", "ULANA_Add", "ULANA_Remove", "ULANA_End", "ULANA_All"]
ATLAS = "ULANA_BG3_Icons"
ATLAS_UUID = "3f1c2a9e-7b4d-4e61-9a85-0d2c6b7e51a4"   # the texture resource of the atlas (fixed)
CELL, ATLAS_SIZE = 64, 256

repo = pathlib.Path(__file__).resolve().parent.parent
art = repo / "game_data" / "icons"
pub = repo / "mod" / "ULANA_BG3" / "Public"


def save_dds(im, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path, pixel_format="DXT5")
    # One mip level, stated in the header (Pillow leaves dwMipMapCount at 0, as the game's own files do not).
    b = bytearray(path.read_bytes())
    flags = int.from_bytes(b[8:12], "little") | 0x20000          # DDSD_MIPMAPCOUNT
    b[8:12] = flags.to_bytes(4, "little")
    b[28:32] = (1).to_bytes(4, "little")
    path.write_bytes(bytes(b))


def bleed(im):
    """Gives every fully transparent pixel the color of the nearest visible one (alpha unchanged). The exported
    PNGs store white in their transparent pixels; BC3 blocks and the game's texture filtering mix that color
    into the edge pixels, which then show a white fringe."""
    w, h = im.size
    px = im.load()
    color = [None] * (w * h)
    queue = deque()
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a > 0:
                color[y * w + x] = (r, g, b)
                queue.append((x, y))
    if not queue:
        return im
    while queue:                                   # multi-source BFS: nearest visible pixel's color
        x, y = queue.popleft()
        c = color[y * w + x]
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < w and 0 <= ny < h and color[ny * w + nx] is None:
                color[ny * w + nx] = c
                queue.append((nx, ny))
    for y in range(h):
        for x in range(w):
            if px[x, y][3] == 0:
                px[x, y] = color[y * w + x] + (0,)
    return im


def png(name, size):
    im = Image.open(art / f"{name}_{size}.png").convert("RGBA")
    if im.size != (size, size):
        raise SystemExit(f"{name}_{size}.png is {im.size}, expected {size}x{size}")
    return bleed(im)


# Hotbar atlas and its UVs (half a texel inside each cell, as the game's own atlases).
atlas = Image.new("RGBA", (ATLAS_SIZE, ATLAS_SIZE), (0, 0, 0, 0))
per_row = ATLAS_SIZE // CELL
uvs = []
for i, name in enumerate(ICONS):
    x, y = (i % per_row) * CELL, (i // per_row) * CELL
    atlas.paste(png(name, CELL), (x, y))
    f = lambda p: f"{p / ATLAS_SIZE:.8f}"
    uvs.append((name, f(x + 0.5), f(x + CELL - 0.5), f(y + 0.5), f(y + CELL - 0.5)))
save_dds(atlas, pub / "ULANA_BG3" / "Assets" / "Textures" / "Icons" / f"{ATLAS}.dds")

nodes = "".join(f"""
                <node id="IconUV">
                    <attribute id="MapKey" type="FixedString" value="{n}"/>
                    <attribute id="U1" type="float" value="{u1}"/>
                    <attribute id="U2" type="float" value="{u2}"/>
                    <attribute id="V1" type="float" value="{v1}"/>
                    <attribute id="V2" type="float" value="{v2}"/>
                </node>""" for n, u1, u2, v1, v2 in uvs)
lsx = f"""<?xml version="1.0" encoding="UTF-8"?>
<save>
    <version major="4" minor="0" revision="9" build="328"/>
    <region id="IconUVList">
        <node id="root">
            <children>{nodes}
            </children>
        </node>
    </region>
    <region id="TextureAtlasInfo">
        <node id="root">
            <children>
                <node id="TextureAtlasIconSize">
                    <attribute id="Height" type="int32" value="{CELL}"/>
                    <attribute id="Width" type="int32" value="{CELL}"/>
                </node>
                <node id="TextureAtlasPath">
                    <attribute id="Path" type="string" value="Assets/Textures/Icons/{ATLAS}.dds"/>
                    <attribute id="UUID" type="FixedString" value="{ATLAS_UUID}"/>
                </node>
                <node id="TextureAtlasTextureSize">
                    <attribute id="Height" type="int32" value="{ATLAS_SIZE}"/>
                    <attribute id="Width" type="int32" value="{ATLAS_SIZE}"/>
                </node>
            </children>
        </node>
    </region>
</save>
"""
gui = pub / "ULANA_BG3" / "GUI" / f"{ATLAS}.lsx"
gui.parent.mkdir(parents=True, exist_ok=True)
gui.write_text(lsx, encoding="utf-8", newline="\n")

bank = f"""<?xml version="1.0" encoding="utf-8"?>
<save>
    <version major="4" minor="0" revision="9" build="328"/>
    <region id="TextureBank">
        <node id="TextureBank">
            <children>
                <node id="Resource">
                    <attribute id="ID" type="FixedString" value="{ATLAS_UUID}"/>
                    <attribute id="Localized" type="bool" value="False"/>
                    <attribute id="Name" type="LSString" value="{ATLAS}"/>
                    <attribute id="SRGB" type="bool" value="True"/>
                    <attribute id="SourceFile" type="LSString" value="Public/ULANA_BG3/Assets/Textures/Icons/{ATLAS}.dds"/>
                    <attribute id="Streaming" type="bool" value="True"/>
                    <attribute id="Template" type="FixedString" value="{ATLAS}"/>
                    <attribute id="Type" type="int32" value="0"/>
                </node>
            </children>
        </node>
    </region>
</save>
"""
merged = pub / "ULANA_BG3" / "Content" / "UI" / "[PAK]_UI" / "_merged.lsx"
merged.parent.mkdir(parents=True, exist_ok=True)
merged.write_text(bank, encoding="utf-8", newline="\n")

# Tooltip and controller icons, one file per icon, named after the icon.
for name in ICONS:
    save_dds(png(name, 380), pub / "Game" / "GUI" / "Assets" / "Tooltips" / "Icons" / f"{name}.DDS")
    save_dds(png(name, 144), pub / "Game" / "GUI" / "Assets" / "ControllerUIIcons" / "skills_png" / f"{name}.DDS")

print(f"{len(ICONS)} icons written under {pub}")
