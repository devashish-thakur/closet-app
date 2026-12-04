#!/usr/bin/env python3
"""Build the app's shop feed (catalog.json) from stores' affiliate product feeds.

Myntra, Ajio, Flipkart and Amazon do not let apps read their catalogues directly. Their products
reach affiliates as product feed files: CSV/TSV, XML (Google Shopping RSS, Atom, YML) or JSON,
which affiliate networks (Cuelinks, Admitad, vCommission and others) hand out once a programme
has approved you, at a private download address. This script downloads each store's file, keeps
the clothes, shoes and accessories the app can show, works out what each one is (a tee, jeans,
earrings...) and its colour, and writes the feed in the app's own format (see assets/catalog.json):
one product per listing, its price, its picture and its tracked link.

Usage:
    python3 tool/feed/build_feed.py --config tool/feed/sources.json --out site/catalog.json

Each store's feed address (and anything secret in its link template) comes from an environment
variable named in the config, so no key is ever written into the repository. A store whose
variable is not set is skipped. If no store gives any product, nothing is written and the script
exits with status 2, so a scheduled run never replaces a good feed with an empty one.

Only Python's standard library is used.
"""

from __future__ import annotations

import argparse
import csv
import datetime as _dt
import gzip
import hashlib
import io
import json
import os
import re
import sys
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from collections import Counter, OrderedDict
from typing import Callable, Iterable

# ---------------------------------------------------------------- reading feed files

#: For each field the app needs, the column / tag names feeds use for it, best first. Matched
#: without case, namespace prefix ("g:") or separators ("image_link" = "imageLink" = "image link").
FIELD_KEYS: dict[str, list[str]] = {
    "id": ["id", "productid", "product_id", "sku", "itemid", "offerid", "uniqueid", "asin", "fsn", "styleid", "articleid", "mpn"],
    "title": ["title", "productname", "name", "producttitle", "itemname"],
    "brand": ["brand", "brandname", "productbrand", "manufacturer", "vendor"],
    "sale_price": ["saleprice", "sellingprice", "specialprice", "offerprice", "discountedprice", "finalprice", "flipkartspecialprice", "flipkartsellingprice", "discountprice"],
    "price": ["price", "currentprice"],
    "mrp": ["mrp", "oldprice", "listprice", "originalprice", "maximumretailprice", "retailprice", "regularprice", "baseprice", "strikeprice"],
    "image": ["imagelink", "imageurls800x800", "imageurls400x400", "largeimage", "image", "imageurl", "picture", "img", "imgurl", "mainimage", "primaryimage", "imageurls"],
    "url": ["trackinglink", "trackingurl", "deeplink", "affiliatelink", "affiliateurl", "clickurl", "link", "url", "producturl", "producturllink", "detailpageurl"],
    "colour": ["color", "colour", "basecolour", "basecolor", "productcolor", "colourname", "colorname"],
    "category": ["producttype", "category", "categorypath", "categoryname", "googleproductcategory", "articletype", "subcategory", "masterCategory".lower(), "department", "productfamily"],
    "gender": ["gender", "agegroup", "targetaudience"],
    "availability": ["availability", "instock", "stock", "available", "isavailable"],
}


def _norm_key(k: str) -> str:
    k = k.split("}")[-1]  # XML namespace
    k = k.split(":")[-1]  # g:id
    return re.sub(r"[^a-z0-9]", "", k.lower())


_NORM = {f: [_norm_key(k) for k in keys] for f, keys in FIELD_KEYS.items()}


def read_records(data: bytes) -> list[dict[str, str]]:
    """The listings in a feed file, each as {normalised field name: text}."""
    if data[:2] == b"\x1f\x8b":
        data = gzip.decompress(data)
    text = data.decode("utf-8-sig", errors="replace").lstrip()
    if text.startswith("<"):
        return _xml_records(text)
    if text.startswith("{") or text.startswith("["):
        return _json_records(json.loads(text))
    return _csv_records(text)


