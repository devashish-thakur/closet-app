"""Tests for build_feed.py. Run: python3 -m unittest discover -s tool/feed

The sample feeds below are made up, in the formats affiliate networks hand out (Google Shopping
RSS, CSV, YML, nested JSON); they are not downloads from the stores.
"""

import gzip
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import build_feed as bf  # noqa: E402

GOOGLE_XML = b"""<?xml version="1.0"?>
<rss xmlns:g="http://base.google.com/ns/1.0" version="2.0"><channel>
<item><g:id>MYN-1</g:id><title>Men Navy Blue Solid Round Neck T-shirt</title><g:brand>Roadster</g:brand>
  <link>https://track.example/myntra/1</link><g:image_link>http://img.example/1.jpg</g:image_link>
  <g:price>999.00 INR</g:price><g:sale_price>549.00 INR</g:sale_price><g:availability>in stock</g:availability>
  <g:product_type>Apparel &gt; Men &gt; Tshirts</g:product_type></item>
<item><g:id>MYN-2</g:id><title>Women Floral Print Fit and Flare Dress</title><g:brand>Sassafras</g:brand><g:color>Peach</g:color>
  <link>https://track.example/myntra/2</link><g:image_link>https://img.example/2.jpg</g:image_link><g:price>1,499.00 INR</g:price></item>
<item><g:id>MYN-3</g:id><title>Boys Printed T-shirt</title><link>https://track.example/myntra/3</link>
  <g:image_link>https://img.example/3.jpg</g:image_link><g:price>399 INR</g:price><g:color>Red</g:color></item>
<item><g:id>MYN-4</g:id><title>Women Padded Bra</title><link>https://track.example/myntra/4</link>
  <g:image_link>https://img.example/4.jpg</g:image_link><g:price>699 INR</g:price><g:color>Black</g:color></item>
<item><g:id>MYN-5</g:id><title>Men White Polo T-shirt</title><link>https://track.example/myntra/5</link>
  <g:image_link>https://img.example/5.jpg</g:image_link><g:price>799 INR</g:price><g:availability>out of stock</g:availability></item>
<item><g:id>MYN-6</g:id><title>Women Black Cap Sleeve Top</title><link>https://track.example/myntra/6</link>
  <g:image_link>https://img.example/6.jpg</g:image_link><g:price>599 INR</g:price></item>
<item><g:id>MYN-7</g:id><title>Unisex Tie-Dye Oversized T-shirt</title><g:color>Lavender</g:color><link>https://track.example/myntra/7</link>
  <g:image_link>https://img.example/7.jpg</g:image_link><g:price>699 INR</g:price></item>
<item><g:id>MYN-8</g:id><title>Tan Chain Strap Sling Bag</title><link>https://track.example/myntra/8</link>
  <g:image_link>https://img.example/8.jpg</g:image_link><g:price>1299 INR</g:price></item>
<item><g:id>MYN-9</g:id><title>Men Olive Polo T-shirt</title><link>https://track.example/myntra/9</link>
  <g:image_link>https://img.example/9.jpg</g:image_link><g:price>899 INR</g:price></item>
<item><g:id>MYN-10</g:id><title>Women Red Banarasi Saree</title><link>https://track.example/myntra/10</link>
  <g:image_link>https://img.example/10.jpg</g:image_link><g:price>2999 INR</g:price></item>
</channel></rss>"""

AJIO_CSV = (
    "product_name,brand,mrp,selling_price,image_url,deeplink,colour,category\n"
    'Black & White Striped Shirt,Netplay,1499,899,https://img.example/a1.jpg,https://track.example/ajio/a1,,Men > Shirts\n'
    'Slim Fit Jeans with Belt,Lee Cooper,"2,999","1,799",https://img.example/a2.jpg,https://track.example/ajio/a2,Mid Blue,Men > Jeans\n'
    'Women Track Pants,DNMX,999,499,https://img.example/a3.jpg,https://track.example/ajio/a3,Grey Melange,Women > Joggers\n'
    'Gold-Plated Jhumka Earrings,Ajio Jewels,799,399,https://img.example/a4.jpg,https://track.example/ajio/a4,Gold,Women > Jewellery\n'
    'Printed Cotton Kurta,Avaasa,1299,649,https://img.example/a5.jpg,https://track.example/ajio/a5,,Women > Kurtas\n'
).encode()

