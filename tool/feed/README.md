# Real products in the shop

The app's Shop tab reads a product feed (`catalog.json`). Built without one, it shows a made-up
sample (`assets/catalog.json`). This folder turns the stores' own product listings into that feed
once a day.

## How it works

1. **The stores' listings come from affiliate networks.** Myntra, Ajio, Flipkart and Amazon do not
   let apps read their catalogues. Once a network approves you for a store's affiliate programme,
   it gives you that store's **product feed**: a private address of a file (CSV/TSV, XML or JSON)
   listing the products, each with its price, picture and a tracked link that earns you the
   commission.
2. **`build_feed.py`** downloads each store's file and turns it into the app's feed:
   - It keeps clothes, shoes, bags and jewellery the app can show.
   - It leaves out innerwear, kids' clothes, sarees and products that are out of stock.
   - It works out what each product is (tee, jeans, earrings…) and its colour from the title.
   - It caps each store at 400 products, spread across kinds.
3. **`.github/workflows/feed.yml`** runs the builder every night and publishes the result on the
   repository's GitHub Pages, next to Fitted's website and privacy policy (`website/`, see its
   README). The app built with `FEED_URL` set to that address shows those products. Prices
   refresh daily, and price-drop alerts follow them. A night the stores give nothing keeps the
   feed published last.

## Setting it up

1. **Join an affiliate network and apply to each store's programme.**
   - Cuelinks and Admitad list Myntra, Ajio and Flipkart. Approval and terms are theirs to give.
   - Amazon is different (see "What is not done yet").
2. **Copy each store's product feed address** from the network's dashboard. It is usually under
   the programme's "Product feed", "Data feed" or "Feeds". Not every programme offers one.
3. **Put the repository on GitHub**, then add the addresses as secrets under *Settings → Secrets and
   variables → Actions*:
   - `MYNTRA_FEED_URL`
   - `AJIO_FEED_URL`
   - `FLIPKART_FEED_URL`
   - `AMAZON_FEED_URL`

   A store you leave out is skipped.
4. **Turn on GitHub Pages:** *Settings → Pages → Source: GitHub Actions*.
5. **Run the feed once:** *Actions → feed → Run workflow*. Its log says, per store, how many
   listings it read, how many it kept, and why the rest were left out.
6. **Point the app at the feed.** Add a repository *variable* (not a secret) named `FEED_URL`,
   set to `https://<owner>.github.io/<repo>/catalog.json`. The next app build (`build.yml`) uses
   it. Anyone can also paste a feed address in the app under *Profile → Settings → Product feed*.

To try a feed on your own computer:

```bash
MYNTRA_FEED_URL='https://…' python3 tool/feed/build_feed.py --out /tmp/catalog.json
```

## If a store's file uses other column names

The builder recognises the common names: Google Shopping's `g:id`, `title`, `link`,
`g:image_link`, `g:price` and `g:sale_price`, as well as `product_name`, `mrp`, `selling_price`,
`deeplink` and `image_url`. If a store's file names a column differently, map it in
`sources.json`:

```json
{ "name": "Ajio", "feed_url_env": "AJIO_FEED_URL", "fields": { "url": "tracking_url", "image": "img_large" } }
```

The fields that can be mapped are `id`, `title`, `brand`, `sale_price`, `price`, `mrp`, `image`,
`url`, `colour`, `category`, `gender` and `availability`.

If the feed's links are not tracked already, wrap them with a `link_template`. In it, `{url}` is
the product link, encoded, and `{env:NAME}` is a secret:

```json
"link_template": "https://…/redirect?id={env:CUELINKS_ID}&url={url}"
```

## What is not done yet

- **Tested on sample files only.** No real store feed could be downloaded while this was built, so
  it has only been tested on made-up files in those formats (`test_build_feed.py`). The first real
  run's log shows what each store's file looks like. A column it misses can be mapped as shown
  above.
- **Amazon.** Amazon does not hand out product files. Its product API (PA-API 5.0) was retired in
  2026 for the **Creators API**, which needs an Associates account with recent sales and its own
  keys. A connector for it is not built: its documentation could not be read from where this was
  written, and guessing at an API is how wrong prices get shown. Until then, Amazon products
  appear only if a network gives you an Amazon feed file.
- **Flipkart's own API.** Flipkart's affiliate API (its signed-in category feeds) is not used
  directly. Its listings come in through a network's feed file like the others.
- **Pictures in the web version.** The web version on claude.ai cannot load pictures from the
  stores' servers, so it shows drawn outlines there. The phone apps show the real photos.