def _xml_records(text: str) -> list[dict[str, str]]:
    root = ET.fromstring(text)
    out = []
    for el in root.iter():
        if _norm_key(el.tag) not in ("item", "entry", "offer", "product"):
            continue
        # an <item> inside an <item> (rare) counts once, as the outer one
        rec: dict[str, str] = {}
        for k, v in el.attrib.items():
            rec.setdefault(_norm_key(k), v.strip())
        for ch in el:
            key = _norm_key(ch.tag)
            if key == "param" and ch.get("name"):  # YML: <param name="Color">Black</param>
                key = _norm_key(ch.get("name"))
            val = (ch.text or "").strip()
            if not val and ch.get("href"):  # Atom: <link href="..."/>
                val = ch.get("href").strip()
            if not val and len(ch):  # a nested block (price: {amount, currency}): its first text
                for sub in ch.iter():
                    if (sub.text or "").strip():
                        val = sub.text.strip()
                        break
            if val:
                rec.setdefault(key, val)
        if rec:
            out.append(rec)
    return out


def _flatten(obj) -> dict[str, str]:
    """A JSON listing as flat {key: text}: each value under its whole path, its own name and its
    parent's name joined to it ({"imageUrls": {"800x800": ...}} answers to "imageurls800x800"), and
    an object of one value under the object's name ({"price": {"amount": 1299}} gives "price")."""
    out: dict[str, str] = {}

    def put(path: list[str], text: str) -> None:
        for key in ("".join(path), path[-1], "".join(path[-2:])):
            out.setdefault(key, text)

    def walk(v, path: list[str]) -> str | None:
        if isinstance(v, dict):
            first = None
            for k, x in v.items():
                got = walk(x, path + [_norm_key(str(k))])
                first = first or got
            if first and path:
                put(path, first)
            return first
        if isinstance(v, list):
            return walk(v[0], path) if v else None  # (the first of a list: the main picture)
        if v is None or not str(v).strip() or not path:
            return None
        text = str(v).strip()
        put(path, text)
        return text

    walk(obj, [])
    return out


def _json_records(j) -> list[dict[str, str]]:
    def listings(v):
        if isinstance(v, list) and v and all(isinstance(x, dict) for x in v):
            return v
        if isinstance(v, dict):
            for key in ("products", "items", "offers", "data", "results", "productInfoList"):
                if key in v:
                    found = listings(v[key])
                    if found is not None:
                        return found
            for x in v.values():
                found = listings(x)
                if found is not None:
                    return found
        return None

    return [_flatten(x) for x in listings(j) or []]


def _csv_records(text: str) -> list[dict[str, str]]:
    sample = text[:5000]
    try:
        dialect = csv.Sniffer().sniff(sample, delimiters=",\t;|")
    except csv.Error:
        dialect = csv.excel_tab if sample.count("\t") > sample.count(",") else csv.excel
    rows = csv.DictReader(io.StringIO(text), dialect=dialect)
    out = []
    for row in rows:
        rec = {}
        for k, v in row.items():
            if k is None or v is None:
                continue
            v = v.strip()
            if v:
                rec.setdefault(_norm_key(k), v)
        if rec:
            out.append(rec)
    return out


def field(rec: dict[str, str], name: str, mapping: dict[str, str] | None = None) -> str | None:
    """A listing's value for one of the app's fields; [mapping] names a store's own column."""
    if mapping and name in mapping:
        v = rec.get(_norm_key(mapping[name]))
        return v if v else None
    for k in _NORM[name]:
        v = rec.get(k)
        if v:
            return v
    return None


def parse_price(s: str | None) -> int | None:
    """Rupees from "1,299.00 INR", "INR 1299", "₹ 1,299" or 1299; None when there is none."""
    if not s:
        return None
    m = re.search(r"\d[\d,]*(?:\.\d+)?", s)
    if not m:
        return None
    try:
        v = float(m.group(0).replace(",", ""))
    except ValueError:
        return None
    return int(round(v)) if v > 0 else None