YML = b"""<?xml version="1.0" encoding="UTF-8"?>
<yml_catalog><shop><offers>
<offer id="FK-1" available="true"><url>https://track.example/fk/1</url><price>749</price><oldprice>1999</oldprice>
  <picture>https://img.example/f1.jpg</picture><name>Men Regular Fit Solid Casual Shirt</name><vendor>Highlander</vendor>
  <param name="Color">Olive</param></offer>
<offer id="FK-2" available="false"><url>https://track.example/fk/2</url><price>499</price>
  <picture>https://img.example/f2.jpg</picture><name>Women Black Leggings</name></offer>
<offer id="FK-3" available="true"><url>https://track.example/fk/3</url><price>1299</price>
  <picture>https://img.example/f3.jpg</picture><name>Running Shoes For Men</name><vendor>Asian</vendor><param name="Color">White</param></offer>
</offers></shop></yml_catalog>"""

NESTED_JSON = json.dumps({
    "products": [
        {"productBaseInfoV1": {
            "productId": "TSHG123", "title": "Solid Men Round Neck Black T-Shirt", "productBrand": "Allen Solly",
            "maximumRetailPrice": {"amount": 1299.0, "currency": "INR"}, "flipkartSpecialPrice": {"amount": 649.0, "currency": "INR"},
            "imageUrls": {"200x200": "https://img.example/s.jpg", "800x800": "https://img.example/l.jpg"},
            "productUrl": "https://track.example/fk/TSHG123", "inStock": True, "attributes": {"color": "Black"}}},
        {"productBaseInfoV1": {
            "productId": "JNS9", "title": "Slim Men Blue Jeans", "productBrand": "Levi's",
            "maximumRetailPrice": {"amount": 2999.0}, "flipkartSpecialPrice": {"amount": 1999.0},
            "imageUrls": {"800x800": "https://img.example/j.jpg"}, "productUrl": "https://track.example/fk/JNS9", "inStock": False}},
    ],
    "nextUrl": "https://feeds.example/next",
}).encode()


class ReadingFeeds(unittest.TestCase):
    def test_formats(self):
        self.assertEqual(len(bf.read_records(GOOGLE_XML)), 10)
        self.assertEqual(len(bf.read_records(AJIO_CSV)), 5)
        self.assertEqual(len(bf.read_records(YML)), 3)
        self.assertEqual(len(bf.read_records(NESTED_JSON)), 2)
        self.assertEqual(len(bf.read_records(gzip.compress(AJIO_CSV))), 5)
        tsv = AJIO_CSV.decode().replace(",", "\t").encode()
        self.assertEqual(len(bf.read_records(tsv)), 5)

    def test_fields(self):
        g = bf.read_records(GOOGLE_XML)[0]
        self.assertEqual(bf.field(g, "id"), "MYN-1")
        self.assertEqual(bf.field(g, "image"), "http://img.example/1.jpg")
        y = bf.read_records(YML)[0]
        self.assertEqual(bf.field(y, "id"), "FK-1")
        self.assertEqual(bf.field(y, "colour"), "Olive")
        j = bf.read_records(NESTED_JSON)[0]
        self.assertEqual(bf.field(j, "image"), "https://img.example/l.jpg")  # the large picture
        self.assertEqual(bf.parse_price(bf.field(j, "mrp")), 1299)
        self.assertEqual(bf.parse_price(bf.field(j, "sale_price")), 649)

    def test_prices(self):
        for text, want in [("1,299.00 INR", 1299), ("INR 1299", 1299), ("₹ 1,299", 1299), ("549", 549), ("", None), ("free", None)]:
            self.assertEqual(bf.parse_price(text), want, text)


