"""Optional asset regeneration; requires Pillow. No dependency is used by the iOS app."""
import json
import pathlib
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parents[1]
assets = ROOT / "Latch/Assets.xcassets"
icons = assets / "AppIcon.appiconset"
icons.mkdir(parents=True, exist_ok=True)
(assets / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2), encoding="utf-8")
image = Image.new("RGB", (1024, 1024), (22, 23, 23))
draw = ImageDraw.Draw(image)
ink = (248, 247, 243)
draw.arc((334, 190, 690, 594), 180, 360, fill=ink, width=24)
draw.rounded_rectangle((267, 382, 757, 800), radius=78, fill=(22, 23, 23), outline=ink, width=24)
draw.ellipse((488, 535, 536, 583), fill=ink)
draw.rounded_rectangle((501, 565, 523, 656), radius=10, fill=ink)
draw.ellipse((774, 236, 792, 254), fill=ink)
entries = []
for points in [20, 29, 40, 60]:
    for scale in [2, 3]:
        size = points * scale
        name = "icon-%d@%dx.png" % (points, scale)
        image.resize((size, size), Image.LANCZOS).save(icons / name)
        entries.append({"idiom": "iphone", "size": "%dx%d" % (points, points), "scale": "%dx" % scale, "filename": name})
image.save(icons / "icon-1024.png")
entries.append({"idiom": "ios-marketing", "size": "1024x1024", "scale": "1x", "filename": "icon-1024.png"})
(icons / "Contents.json").write_text(json.dumps({"images": entries, "info": {"author": "xcode", "version": 1}}, indent=2), encoding="utf-8")
print("Generated nine opaque app icon assets")