# ---------------------------------------------------------------- what each listing is

def _words(s: str) -> str:
    return " " + re.sub(r"[^a-z0-9]+", " ", s.lower()) + " "


def _has(text: str, *phrases: str) -> bool:
    return any(f" {p} " in text for p in phrases)


#: Listings the app cannot show or try on: kept out of the shop.
_SKIP = [
    "kid", "kids", "boy", "boys", "girl", "girls", "infant", "infants", "baby", "babies", "toddler", "newborn",
    "bra", "bras", "brief", "briefs", "trunk", "trunks", "boxer", "boxers", "panty", "panties", "lingerie", "innerwear",
    "thermal", "thermals", "shapewear", "nightwear", "night suit", "nightdress", "nighty", "pyjama", "pyjamas", "pajama", "pajamas",
    "sleepwear", "socks", "sock", "stockings", "saree", "sarees", "sari", "lehenga", "dupatta", "salwar", "churidar", "dhoti",
    "swimwear", "swimsuit", "bikini", "sunglasses", "perfume", "deodorant", "backpack", "wallet", "wallets", "mask", "necktie", "neck tie", "bow tie",
    "cufflinks", "keychain", "umbrella", "smartwatch", "fitness band", "laptop", "trolley", "luggage", "suitcase",
]

#: (phrases in the title, category, style), checked in order: shoes and accessories first (a
#: "shirt" in "sweatshirt" or "t shirt" is handled by the word list), then outer layers, dresses,
#: bottoms, tops.
_RULES: list[tuple[tuple[str, ...], str, str]] = [
    (("sneakers", "sneaker", "running shoes", "sports shoes", "casual shoes", "trainers", "walking shoes", "training shoes"), "shoes", "sneakers"),
    (("boots", "boot", "chelsea"), "shoes", "boots"),
    (("heels", "heel", "pumps", "stilettos", "wedges"), "shoes", "heels"),
    (("sandals", "sandal", "flip flops", "flipflops", "sliders", "slides", "slippers", "floaters", "kolhapuri"), "shoes", "sandals"),
    (("loafers", "loafer", "moccasins", "flats", "ballerinas", "mules", "derby", "oxfords", "oxford", "brogues", "formal shoes", "slip ons", "juttis", "mojaris", "shoes"), "shoes", "loafers"),
    (("handbag", "handbags", "tote", "totes", "sling bag", "sling", "clutch", "clutches", "shoulder bag", "satchel", "hobo", "bag", "bags"), "accessory", "bag"),
    (("belt", "belts"), "accessory", "belt"),
    (("scarf", "scarves", "stole", "stoles", "muffler", "shawl"), "accessory", "scarf"),
    (("hat", "hats", "cap", "caps", "beanie", "fedora"), "accessory", "hat"),
    (("jewellery set", "jewelry set", "necklace set"), "accessory", "jewellery"),
    (("necklace", "necklaces", "pendant", "chain", "choker", "mangalsutra"), "accessory", "necklace"),
    (("earrings", "earring", "jhumka", "jhumkas", "studs", "hoops", "ear cuff"), "accessory", "earrings"),
    (("bracelet", "bracelets", "bangle", "bangles", "kada", "cuff bracelet"), "accessory", "bracelet"),
    (("anklet", "anklets", "payal"), "accessory", "anklet"),
    (("watch", "watches"), "accessory", "watch"),
    (("ring", "rings"), "accessory", "ring"),
    (("blazer", "blazers", "suit jacket"), "outer", "blazer"),
    (("overcoat", "trench", "coat", "coats", "parka"), "outer", "coat"),
    (("shacket", "overshirt", "overshirts"), "outer", "overshirt"),
    (("cardigan", "cardigans", "shrug", "shrugs"), "outer", "cardigan"),
    (("jacket", "jackets", "bomber", "puffer", "windcheater", "gilet"), "outer", "jacket"),
    (("jumpsuit", "jumpsuits", "playsuit", "playsuits", "dungaree", "dungarees", "romper"), "dress", "jumpsuit"),
    (("dress", "dresses", "gown", "gowns", "maxi"), "dress", "dress"),
    (("jeans", "jean", "jeggings"), "bottom", "jeans"),
    (("chinos", "chino"), "bottom", "chinos"),
    (("joggers", "jogger", "track pants", "trackpants", "sweatpants", "track pant"), "bottom", "joggers"),
    (("skirt", "skirts", "skort"), "bottom", "skirt"),
    (("shorts", "bermuda", "bermudas"), "bottom", "shorts"),
    (("trousers", "trouser", "pants", "pant", "slacks", "cargo", "cargos", "palazzo", "palazzos", "culottes", "leggings"), "bottom", "trousers"),
    (("hoodie", "hoodies", "hooded sweatshirt", "hooded"), "top", "hoodie"),
    (("sweater", "sweaters", "sweatshirt", "sweatshirts", "pullover", "jumper", "knit top"), "top", "sweater"),
    (("polo", "polos"), "top", "polo"),
    (("tube top", "bandeau", "bandeau top", "strapless top", "tube"), "top", "tube top"),
    (("tank top", "tank", "cami", "camisole top", "vest top", "spaghetti"), "top", "tank"),
    (("t shirt", "t shirts", "tshirt", "tshirts", "tee", "tees"), "top", "tee"),
    (("kurta", "kurtas", "kurti", "kurtis"), "top", "kurta"),
    (("shirt", "shirts"), "top", "shirt"),
    (("blouse", "blouses", "top", "tops", "tunic", "tunics", "crop top", "peplum", "bodysuit"), "top", "blouse"),
]