class Classifying(unittest.TestCase):
    def test_what_each_listing_is(self):
        cases = {
            "Men Navy Blue Solid Round Neck T-shirt": ("top", "tee"),
            "Men White Polo T-shirt": ("top", "polo"),
            "Men Full Sleeve T-shirt": ("top", "long sleeve"),
            "Women Black Cap Sleeve Top": ("top", "blouse"),
            "Unisex Tie-Dye Oversized T-shirt": ("top", "tee"),
            "Tan Chain Strap Sling Bag": ("accessory", "bag"),
            "Slim Fit Jeans with Belt": ("bottom", "jeans"),
            "Women Track Pants": ("bottom", "joggers"),
            "Women Shirt Dress": ("dress", "dress"),
            "Men Formal Dress Shirt": ("top", "shirt"),
            "Men Hooded Sweatshirt": ("top", "hoodie"),
            "Men Crew Neck Sweatshirt": ("top", "sweater"),
            "Running Shoes For Men": ("shoes", "sneakers"),
            "Women Block Heels": ("shoes", "heels"),
            "Gold-Plated Jhumka Earrings": ("accessory", "earrings"),
            "Men Denim Jacket": ("outer", "jacket"),
            "Women Ribbed Bandeau Top": ("top", "tube top"),
            "Printed Cotton Kurta": ("top", "kurta"),
            "Men French Cuff Shirt": ("top", "shirt"),
        }
        for title, want in cases.items():
            self.assertEqual(bf.classify(title), want, title)

    def test_left_out(self):
        for title in ["Boys Printed T-shirt", "Women Padded Bra", "Women Red Banarasi Saree", "Men Cotton Briefs (Pack of 3)",
                      "Unisex Black Backpack", "Men Silk Necktie", "Women Night Suit", "Ankle Length Socks", "Scented Candle"]:
            self.assertIsNone(bf.classify(title), title)
        # what the shop's category says counts too
        self.assertIsNone(bf.classify("Printed T-shirt", "Kids > Boys > Tshirts"))
        self.assertEqual(bf.classify("Regular Fit", "Men > Jeans"), ("bottom", "jeans"))

    def test_colours(self):
        self.assertEqual(bf.colour_of("Navy Blue", "x"), ("Navy", "#23304f"))
        self.assertEqual(bf.colour_of(None, "Men White & Navy Striped Shirt")[0], "White")  # the first named
        self.assertEqual(bf.colour_of("Mid Blue", "Jeans")[0], "Denim")
        self.assertEqual(bf.colour_of("Grey Melange", "x")[0], "Grey")
        self.assertEqual(bf.colour_of(None, "Women Sandals")[0] if bf.colour_of(None, "Women Sandals") else None, None)  # (sand-als)
        self.assertIsNone(bf.colour_of(None, "Printed Cotton Kurta"))


