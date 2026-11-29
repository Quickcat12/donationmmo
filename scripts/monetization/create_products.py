#!/usr/bin/env python3
"""Creates the XP Shop Developer Products and the VIP Game Pass for real on Roblox via
Open Cloud, using the `rblxopencloud` library, then patches the resulting IDs straight
into src/shared/Config/XPShopConfig.luau and src/shared/Config/VIPConfig.luau.

This makes REAL, LIVE changes to your experience's monetization - it is not a dry run.
It is idempotent though: re-running it will skip any item whose name already exists on
the experience (matched by exact name), so it's safe to re-run after adding a new tier
to products.py.

Setup (run this from a machine with normal internet access - Roblox's API is not
reachable from the sandboxed session that wrote this script):
    pip install rblxopencloud

    export ROBLOX_API_KEY="your Open Cloud API key from create.roblox.com/credentials"
    export ROBLOX_UNIVERSE_ID="your experience's Universe ID"

    (Studio: Game Settings > Basic Info shows "Experience ID" - that's the Universe ID.
    It is NOT necessarily the same number as the Place ID in your dashboard URL - if
    you're not sure, this script prints the experience name it resolves before doing
    anything, so you can confirm it's the right one.)

    The API key needs the "Developer Products" and "Game Passes" Open Cloud
    permissions (read + write) for this experience - grant them when creating/editing
    the key at create.roblox.com/credentials.

Usage:
    python3 create_products.py
"""

import os
import re
import sys

try:
    from rblxopencloud import Experience
except ImportError:
    print("Missing dependency. Run: pip install rblxopencloud", file=sys.stderr)
    sys.exit(1)

from products import ITEM_GAMEPASSES, SERVER_BOOST_PRODUCT, VIP_GAMEPASS, XP_SHOP_PRODUCTS

SCRIPT_DIR = os.path.dirname(__file__)
ICONS_DIR = os.path.join(SCRIPT_DIR, "icons")
REPO_ROOT = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
XP_SHOP_CONFIG_PATH = os.path.join(REPO_ROOT, "src", "shared", "Config", "XPShopConfig.luau")
VIP_CONFIG_PATH = os.path.join(REPO_ROOT, "src", "shared", "Config", "VIPConfig.luau")
SERVER_BOOST_CONFIG_PATH = os.path.join(REPO_ROOT, "src", "shared", "Config", "ServerBoostConfig.luau")


def patch_xp_shop_config(name_to_id: dict):
    with open(XP_SHOP_CONFIG_PATH, "r") as f:
        content = f.read()

    for name, product_id in name_to_id.items():
        pattern = re.compile(
            r'(\{ productId = )\d+(, name = "' + re.escape(name) + r'".*?\})'
        )
        new_content, count = pattern.subn(rf"\g<1>{product_id}\g<2>", content)
        if count == 0:
            print(f"  WARNING: could not find a line for \"{name}\" in {XP_SHOP_CONFIG_PATH} - patch it by hand.")
            continue
        content = new_content

    with open(XP_SHOP_CONFIG_PATH, "w") as f:
        f.write(content)
    print(f"Patched {XP_SHOP_CONFIG_PATH}")


def patch_vip_config(gamepass_id: int):
    with open(VIP_CONFIG_PATH, "r") as f:
        content = f.read()

    new_content, count = re.subn(
        r"VIPConfig\.GamepassId = \d+", f"VIPConfig.GamepassId = {gamepass_id}", content
    )
    if count == 0:
        print(f"  WARNING: could not find VIPConfig.GamepassId in {VIP_CONFIG_PATH} - patch it by hand.")
        return
    with open(VIP_CONFIG_PATH, "w") as f:
        f.write(new_content)
    print(f"Patched {VIP_CONFIG_PATH}")


def patch_server_boost_config(product_id: int):
    with open(SERVER_BOOST_CONFIG_PATH, "r") as f:
        content = f.read()

    new_content, count = re.subn(
        r"ServerBoostConfig\.ProductId = \d+", f"ServerBoostConfig.ProductId = {product_id}", content
    )
    if count == 0:
        print(f"  WARNING: could not find ServerBoostConfig.ProductId in {SERVER_BOOST_CONFIG_PATH} - patch it by hand.")
        return
    with open(SERVER_BOOST_CONFIG_PATH, "w") as f:
        f.write(new_content)
    print(f"Patched {SERVER_BOOST_CONFIG_PATH}")