def _named_last(text: str) -> tuple[str, str] | None:
    """The kind named last in [text] (a product is named at the end: "chain strap sling bag",
    "cap sleeve top", "shirt dress"); at the same place the longer phrase wins ("track pants")."""
    best, best_at = None, (-1, 0)
    for phrases, cat, style in _RULES:
        for ph in phrases:
            at = text.rfind(f" {ph} ")
            if at < 0:
                continue
            key = (at + len(ph), len(ph))
            if key > best_at:
                best, best_at = (cat, style), key
    return best


def classify(title: str, category: str | None = None) -> tuple[str, str] | None:
    """(category, style) of a listing, in the app's own words; None when it is not something the
    app can show (or is something it should not: innerwear, kids' clothes, sarees...). The
    product is named in the title's first part, before "with ...", "for ..." or the shop's own
    words after "|" or " - "; the shop's category path is the fallback."""
    full = _words(title)
    if any(_has(_words(title + " " + (category or "")), w) for w in _SKIP):
        return None
    head = re.split(r"\s+(?:with|for|and|&)\s+|\s*\|\s*|\s+[-–—]\s+", title.lower())[0]
    for text in (_words(head), full, _words(category or "")):
        kind = _named_last(text)
        if kind is None:
            continue
        cat, style = kind
        if style == "tee" and _has(full, "polo"):
            return (cat, "polo")  # ("polo t-shirt": a polo)
        if style == "tee" and _has(full, "full sleeve", "full sleeves", "long sleeve", "long sleeves"):
            return (cat, "long sleeve")
        return kind
    return None