class Building(unittest.TestCase):
    CONFIG = {
        "currency": "INR",
        "stores": [
            {"name": "Myntra", "feed_url_env": "MYNTRA_FEED_URL", "delivery": "Free delivery over ₹299"},
            {"name": "Ajio", "feed_url_env": "AJIO_FEED_URL"},
            {"name": "Flipkart", "feed_url_env": "FLIPKART_FEED_URL"},
            {"name": "Amazon", "feed_url_env": "AMAZON_FEED_URL"},
        ],
    }
    ENV = {"MYNTRA_FEED_URL": "https://feeds.example/myntra.xml", "AJIO_FEED_URL": "https://feeds.example/ajio.csv",
           "FLIPKART_FEED_URL": "https://feeds.example/flipkart.yml"}
    FILES = {"https://feeds.example/myntra.xml": GOOGLE_XML, "https://feeds.example/ajio.csv": AJIO_CSV,
             "https://feeds.example/flipkart.yml": YML}

    def build(self, env=None, files=None, config=None):
        logs = []
        files = self.FILES if files is None else files

        def fetch(url):
            if url not in files:
                raise OSError("unreachable")
            return files[url]

        cat = bf.build_catalog(config or self.CONFIG, self.ENV if env is None else env, fetch, logs.append)
        return cat, logs

    def test_catalog(self):
        cat, logs = self.build()
        ids = [p["id"] for p in cat["products"]]
        self.assertEqual(cat["currency"], "INR")
        self.assertEqual(sorted(cat["stores"]), ["Ajio", "Flipkart", "Myntra"])
        # kept: what the app shows, in stock, with a colour; left out: kids, bra, saree, out of stock, no colour
        self.assertIn("myntra-myn-1", ids)
        for gone in ["myntra-myn-3", "myntra-myn-4", "myntra-myn-5", "myntra-myn-10", "flipkart-fk-2"]:
            self.assertNotIn(gone, ids)
        tee = next(p for p in cat["products"] if p["id"] == "myntra-myn-1")
        self.assertEqual(tee["title"], "Roadster Men Navy Blue Solid Round Neck T-shirt")
        self.assertEqual((tee["category"], tee["style"], tee["colour"]["name"]), ("top", "tee", "Navy"))
        self.assertEqual(tee["offers"], [{"store": "Myntra", "price": 549, "url": "https://track.example/myntra/1", "delivery": "Free delivery over ₹299"}])
        self.assertEqual(tee["wasPrice"], 999)
        self.assertEqual(tee["image"], "https://img.example/1.jpg")  # (pictures over https)
        shirt = next(p for p in cat["products"] if p["id"] == "flipkart-fk-1")
        self.assertEqual((shirt["offers"][0]["price"], shirt["wasPrice"], shirt["colour"]["name"]), (749, 1999, "Olive"))
        # every store says what it kept and left out; a store with no feed address is named
        self.assertTrue(any(line.startswith("Amazon: skipped") for line in logs))
        self.assertTrue(any(line.startswith("Myntra: 10 listings") for line in logs))
        # the fields the app reads (models.dart Product.fromJson)
        for p in cat["products"]:
            self.assertTrue({"id", "title", "style", "category", "colour", "warmth", "occasions", "offers", "image"} <= set(p))
            self.assertIn(p["category"], ["top", "bottom", "dress", "outer", "shoes", "accessory"])

    def test_a_failing_store_does_not_stop_the_rest(self):
        files = dict(self.FILES)
        del files["https://feeds.example/ajio.csv"]
        cat, logs = self.build(files=files)
        self.assertEqual(sorted(cat["stores"]), ["Flipkart", "Myntra"])
        self.assertTrue(any("Ajio: could not read" in line for line in logs))

    def test_one_kind_does_not_crowd_out_the_rest(self):
        tees = "".join(
            f"<item><g:id>T{i}</g:id><title>Men Black T-shirt {i}</title><link>https://t.example/{i}</link>"
            f"<g:image_link>https://i.example/{i}.jpg</g:image_link><g:price>499 INR</g:price></item>" for i in range(50))
        skirt = ("<item><g:id>S1</g:id><title>Women Beige Midi Skirt</title><link>https://t.example/s</link>"
                 "<g:image_link>https://i.example/s.jpg</g:image_link><g:price>899 INR</g:price></item>")
        xml = f'<rss xmlns:g="http://base.google.com/ns/1.0"><channel>{tees}{skirt}</channel></rss>'.encode()
        config = {"stores": [{"name": "Myntra", "feed_url_env": "M", "max_products": 10}]}
        cat, _ = self.build(env={"M": "https://f/m"}, files={"https://f/m": xml}, config=config)
        self.assertEqual(len(cat["products"]), 10)
        self.assertIn("bottom", [p["category"] for p in cat["products"]])

    def test_link_template(self):
        link = bf.tracked_link("https://www.myntra.com/tshirts/1?x=1", "https://go.example/?id={env:AFF}&url={url}", {"AFF": "abc 1"})
        self.assertEqual(link, "https://go.example/?id=abc%201&url=https%3A%2F%2Fwww.myntra.com%2Ftshirts%2F1%3Fx%3D1")
        self.assertEqual(bf.tracked_link("https://a.example/1", None, {}), "https://a.example/1")

    def test_nothing_written_without_products(self):
        with tempfile.TemporaryDirectory() as d:
            cfg = os.path.join(d, "sources.json")
            with open(cfg, "w") as f:
                json.dump({"stores": [{"name": "Myntra", "feed_url_env": "NOT_SET_ANYWHERE_123"}]}, f)
            out = os.path.join(d, "site", "catalog.json")
            self.assertEqual(bf.main(["--config", cfg, "--out", out]), 2)
            self.assertFalse(os.path.exists(out))

    def test_sample_for_the_app(self):
        """The feed built from these samples is the one the app's own test reads
        (test/fixtures/feed_sample.json), so both sides agree on the format."""
        cat, _ = self.build()
        cat["updated"] = "2026-12-04"
        path = os.path.join(os.path.dirname(__file__), "..", "..", "test", "fixtures", "feed_sample.json")
        if os.environ.get("WRITE_SAMPLE"):
            with open(path, "w", encoding="utf-8") as f:
                json.dump(cat, f, ensure_ascii=False, indent=1)
        with open(path, encoding="utf-8") as f:
            self.assertEqual(json.load(f), json.loads(json.dumps(cat, ensure_ascii=False)))


if __name__ == "__main__":
    unittest.main()
