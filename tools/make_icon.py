"""Draws icon.png (256x256) for the plugin: an archive box with a zipper and an arrow out."""
import pathlib
from PIL import Image, ImageDraw

S = 4  # supersampling
W = 256 * S
img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
d = ImageDraw.Draw(img)

# background tile
d.rounded_rectangle([8 * S, 8 * S, 248 * S, 248 * S], radius=48 * S, fill=(242, 101, 34, 255))

# archive box
box = [56 * S, 70 * S, 200 * S, 206 * S]
d.rounded_rectangle(box, radius=14 * S, fill=(255, 255, 255, 255))
d.rounded_rectangle([48 * S, 56 * S, 208 * S, 92 * S], radius=12 * S, fill=(255, 236, 220, 255))

# zipper down the middle
x = 128 * S
for i, y in enumerate(range(96, 150, 12)):
    off = -8 if i % 2 == 0 else 0
    d.rectangle([x + off * S, y * S, x + (off + 8) * S, (y + 8) * S], fill=(242, 101, 34, 255))
d.rounded_rectangle([x - 10 * S, 150 * S, x + 10 * S, 176 * S], radius=5 * S, fill=(178, 60, 10, 255))

# arrow out (bottom right)
cx, cy = 196 * S, 196 * S
d.ellipse([cx - 40 * S, cy - 40 * S, cx + 40 * S, cy + 40 * S], fill=(46, 125, 50, 255), outline=(255, 255, 255, 255), width=6 * S)
d.rectangle([cx - 7 * S, cy - 24 * S, cx + 7 * S, cy + 6 * S], fill=(255, 255, 255, 255))
d.polygon([(cx - 22 * S, cy), (cx + 22 * S, cy), (cx, cy + 24 * S)], fill=(255, 255, 255, 255))

out = pathlib.Path(__file__).resolve().parent.parent / "icon.png"
img.resize((256, 256), Image.LANCZOS).save(out)
print(out)