#: Colour words in feeds and titles -> the app's colour names (engine/colors.dart), longest first.
_COLOURS: list[tuple[str, str]] = [
    ("off white", "Cream"), ("light grey", "Light grey"), ("light gray", "Light grey"), ("navy blue", "Navy"), ("dark blue", "Navy"),
    ("light blue", "Light blue"), ("sky blue", "Light blue"), ("powder blue", "Light blue"), ("baby blue", "Light blue"),
    ("royal blue", "Blue"), ("mid blue", "Denim"), ("bottle green", "Green"), ("sea green", "Green"), ("olive green", "Olive"),
    ("dusty pink", "Blush"), ("coffee brown", "Brown"), ("charcoal grey", "Charcoal"), ("charcoal gray", "Charcoal"),
    ("black", "Black"), ("charcoal", "Charcoal"), ("grey", "Grey"), ("gray", "Grey"), ("melange", "Grey"), ("silver", "Light grey"),
    ("white", "White"), ("ivory", "Cream"), ("cream", "Cream"), ("beige", "Beige"), ("nude", "Beige"), ("khaki", "Beige"),
    ("taupe", "Beige"), ("sand", "Beige"), ("camel", "Camel"), ("tan", "Camel"), ("gold", "Mustard"), ("golden", "Mustard"),
    ("brown", "Brown"), ("coffee", "Brown"), ("chocolate", "Brown"), ("navy", "Navy"), ("denim", "Denim"), ("indigo", "Denim"),
    ("blue", "Blue"), ("cobalt", "Blue"), ("teal", "Teal"), ("turquoise", "Teal"), ("aqua", "Teal"), ("green", "Green"),
    ("emerald", "Green"), ("olive", "Olive"), ("mint", "Mint"), ("yellow", "Yellow"), ("lemon", "Yellow"), ("mustard", "Mustard"),
    ("orange", "Orange"), ("coral", "Orange"), ("rust", "Rust"), ("copper", "Rust"), ("terracotta", "Rust"), ("red", "Red"),
    ("maroon", "Burgundy"), ("burgundy", "Burgundy"), ("wine", "Burgundy"), ("pink", "Pink"), ("fuchsia", "Pink"),
    ("magenta", "Pink"), ("peach", "Blush"), ("blush", "Blush"), ("rose", "Blush"), ("lavender", "Lavender"), ("lilac", "Lavender"),
    ("mauve", "Lavender"), ("purple", "Purple"), ("violet", "Purple"), ("plum", "Purple"),
]

_HEX = {
    "Black": "#1c1c1f", "Charcoal": "#3d3f45", "Grey": "#8c8f96", "Light grey": "#c9cbd0", "White": "#f6f6f4", "Cream": "#efe6d2",
    "Beige": "#cdbb9c", "Camel": "#b38b5d", "Brown": "#6e4a2f", "Navy": "#23304f", "Denim": "#4c6a92", "Light blue": "#9cc6e4",
    "Blue": "#2f5fd0", "Teal": "#1f7a7a", "Green": "#2e8b57", "Olive": "#6b7a55", "Mint": "#a8dcc0", "Yellow": "#f2d544",
    "Mustard": "#c9a227", "Orange": "#f08a24", "Rust": "#b5562f", "Red": "#d1302b", "Burgundy": "#7a1f33", "Pink": "#ec8fb4",
    "Blush": "#e8b8b0", "Lavender": "#b9a8e0", "Purple": "#5d3a9b",
}


def colour_of(colour: str | None, title: str) -> tuple[str, str] | None:
    """(name, hex) of a listing's main colour, from its colour field, else its title."""
    for text in (colour, title):
        if not text:
            continue
        t = _words(text)
        best, best_at = None, (len(t), 0)
        for word, name in _COLOURS:
            at = t.find(f" {word} ")
            if at >= 0 and (at, -len(word)) < best_at:
                best, best_at = name, (at, -len(word))
        if best:
            return (best, _HEX[best])
    return None


