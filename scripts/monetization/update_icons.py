"""Uploads store icons for every Game Pass / Developer Product that already exists on the
experience, matched by name against products.py.

Why a separate step: as of Nov 2026, Open Cloud rejects icons sent with the create call
(400 "validation errors"), but accepts them on an update, as long as the image is plain
RGB (no alpha). create_products.py therefore creates items without icons when needed,
and this script fills them in afterwards. It's safe to re-run.

    ROBLOX_API_KEY=... ROBLOX_UNIVERSE_ID=10439890130 python update_icons.py
"""

import io
import os
import sys

import requests
from PIL import Image

from products import ITEM_GAMEPASSES, SERVER_BOOST_PRODUCT, VIP_GAMEPASS, XP_SHOP_PRODUCTS

ICONS_DIR = os.path.join(os.path.dirname(__file__), "icons")
API = "https://apis.roblox.com"


def flattened_png(path: str) -> bytes:
    image = Image.open(path).convert("RGBA")
    background = Image.new("RGB", image.size, (0, 0, 0))
    background.paste(image, mask=image.split()[3])
    buffer = io.BytesIO()
    background.resize((512, 512)).save(buffer, format="PNG")
    return buffer.getvalue()


def main():
    key = os.environ.get("ROBLOX_API_KEY")
    universe = os.environ.get("ROBLOX_UNIVERSE_ID")
    if not key or not universe:
        print("Set ROBLOX_API_KEY and ROBLOX_UNIVERSE_ID first.", file=sys.stderr)
        sys.exit(1)
    headers = {"x-api-key": key}

    products = requests.get(
        f"{API}/developer-products/v2/universes/{universe}/developer-products/creator",
        headers=headers, params={"pageSize": 50}, timeout=30,
    ).json().get("developerProducts", [])
    passes = requests.get(
        f"{API}/game-passes/v1/universes/{universe}/game-passes/creator",
        headers=headers, params={"pageSize": 50}, timeout=30,
    ).json().get("gamePasses", [])
    product_ids = {p["name"]: p["productId"] for p in products}
    pass_ids = {p["name"]: p.get("gamePassId") or p.get("id") for p in passes}

    jobs = [(p["name"], p["key"], "product") for p in XP_SHOP_PRODUCTS]
    jobs.append((SERVER_BOOST_PRODUCT["name"], SERVER_BOOST_PRODUCT["key"], "product"))
    jobs.append((VIP_GAMEPASS["name"], VIP_GAMEPASS["key"], "pass"))
    jobs += [(p["name"], p["key"], "pass") for p in ITEM_GAMEPASSES]

    for name, key_name, kind in jobs:
        item_id = (product_ids if kind == "product" else pass_ids).get(name)
        if not item_id:
            print(f"  skip  {name}: not found on the experience")
            continue
        url = (
            f"{API}/developer-products/v2/universes/{universe}/developer-products/{item_id}"
            if kind == "product"
            else f"{API}/game-passes/v1/universes/{universe}/game-passes/{item_id}"
        )
        png = flattened_png(os.path.join(ICONS_DIR, f"{key_name}.png"))
        response = requests.patch(url, headers=headers, files={"imageFile": ("icon.png", png, "image/png")}, timeout=60)
        status = "ok" if response.status_code in (200, 204) else f"FAILED {response.status_code} {response.text[:120]}"
        print(f"  {status:>4}  {name} ({kind} {item_id})")


if __name__ == "__main__":
    main()
