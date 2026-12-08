"""Render the two Tinycast home-screen marks at their native PNG sizes."""
from pathlib import Path
from PIL import Image, ImageDraw

web = Path(__file__).resolve().parents[1] / "web"
for app in ("notes", "todos"):
    size = 768
    image = Image.new("RGB", (size, size))
    pixels = image.load()
    for y in range(size):
        for x in range(size):
            glow = max(0, 1 - ((x/size-.25)**2+(y/size-.08)**2)**.5)
            pixels[x,y] = tuple(round(a + b * glow) for a,b in
                                ([(29,30),(78,52),(216,30)] if app == "notes" else [(2,12),(132,33),(199,15)]))
    draw = ImageDraw.Draw(image)
    stroke = (249,247,255)
    if app == "notes":
        draw.rounded_rectangle((216,164,548,601),radius=48,outline=stroke,width=27)
        for y, x in ((290,487),(371,487),(452,426)):
            draw.rounded_rectangle((276,y,x,y+19),radius=9,fill=stroke)
    else:
        for y in (250,384,518):
            draw.line([(187,y),(211,y+23),(259,y-30)],fill=stroke,width=24,joint="curve")
            draw.rounded_rectangle((312,y-13,574,y+11),radius=12,fill=stroke)
    for width, filename in [(192,"icon-192.png"),(512,"icon-512.png"),(180,"apple-touch-icon.png")]:
        image.resize((width,width),Image.Resampling.LANCZOS).save(web / app / filename, optimize=True)