#: When each style is worn (the app's occasions) and how warm it is (1 light, 2 a layer, 3 a coat).
_WEAR: dict[str, tuple[list[str], int]] = {
    "tee": (["Casual", "Weekend"], 1), "long sleeve": (["Casual", "Weekend"], 1), "polo": (["Casual", "Weekend", "Office"], 1),
    "shirt": (["Office", "Casual", "Evenings out"], 1), "blouse": (["Office", "Evenings out", "Casual"], 1),
    "sweater": (["Casual", "Office", "Travel"], 2), "tank": (["Casual", "Weekend"], 1), "tube top": (["Evenings out", "Weekend"], 1),
    "hoodie": (["Casual", "Weekend", "Travel"], 2), "kurta": (["Office", "Casual", "Evenings out"], 1),
    "jeans": (["Casual", "Weekend", "Evenings out"], 1), "chinos": (["Office", "Casual"], 1), "trousers": (["Office", "Evenings out"], 1),
    "skirt": (["Office", "Evenings out", "Weekend"], 1), "shorts": (["Casual", "Weekend"], 1), "joggers": (["Casual", "Travel", "Weekend"], 1),
    "dress": (["Evenings out", "Weekend", "Office"], 1), "jumpsuit": (["Evenings out", "Weekend"], 1),
    "jacket": (["Casual", "Travel", "Weekend"], 2), "overshirt": (["Casual", "Weekend"], 2), "blazer": (["Office", "Evenings out"], 2),
    "cardigan": (["Office", "Casual"], 2), "coat": (["Office", "Travel"], 3),
    "sneakers": (["Casual", "Weekend", "Travel"], 1), "loafers": (["Office", "Casual", "Evenings out"], 1),
    "boots": (["Casual", "Evenings out", "Travel"], 1), "sandals": (["Casual", "Weekend"], 1), "heels": (["Evenings out", "Office"], 1),
}


def _wear(style: str, category: str) -> tuple[list[str], int]:
    if style in _WEAR:
        return _WEAR[style]
    return (["Casual", "Weekend", "Evenings out", "Office"] if category == "accessory" else ["Casual"], 1)


# ---------------------------------------------------------------- one listing -> one product

def _slug(s: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")


def _out_of_stock(v: str | None) -> bool:
    if not v:
        return False
    v = v.strip().lower()
    return v in ("out of stock", "outofstock", "out_of_stock", "false", "0", "no", "sold out", "discontinued") or "outofstock" in _norm_key(v)


def tracked_link(url: str, template: str | None, env: dict[str, str]) -> str:
    """The product link to send people to: as the feed gives it (networks' feeds carry their
    tracking already), or wrapped in the store's link template ("{url}" is the product link,
    encoded; "{env:NAME}" a value from the environment, such as an affiliate id)."""
    if not template:
        return url
    out = template.replace("{url}", urllib.parse.quote(url, safe=""))
    return re.sub(r"\{env:([A-Z0-9_]+)\}", lambda m: urllib.parse.quote(env.get(m.group(1), ""), safe=""), out)


def make_product(rec: dict[str, str], store: dict, env: dict[str, str]) -> tuple[dict | None, str]:
    """The app's product for one listing, or None and why it was left out."""
    fields = store.get("fields") or {}
    title = (field(rec, "title", fields) or "").strip()
    if not title:
        return None, "no title"
    title = re.sub(r"\s+", " ", title)
    brand = (field(rec, "brand", fields) or "").strip()
    if brand and brand.lower() not in title.lower():
        title = f"{brand} {title}"
    if _out_of_stock(field(rec, "availability", fields)):
        return None, "out of stock"
    category_text = " ".join(x for x in (field(rec, "category", fields), field(rec, "gender", fields)) if x)
    kind = classify(title, category_text)
    if kind is None:
        return None, "not something the app shows"
    category, style = kind
    sale, listed, mrp = (parse_price(field(rec, k, fields)) for k in ("sale_price", "price", "mrp"))
    price = sale or listed or mrp
    if not price:
        return None, "no price"
    was = max(x for x in (listed, mrp, 0) if x is not None)
    was = was if was > price else None
    url = (field(rec, "url", fields) or "").strip()
    image = (field(rec, "image", fields) or "").strip()
    if not url.startswith(("http://", "https://")):
        return None, "no link"
    if not image.startswith(("http://", "https://")):
        return None, "no picture"
    colour = colour_of(field(rec, "colour", fields), title)
    if colour is None:
        return None, "colour not known"
    occasions, warmth = _wear(style, category)
    sku = field(rec, "id", fields) or hashlib.sha1(url.encode()).hexdigest()[:12]
    product = OrderedDict(
        id=f"{_slug(store['name'])}-{_slug(sku)}"[:80],
        title=title[:90],
        style=style,
        category=category,
        colour={"name": colour[0], "hex": colour[1]},
        warmth=warmth,
        occasions=occasions,
        offers=[{"store": store["name"], "price": price, "url": tracked_link(url, store.get("link_template"), env), "delivery": store.get("delivery", "")}],
        image=image.replace("http://", "https://", 1) if store.get("https_images", True) else image,
    )
    if was:
        product["wasPrice"] = was
    return product, "kept"


# ---------------------------------------------------------------- the whole feed

def _fetch(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "FittedFeedBuilder/1.0", "Accept-Encoding": "gzip"})
    with urllib.request.urlopen(req, timeout=120) as r:
        data = r.read()
        if r.headers.get("Content-Encoding") == "gzip":
            data = gzip.decompress(data)
        return data


