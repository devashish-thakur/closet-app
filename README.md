# Fitted — Flutter app

Your closet, from photos you already have. Android and iOS app (Flutter) that:

- **cuts every garment out of your photos on the phone** — two small neural networks run with ONNX Runtime on the device; no server, no per-photo cost, photos never leave the phone;
- builds **outfits with the reasons behind them** (colour rules, layers vs. today's weather, occasion, rotation) — rules, not an AI model;
- plans the week (one tap fills it from each day's forecast and occasion, no repeats), saves outfits, has a manual outfit builder, and a wear log with cost per wear and closet-value insights;
- **packs for a trip**: pick the day you leave and how long; the fewest pieces that give a different outfit every day go straight into the planner;
- keeps cutting out photos **in the background** while you use the rest of the app;
- detects **patterns** (stripes, checks, prints), sleeve length, and the type of bottoms (trousers, shorts, skirt) from each cutout, keeps pieces that are **in the wash** out of suggestions, warns about **duplicates** on import, and shares any outfit as an image;
- has a **dark theme** (Settings → Appearance: Light, Dark or Match phone);
- finds pieces by plain words: colour families ("blue" finds navy and denim), everyday names ("pants" finds jeans and chinos), occasions and seasons;
- lets people **shop a look**: complete outfits built on what they own, with only the missing pieces linked to stores through **affiliate links**, plus price comparison, a wishlist whose price drops show in the in-app notifications, and a "did you buy it?" step that adds the purchase to the closet;
- **try clothes on**: one full-body photo (taken hands-free: the camera follows you live with the clothes drawn on you, and takes the photo by itself when the pose is right), then any outfit, closet piece, shop product or saved look is fitted to your body in layers — on the phone, free;
- makes **looks from a link or a picture**: paste or share a Myntra, Nykaa, Amazon, Flipkart or Instagram link (or any picture); the clothes in it are separated and kept as a look to try on, or added to the closet piece by piece (when the page's picture you pick is not straight, its other pictures are offered again: one is often a straight front or flat view of the same piece) — and the app shows which of your own pieces come closest, so you can **recreate the look with your closet** and try your version on;
- **"Which one?"**: two saved outfits side by side on your try-on photo, shared as one picture to ask friends.
- **"On you"** in Saved outfits: the whole grid shown on your try-on photo.

![Screens](docs/screens.jpg)

Dark theme: [docs/screens-dark.jpg](docs/screens-dark.jpg)

Try-on and looks: [docs/tryon.jpg](docs/tryon.jpg) — a look from a picture, recreating it with your closet, the hands-free camera with the clothes drawn on you live, the result, and the plain background.

## Get the Android app without installing anything

Push this folder to a GitHub repository. The workflow in `.github/workflows/build.yml` runs the tests and builds the APKs. Open the run under **Actions**, download **fitted-android-apk**, and install the APK for your phone (almost all current phones: `app-arm64-v8a-release.apk`).

The two models are 130 MB, so the repository stores them with Git LFS (`.gitattributes`). Run `git lfs install` once before the first commit.

## Build it yourself

You need Flutter (stable, 3.50 or newer). For Android you also need Android Studio (or the Android SDK); for iOS, a Mac with Xcode.

```bash
flutter pub get
```

```bash
flutter run
```

```bash
flutter build apk --release --split-per-abi
```

```bash
flutter build ios --release
```

For the Play Store, build an app bundle (`flutter build appbundle`) and set up signing as described in Flutter's Android deployment guide. iOS needs iOS 16 or newer (the ONNX Runtime package requires it).

## Web preview

The same code runs in a browser (the cutout engine too, through ONNX Runtime Web). Storage is in memory there, so it is only a preview.

```bash
flutter build web --release --no-web-resources-cdn
```

```bash
python3 tool/serve.py build/web 8099
```

Then open http://127.0.0.1:8099. The server sends the cross-origin isolation headers that multi-threaded ONNX Runtime Web needs.

## Tests

```bash
flutter test
```

- `test/flows_test.dart` — whole user flows with a fake cutout engine: photo → review → closet, back from a store → "did you buy it?" → closet, delete → undo (plans and saved outfits included), bulk select → in the wash → undo, trip → planner, outfit builder, dark theme switch on every tab.
- `test/large_text_test.dart` — opens every screen (and the main sheets) with the app's real fonts at 135% text on 320- and 360-wide phones, at 200% text, and in the dark theme; any layout overflow fails.
- `test/big_closet_test.dart`, `test/perf_logic_test.dart` — a 300-piece closet stays lazy and the outfit engine stays fast.
- `test/pattern_test.dart` — the solid/patterned detector on synthetic garments.

- `test/logic_test.dart` — colour names and relations, outfit engine, layers vs. temperature, taste votes, affiliate links, rupee formatting, shop looks, storage backup/restore.
- `test/app_test.dart` — boots the app, onboards with the sample closet, opens every tab.
- `test/engine_parity_test.dart` — runs the Dart cutout pipeline on recorded model outputs and compares it with the earlier, verified TypeScript engine (99.9%+ mask agreement on 6 photos). It needs the recorded data: set `PARITY_DIR` (written by `test/dump_parity.ts.txt` in the web app project); without it the test is skipped.

### Browser checks of the running app

With the web preview served on port 8099 (see above) and Playwright installed:

```bash
node tool/e2e/walk.cjs
```

```bash
node tool/e2e/tabs.cjs
```

```bash
node tool/e2e/engine.cjs photo1.jpg photo2.jpg
```

`tryon.cjs` makes a look from a picture and tries it on a photo; `capture.cjs` does the hands-free camera with a recorded feed (Chromium's fake camera). `walk.cjs` opens every screen and saves screenshots (to `$OUT`; with `DARK=1` it switches to the dark theme first), `tabs.cjs` switches tabs in every order and checks that exactly the right one shows, `engine.cjs` cuts out real photos through the import screen. `trip.cjs` and `share.cjs` cover the trip planner and outfit sharing.

## How the cutout works (`lib/engine/`)

1. **Parse** — a garment parser (U2-Net trained for clothing, weights at half precision, 88 MB) labels upper/lower/full-body clothing. Small subjects get a second, zoomed pass.
2. **Person** — a foreground matte (IS-Net, 8-bit quantised, 46 MB) tells whether someone is wearing the clothes and where skin and backdrop are.
3. **Split** — class maps become garments; a "full" piece under a top is re-labelled as a lower; regions merge only when colours on both sides of their shared edge match.
4. **Product shots** — the object is found from the parser, the matte and a flood-fill of the plain backdrop; the outline is refined against the backdrop. For trousers, the backdrop seen between the legs is opened up from the hem.
5. **Worn clothes** — skin the parser swallowed is released using a colour model of the person's own skin (any skin tone, tattoos included); backdrop outside the person is trimmed; the skin border is tidied.
6. **Hidden parts** — where a hand bites into the outline, the outline is rebuilt from the visible edges and the gap is filled by copying real patches of the same garment.
7. **Edges** — a colour-guided filter puts the edge on the real pixel edge, with colours un-mixed from the background.

The networks run on the main isolate through `flutter_onnxruntime`; everything else (about 2–6 s per photo) runs in a background isolate. `engine.dart` is the entry point, `pipeline.dart` the image logic, `imageops.dart` the low-level operations, `colors.dart` the colour naming.

Each cutout carries notes ("released 4.5% skin/hair leak"), shown on the review screen. Anything still wrong can be fixed with the **Keep / Erase** brushes on the Edit screen.

Known weak spots: an open jacket over a top comes out as one piece; a white hem on a white backdrop can lose small bits; two people touching in the same dark colour come out as one.

## Try-on (`lib/tryon/`)

1. **Pose** — a 13 MB pose network (MediaPipe's pose landmarks, converted to ONNX) finds 12 joints (shoulders, elbows, wrists, hips, knees, ankles). It looks at the whole photo, then again at the square around the body it found. In video it starts where the person was in the last frame.
2. **Your photo, in one pose** — the try-on takes one pose only, the one every garment is fitted for: the whole body in view, facing the phone, standing straight with the weight on both feet, arms straight and a little away from the sides, legs straight with the feet a little apart. The hands-free camera checks it live and says what to change, and only takes the photo once it is right; a photo chosen from the gallery in any other pose is refused, with what to change (`tryOnPoseProblem` in `pose.dart`). The pose is drawn wherever it is asked for (the camera's outline, the photo request, the refusal), from one figure (`pose_figure.dart`). The kept photo is cropped to the person; the clothes the person has on are found once, in the background, with the cutout engine.
   **Straight garment photos only** (`straight.dart`) — clothes are fitted to that pose, so only garments photographed straight can be tried on: laid flat, on a hanger or shot on their own from the front (upright and the same on both sides), or worn by someone standing straight and facing the camera. One folded (a top shows its sleeves or armholes when it is laid out; folded, or with its sleeves tucked behind, it is a plain block (so are sleeves hanging against its sides right down to the hem; on a hanger with the sleeves ending above the hem, the body below them shows how wide it is, and the sleeves are fitted to the arms) — and so is a strapless tube top, which is told apart by its style: "tube top", set from a shop title that says so, or with "It is strapless" while reviewing new pieces, on a look, or on the item's page; it is then fitted across the chest, under the arms), at an angle, or on someone turned, leaning, sitting, with crossed legs or with arms across it is kept in the closet but not tried on: it is marked when it is cut out and on its page ("Can't be tried on yet", with the reason and a button for a new photo), and the try-on says which pieces it left out and why. The verdict is kept with the piece and follows its category; it is worked out again when its cutout is edited, and once for every kept piece when the check changes (`recheck.dart`). Shoes, bags and jewellery are placed whole, so any photo of them will do.
3. **Fit** (`fit.dart`) — each garment gets a skeleton: where the wearer's joints sit inside it (from the photo it was cut from, or read from a flat-lay's outline). Each part follows one body segment (torso, upper arm, forearm, thigh, shin), blended at the joints, as a triangle mesh. A garment grows a little (at most 20–30%) to cover the clothes the person has on.
4. **Finish** (`compose.dart`) — layers in order (bottoms, tops and dresses, outer layers); the photo's light and shade on the body carried over; slivers of the old clothes at a garment's edge covered with its own fabric; hands, and arms below a sleeve, kept in front; soft shadows where garments end; under a jacket a top shows only in the open front and below the hem. Arms and hands that came with a garment cut from a worn photo are taken out first.

**Adjust fit** nudges a piece that sits a little off (higher or lower, bigger or smaller, longer or shorter); it is kept for that piece, in every try-on and in the live camera.

**Plain background** puts the person on a studio backdrop with a soft floor shadow (a lookbook picture): the person is taken within their body's outline from the joints, so the room and anyone beside them go.

**Shoes and bags** are placed whole: shoes on the floor at each foot (a pair photo gives each foot its own shoe; a single side view is used on both, toes outward, foreshortened), a bag hanging from the hand further from the body, a belt round the waist along the hip line (over a top, under an outer layer). a hat on the head (centred between the ears, its brim at the hairline; for try-on photos taken with this version, which note the head). a scarf from the neck (a long one hanging down the front, a folded one at the neck). Jewellery: a necklace hangs from the sides of the neck onto the chest (one photographed as a closed ring loses its back, hidden behind the neck); earrings hang from the ear lobes (a pair photo gives each ear its own; a single earring is used for both; the far ear of a turned head gets none; like a hat, they need a try-on photo taken with this version). A piece can be marked a necklace or earrings; marked just "jewellery", it is told apart by its shape (a necklace with two matching earrings beside it is a set and both are placed; one piece open at the top or lying as a ring is a necklace, one hanging from its top an earring). At the wrist: a watch on the left wrist, its face out and its strap round the wrist; a bracelet or bangle on the right (a pair, one on each), a bangle seen edge-on as the front of its ring; an anklet just above the left ankle (a pair, one on each), when the leg is bare there. Each sits on the limb as it shows in the photo (its middle and width from the skin across it, not only from the joints), and nothing goes on a wrist whose hand cannot be seen or an ankle under trousers (arms crossed, a hand in a pocket: told by the hue of the person's own face, so a beige coat or sand is not taken for skin). A ring goes on the ring finger of the left hand, a little beyond the knuckles, its heavier side (the stone) showing (for try-on photos taken with this version, which note the hands). A pair photographed apart (two earrings, two shoes side by side) is cut out as one piece. On a look, an accessory whose kind the picture does not say gets a "What is it?" button (bag, belt, scarf, hat, jewellery). When a shop page's title names the accessory ("… gold-toned jhumkas", "… sling bag", "necklace set with earrings"), that is the kind it is tried on as; titles that name shoes ("football studs", "cap-toe oxfords"), clothes, or what the try-on does not place (a watch "with leather belt", a backpack) leave it to the person. Under new shoes, the person's own shoes are replaced by the floor when it is plain.

It is a preview: clothes are placed and bent to the body, not simulated — they do not fold or drape. `tool/render/tryon_render_test.dart` renders try-on pictures from real photos for checking by eye.

## Outfit engine (`lib/logic/outfits.dart`)

Every top × bottom (and each dress) is scored, the best shoes added, a layer added when it is cold:

- **Colour (45%)** — neutral pairs, one accent against neutrals, tonal, neighbouring hues, opposites, clashes; plus contrast. Two patterned pieces are marked down (the cutout engine detects stripes, checks and prints), and so is denim on denim in two different washes.
- **Weather (25%)** — warmth of the layers vs. the temperature (Open-Meteo, free, no key); shorts on a cool day and suede or canvas shoes in the rain are marked down; out-of-season pieces too.
- **Occasion (15%)** — the occasion tags on each piece.
- **Rotation (15%)** — days since each piece was worn.

"More like this / Not my style" on *Why this outfit* nudges the colour weights. A plan for today is shown first on the Today screen.

## Affiliate shop (`assets/catalog.json`, `lib/logic/shop.dart`)

The bundled catalog is **sample data** (fictional stores, example.com links). To earn commission:

**Real products from Myntra, Ajio, Flipkart and Amazon:** `tool/feed/` builds the feed every night from the stores' affiliate product feeds (which networks such as Cuelinks or Admitad hand out once a store's programme approves you), and `.github/workflows/feed.yml` publishes it on GitHub Pages; an app built with `--dart-define=FEED_URL=…` (the `FEED_URL` repository variable in `build.yml`) shows it. Setup and what is not done yet (Amazon's Creators API) are in [`tool/feed/README.md`](tool/feed/README.md).

Any other feed works too:

1. Join affiliate programmes for the stores you want (in India e.g. Amazon Associates, Flipkart Affiliate, or networks such as Cuelinks, EarnKaro or Admitad that cover Myntra, Ajio and others).
2. Produce a feed in the same JSON shape: `stores` with an `affiliate` URL template (`{url}` and `{tag}` are filled in) and `products` with `offers` per store. An optional `image` URL per product shows the product photo (the app falls back to a drawn outline). Prices are shown in the feed's `currency` (INR with Indian digit grouping; USD, EUR, GBP and others with the usual symbols). A product sold by one store says "Sold by" instead of comparing stores.
3. Host it and enter its URL in **Settings → Product feed**, build with `--dart-define=FEED_URL=…`, or replace `assets/catalog.json` before building.

Buy opens the store in the browser with the affiliate link. When the user comes back to the app, it asks whether they bought it; "yes" adds the piece to the closet as *arriving*, and **Add a photo** on the item replaces the outline with a real cutout when it arrives.

## Data & privacy

Everything lives in the app's private folder (`closet.json` plus one file per image). **Settings → Back up my closet** shares one `.zip` (the closet plus every image, streamed from disk so large closets do not run out of memory) that **Restore from a backup** reads on another phone. Restore also accepts JSON backups from the web version of Fitted. **Delete my closet and data** wipes it. Network use: the product feed (if a custom one is set), the weather forecast and the city search. Location is only used, coarsely, for the weather.

## Known limitations

- **Not yet run on a physical phone.** Everything was verified with unit, widget and flow tests and in the web build (including the real cutout engine through ONNX Runtime Web). The Android/iOS builds come from the CI workflow; check speed, memory and the camera on a real device before release.
- **Try-on** has only been seen working in the browser (with a recorded camera feed). The phone camera stream (YUV/BGRA frames, sensor rotation, front-camera mirroring) is written and unit-tested but not yet run on a device. Shoes are placed whole, from whatever view their photo shows (a side view on a person facing the camera is foreshortened, not turned), and on a textured floor the person's own shoes can show beside them; a ring is only a few pixels on a full-body photo, a watch shows its face as photographed (not turned with the wrist), earrings hang straight down (they do not swing with a turned head), big hair can show above a hat, and a scarf hangs straight (it does not wrap round the neck). Clothes are bent to the body but do not fold; a much looser old garment can still show at the edges (the app asks for close-fitting clothes in the photo); arms shown bare below a short new sleeve are drawn in one skin colour. Only straight garment photos are tried on (see Try-on): a garment whose design is not the same on both sides (a one-shoulder top, an asymmetric hem) is taken for one not photographed straight, and a strapless tube top laid flat for a folded one until its style says tube top. Where a new top leaves the body bare (a strapless or cropped top, a wide neckline), the person's own top in the photo still shows there — drawn as bare skin in one colour it looked painted on — and the try-on says so, suggesting a photo in a fitted tank top.
- **Looks from links:** the page is read on the phone; some stores refuse apps (the app then suggests a screenshot), and links cannot be opened in the web version. Sharing a link or picture into the app works on Android (iPhone needs a share extension; paste the link instead).
- **No push notifications.** Price drops, weather and "rediscover" notes appear in the in-app Notifications (with a dot on the Profile tab). Real push needs background fetch (e.g. `workmanager`) plus `flutter_local_notifications`.
- **Cutouts:** an open jacket over a top comes out as one piece; a white hem on a white backdrop can lose small bits; two people touching in the same dark colour merge; busy group photos (several small people) often give nothing — the import screen says so per photo and suggests one person with the whole outfit in frame. Sleeve length is read from the shape (long sleeve vs. tee), but shirts, polos and sweaters are not told apart; bottoms are (trousers, shorts, skirt).
- **Memory:** the models are loaded for an import and let go 90 s after the last photo; images kept in memory stay under 48 MB.
- **App size:** the three models add about 145 MB. To ship a smaller store download, host them and download on first use (the engine loads models through `createSessionFromAsset`; switch to `createSession(path)` after downloading).
- **Sample shop data.** `assets/catalog.json` uses fictional stores and example.com links; real products need the store programmes and feed secrets in `tool/feed/README.md` (the feed builder has only been run on sample files in the networks' formats). Model licences are listed in Settings → Open-source licences; confirm them for commercial use.

## Project map

```
lib/engine/        cutout engine (models, pipeline, image ops, colours)
lib/tryon/         try-on: pose, fit, finishing pass, live camera frames
lib/logic/         outfits, shop/affiliate, weather, link import (shop/social pages), recreating a look
lib/store/         app state and on-device storage
lib/screens/       onboarding, closet, import/ (queue, photos, camera), item/ (edit, cutout editor),
                   outfits/ (today, why, planner, saved, builder), shop/ (discover, look, product,
                   handoff, wishlist), profile/ (notifications, settings), tryon (+ live camera),
                   compare (two outfits on you), import/looks (looks from links and pictures)
lib/ui/            theme and shared widgets
assets/models/     cloth.onnx (garment parser), person.onnx (person matte), pose.onnx (body joints)
assets/catalog.json  sample product feed
tool/feed/           the daily feed of real products (build_feed.py, sources.json, its tests)
test/              unit, widget and engine parity tests
tool/serve.py      local server for the web preview
.github/workflows/ CI: tests, Android APKs, iOS build
```
