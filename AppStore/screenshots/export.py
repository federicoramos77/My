"""Compose the iPhone App Store set from the existing Xcode preview captures."""

import argparse
import json
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory

from PIL import Image, ImageCms, ImageColor, ImageDraw, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parent
FONT = Path("/System/Library/Fonts/Supplemental/Georgia.ttf")
SRGB = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB"))


def compose(source, screen, size, font_path):
    width, height = size
    with Image.open(source) as capture:
        if capture.width >= capture.height:
            raise ValueError(f"{source.name} must be a portrait capture")
        phone = capture.convert("RGBA")
        if profile := capture.info.get("icc_profile"):
            phone = ImageCms.profileToProfile(phone, BytesIO(profile), SRGB)

    backdrop = Image.new("RGB", size, screen["background"])
    glow = Image.new("L", (width, height))
    ImageDraw.Draw(glow).ellipse((-320, -640, width + 320, height - 320), fill=255)
    backdrop.paste(ImageColor.getrgb(screen["glow"]), mask=glow.filter(ImageFilter.GaussianBlur(290)))

    draw = ImageDraw.Draw(backdrop)
    font = ImageFont.truetype(str(font_path), 126)
    lines = screen["headline"]
    if len(lines) != 2 or any(draw.textlength(line, font=font) > width - 144 for line in lines):
        raise ValueError(f"Expected two headline lines that fit {source.name}")
    for index, line in enumerate(lines):
        draw.text((width // 2, 150 + 146 * index), line, fill=screen["ink"], font=font, anchor="mt")

    scale = min(1030 / phone.width, 2150 / phone.height)
    phone = phone.resize(
        (round(phone.width * scale), round(phone.height * scale)), Image.Resampling.LANCZOS
    )
    x = (width - phone.width) // 2
    y = 550 + (2150 - phone.height) // 2
    corner = round(phone.width * 0.107)
    border = 14
    frame = (x - border, y - border, x + phone.width + border - 1, y + phone.height + border - 1)
    shadow = Image.new("L", size)
    ImageDraw.Draw(shadow).rounded_rectangle(
        (frame[0], frame[1] + 32, frame[2], frame[3] + 32),
        radius=corner + border,
        fill=105,
    )
    backdrop.paste((67, 35, 56), mask=shadow.filter(ImageFilter.GaussianBlur(47)))
    draw.rounded_rectangle(frame, radius=corner + border, fill="#211920", outline="#654D60", width=3)

    # Antialias the clipping mask without cropping or distorting the phone UI.
    mask = Image.new("L", (phone.width * 2, phone.height * 2))
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, mask.width - 1, mask.height - 1), radius=corner * 2, fill=255
    )
    display = Image.new("RGB", phone.size, "#0A0A0B")
    display.paste(phone, mask=phone.getchannel("A"))
    backdrop.paste(display, (x, y), mask.resize(phone.size, Image.Resampling.LANCZOS))
    return backdrop


def export(config, sources, output, font):
    size = (config["width"], config["height"])
    screens = config["screens"]
    filenames = [screen["source"] for screen in screens]
    if len(set(filenames)) != len(filenames):
        raise ValueError("Each screenshot must use a distinct source filename")

    # Publish the directory only after every file has rendered successfully.
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.exists():
        raise FileExistsError(f"Choose a new output directory. {output} already exists.")
    with TemporaryDirectory(dir=output.parent) as temporary:
        stage = Path(temporary) / "screenshots"
        stage.mkdir()
        for index, screen in enumerate(screens, start=1):
            source = sources / screen["source"]
            slug = source.stem.split("-", 1)[1]
            image = compose(source, screen, size, font)
            image.save(stage / f"{index:02d}-{slug}.png", icc_profile=SRGB.tobytes())
        stage.rename(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", default=ROOT / "iphone", type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--font", default=FONT, type=Path)
    args = parser.parse_args()
    try:
        config = json.loads((ROOT / "store.json").read_text(encoding="utf-8"))
        export(config, args.source, args.output, args.font)
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    print(f"Exported {len(config['screens'])} {config['locale']} screenshots to {args.output}")


if __name__ == "__main__":
    main()