def _balanced(products: list[dict], limit: int) -> list[dict]:
    """Up to [limit] products, taken in turn from each category so one kind does not crowd out
    the rest (a feed of 5,000 tees and 50 skirts still gives the shop some skirts)."""
    by_cat: "OrderedDict[str, list[dict]]" = OrderedDict()
    for p in products:
        by_cat.setdefault(p["category"], []).append(p)
    out: list[dict] = []
    queues = [list(v) for v in by_cat.values()]
    while len(out) < limit and any(queues):
        for q in queues:
            if q and len(out) < limit:
                out.append(q.pop(0))
    return out


def build_catalog(config: dict, env: dict[str, str], fetch: Callable[[str], bytes] = _fetch, log: Callable[[str], None] = print) -> dict:
    products: list[dict] = []
    stores: dict[str, dict] = {}
    seen: set[str] = set()
    for store in config.get("stores", []):
        name = store["name"]
        url = env.get(store.get("feed_url_env", ""), "").strip() or store.get("feed_url", "")
        if not url:
            log(f"{name}: skipped — set {store.get('feed_url_env')} to its product feed address")
            continue
        try:
            records = read_records(fetch(url))
        except Exception as e:  # a store whose feed fails does not stop the others
            log(f"{name}: could not read its feed ({type(e).__name__}: {e})")
            continue
        why: Counter = Counter()
        kept: list[dict] = []
        for rec in records:
            p, reason = make_product(rec, store, env)
            why[reason] += 1
            if p is None or p["id"] in seen:
                continue
            seen.add(p["id"])
            kept.append(p)
        kept = _balanced(kept, int(store.get("max_products", config.get("max_products_per_store", 400))))
        products.extend(kept)
        stores[name] = {"affiliate": "", "tag": "", "delivery": store.get("delivery", "")}
        left = ", ".join(f"{n} {r}" for r, n in why.most_common() if r != "kept") or "none"
        log(f"{name}: {len(records)} listings, {len(kept)} kept (left out: {left})")
    return {
        "version": 1,
        "currency": config.get("currency", "INR"),
        "updated": _dt.date.today().isoformat(),
        "stores": stores,
        "products": products,
    }


def main(argv: Iterable[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--config", default=os.path.join(os.path.dirname(__file__), "sources.json"))
    ap.add_argument("--out", required=True)
    args = ap.parse_args(list(argv) if argv is not None else None)
    with open(args.config, encoding="utf-8") as f:
        config = json.load(f)
    catalog = build_catalog(config, dict(os.environ))
    if not catalog["products"]:
        print("No products from any store: nothing written (the last published feed stays).", file=sys.stderr)
        return 2
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(catalog, f, ensure_ascii=False, separators=(",", ":"))
    print(f"Wrote {len(catalog['products'])} products from {len(catalog['stores'])} stores to {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