ITEM_CONFIG_PATH = os.path.join(REPO_ROOT, "src", "shared", "Config", "ItemConfig.luau")


def patch_item_config(item_to_pass_id: dict):
    """Writes each item Game Pass id into its ItemConfig entry (matched by `id = "..."`)."""
    with open(ITEM_CONFIG_PATH, "r", encoding="utf-8") as f:
        content = f.read()
    for item_id, pass_id in item_to_pass_id.items():
        pattern = r'(id = "' + re.escape(item_id) + r'",.*?gamepassId = )\d+'
        content, count = re.subn(pattern, lambda m: m.group(1) + str(pass_id), content, count=1, flags=re.S)
        if count == 0:
            print(f"  WARNING: could not find gamepassId for \"{item_id}\" in {ITEM_CONFIG_PATH} - patch it by hand.")
    with open(ITEM_CONFIG_PATH, "w", encoding="utf-8") as f:
        f.write(content)
    print(f"Patched item Game Pass ids into {ITEM_CONFIG_PATH}")



import time


def _find(lookup, name):
    """Listing lags creation by a few seconds, so look a few times before giving up."""
    if not lookup:
        return None
    for attempt in range(5):
        found = lookup(name)
        if found:
            return found
        time.sleep(3)
    return None


class _Existing:
    def __init__(self, item_id):
        self.id = item_id


def _create(create_fn, icon_path: str, lookup=None, **kwargs):
    """Creates an item, surviving two Open Cloud quirks seen in Nov 2026:
    - a request can time out (5xx) after the item WAS created, and the client's retry
      then fails with 400 "validation errors" because the name is taken. So after any
      error we look the item up by name and adopt it instead of creating a duplicate.
    - icon uploads can be rejected with 400; then we create without an icon (set it on
      Creator Hub later - the id doesn't change)."""
    name = kwargs["name"]
    try:
        with open(icon_path, "rb") as icon_file:
            return create_fn(icon_file=icon_file, **kwargs)
    except Exception as error:  # noqa: BLE001
        existing_id = _find(lookup, name)
        if existing_id:
            print(f"  \"{name}\" was created despite an error response (id {existing_id}).")
            return _Existing(existing_id)
        if getattr(error, "status_code", None) != 400:
            raise
        print(f"  Icon upload rejected ({error}); creating \"{name}\" without an icon.")
    try:
        return create_fn(**kwargs)
    except Exception as error:  # noqa: BLE001
        existing_id = _find(lookup, name)
        if existing_id:
            return _Existing(existing_id)
        if "already exists" in str(error):
            # Created, but Roblox's listing hasn't caught up yet. Leave its id unset
            # (0) for now; re-running this script later picks it up by name.
            print(f"  WARNING: \"{name}\" exists but isn't listed yet - re-run later to fill its id.")
            return _Existing(0)
        raise


def main():
    api_key = os.environ.get("ROBLOX_API_KEY")
    universe_id = os.environ.get("ROBLOX_UNIVERSE_ID")

    if not api_key or not universe_id:
        print("Set ROBLOX_API_KEY and ROBLOX_UNIVERSE_ID environment variables first.", file=sys.stderr)
        sys.exit(1)

    experience = Experience(int(universe_id), api_key)

    print("Fetching experience info to confirm this is the right universe...")
    experience.fetch_info()
    print(f"  Name: {experience.name}")
    print(f"  Description: {(experience.description or '')[:120]}")
    print()

    print("This will create, on the experience above:")
    for item in XP_SHOP_PRODUCTS:
        print(f"  - Developer Product \"{item['name']}\": {item['price_in_robux']} R$ -> {item['xp_amount']} XP")
    print(f"  - Game Pass \"{VIP_GAMEPASS['name']}\": {VIP_GAMEPASS['price_in_robux']} R$ -> +{int((VIP_GAMEPASS['xp_multiplier'] - 1) * 100)}% XP forever")
    print(f"  - Developer Product \"{SERVER_BOOST_PRODUCT['name']}\": {SERVER_BOOST_PRODUCT['price_in_robux']} R$ -> {SERVER_BOOST_PRODUCT['xp_multiplier']}x XP server-wide for {SERVER_BOOST_PRODUCT['duration_seconds'] // 60} min")
    for item in ITEM_GAMEPASSES:
        print(f"  - Game Pass \"{item['name']}\": {item['price_in_robux']} R$ (lobby item)")
    print("Any item whose name already exists on this experience will be skipped, not duplicated.")
    print()

    confirmation = input('Type "yes" to proceed: ').strip().lower()
    if confirmation != "yes":
        print("Aborted, nothing was created.")
        return

    existing_products = {p.name: p.id for p in experience.list_developer_products()}
    existing_passes = {p.name: p.id for p in experience.list_game_passes()}

    xp_shop_ids = {}
    for item in XP_SHOP_PRODUCTS:
        if item["name"] in existing_products:
            product_id = existing_products[item["name"]]
            print(f"Already exists: \"{item['name']}\" (id {product_id}) - skipping creation.")
            xp_shop_ids[item["name"]] = product_id
            continue

        icon_path = os.path.join(ICONS_DIR, f"{item['key']}.png")
        product = _create(
            experience.create_developer_product,
            icon_path,
            lookup=lambda n: {p.name: p.id for p in experience.list_developer_products()}.get(n),
            name=item["name"],
            description=item["description"],
            price_in_robux=item["price_in_robux"],
        )
        print(f"Created \"{item['name']}\" -> id {product.id}")
        xp_shop_ids[item["name"]] = product.id

    if VIP_GAMEPASS["name"] in existing_passes:
        vip_id = existing_passes[VIP_GAMEPASS["name"]]
        print(f"Already exists: \"{VIP_GAMEPASS['name']}\" (id {vip_id}) - skipping creation.")
    else:
        icon_path = os.path.join(ICONS_DIR, f"{VIP_GAMEPASS['key']}.png")
        gamepass = _create(
            experience.create_game_pass,
            icon_path,
            lookup=lambda n: {p.name: p.id for p in experience.list_game_passes()}.get(n),
            name=VIP_GAMEPASS["name"],
            description=VIP_GAMEPASS["description"],
            price_in_robux=VIP_GAMEPASS["price_in_robux"],
        )
        vip_id = gamepass.id
        print(f"Created \"{VIP_GAMEPASS['name']}\" -> id {vip_id}")

    if SERVER_BOOST_PRODUCT["name"] in existing_products:
        boost_id = existing_products[SERVER_BOOST_PRODUCT["name"]]
        print(f"Already exists: \"{SERVER_BOOST_PRODUCT['name']}\" (id {boost_id}) - skipping creation.")
    else:
        icon_path = os.path.join(ICONS_DIR, f"{SERVER_BOOST_PRODUCT['key']}.png")
        boost_product = _create(
            experience.create_developer_product,
            icon_path,
            lookup=lambda n: {p.name: p.id for p in experience.list_developer_products()}.get(n),
            name=SERVER_BOOST_PRODUCT["name"],
            description=SERVER_BOOST_PRODUCT["description"],
            price_in_robux=SERVER_BOOST_PRODUCT["price_in_robux"],
        )
        boost_id = boost_product.id
        print(f"Created \"{SERVER_BOOST_PRODUCT['name']}\" -> id {boost_id}")

    item_pass_ids = {}
    for item in ITEM_GAMEPASSES:
        if item["name"] in existing_passes:
            item_pass_ids[item["item_id"]] = existing_passes[item["name"]]
            print(f"Already exists: \"{item['name']}\" (id {existing_passes[item['name']]}) - skipping creation.")
            continue
        icon_path = os.path.join(ICONS_DIR, f"{item['key']}.png")
        gamepass = _create(
            experience.create_game_pass,
            icon_path,
            lookup=lambda n: {p.name: p.id for p in experience.list_game_passes()}.get(n),
            name=item["name"],
            description=item["description"],
            price_in_robux=item["price_in_robux"],
        )
        item_pass_ids[item["item_id"]] = gamepass.id
        print(f"Created \"{item['name']}\" -> id {gamepass.id}")

    print()
    patch_xp_shop_config(xp_shop_ids)
    patch_item_config(item_pass_ids)
    patch_vip_config(vip_id)
    patch_server_boost_config(boost_id)

    print()
    print("Done. Review the diff in src/shared/Config/XPShopConfig.luau, VIPConfig.luau, and ServerBoostConfig.luau, then commit it.")
    print("New Developer Products/Game Passes can take a few minutes to become purchasable in-experience.")


if __name__ == "__main__":
    main()
