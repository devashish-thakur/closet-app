#!/usr/bin/env python3
"""Compare cloud image-edit models at turning clothing photos into square, wrinkle-free product
pictures, one item per call or many items per call on a sheet.

Photos are padded to a square on white and packed into sheets of g x g cells (g = 1 is one item
per call). Each sheet is sent once with one instruction; the answer is cut back into items at the
known cell positions, each item is checked against its original (empty cell, colour changed), and
everything is laid side by side in one picture with a report of calls, time and cost per item.

    python3 tool/cleanup/cleanup_test.py --photos DIR --providers mock --grids 1,2,5

Providers and the key each one reads (see README.md): byteplus, alibaba, fal, replicate; `mock`
sends nothing and returns the sheet as it is, to try the packing and cutting without a key.
"""
import argparse
import base64
import io
import json
import math
import os
import sys
import time
import urllib.error
import urllib.request

from PIL import Image, ImageDraw, ImageOps

WHITE = (255, 255, 255)
GUTTER = 0.08  # white margin inside every cell, as a share of the cell: keeps items apart

ONE = (
    'Turn this into a clean e-commerce product photo of the same clothing item. Front view, '
    'upright and symmetrical, sleeves straight down at the sides, as if on an invisible mannequin. '
    'Remove all wrinkles and creases. Pure white background, soft even lighting, the item centred '
    'with a small margin. Square 1:1 image. Keep the exact colour, fabric, pattern, logos, '
    'buttons, zips and pockets. Do not add, remove or redesign any detail.'
)


def sheet_prompt(g, n):
    return (
        f'This image is a {g} x {g} grid holding {n} separate clothing items on white, in equal '
        'square cells. Redraw every item as a clean e-commerce product photo of that same item: '
        'front view, upright and symmetrical, sleeves straight down at the sides, all wrinkles and '
        'creases removed, soft even lighting, pure white background. Keep the grid exactly: every '
        'item stays in its own cell, in the same position and order, centred, not touching the '
        'cell edges. Do not move, merge, swap, add or remove items; empty cells stay white. Keep '
        "each item's exact colour, fabric, pattern, logos, buttons, zips and pockets, and do not "
        'carry any colour or pattern from one item to another. Square 1:1 image.'
    )


# ---- sheets ---------------------------------------------------------------------------------

def load_square(path, side):
    """The photo on a white square of [side], whole and centred, inside the cell's margin."""
    im = ImageOps.exif_transpose(Image.open(path))
    if im.mode in ('RGBA', 'LA', 'P'):
        im = im.convert('RGBA')
        im = Image.alpha_composite(Image.new('RGBA', im.size, WHITE + (255,)), im)
    im = im.convert('RGB')
    inner = max(1, round(side * (1 - 2 * GUTTER)))
    im = ImageOps.contain(im, (inner, inner), Image.LANCZOS)  # a small photo is enlarged too
    cell = Image.new('RGB', (side, side), WHITE)
    cell.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
    return cell


def cell_box(i, g, side):
    """Where cell [i] (row by row) sits on a sheet of [side] pixels."""
    r, c = divmod(i, g)
    return (round(c * side / g), round(r * side / g), round((c + 1) * side / g), round((r + 1) * side / g))


def pack(paths, g, side):
    sheet = Image.new('RGB', (side, side), WHITE)
    for i, p in enumerate(paths):
        box = cell_box(i, g, side)
        sheet.paste(load_square(p, box[2] - box[0]).resize((box[2] - box[0], box[3] - box[1])), box[:2])
    return sheet


def unpack(sheet, n, g, item_side):
    """The first [n] cells of an answer, each as its own square. The answer is taken to keep the
    layout it was asked to keep, whatever size it came back at."""
    return [sheet.crop(cell_box(i, g, sheet.width)).resize((item_side, item_side), Image.LANCZOS) for i in range(n)]


def sheet_side(g, cap):
    """About 800 px a cell, within what the model can give back."""
    return min(cap, 1024 if g == 1 else 2048 if g == 2 else 4096)


# ---- checking an answer against its original --------------------------------------------------

def _ink(im):
    """Share of the picture that is not white backdrop, and the mean colour of that part."""
    small = im.convert('RGB').resize((64, 64), Image.BILINEAR)
    raw = small.tobytes()
    px = [p for p in zip(raw[0::3], raw[1::3], raw[2::3]) if min(p) < 235 or max(p) - min(p) > 18]
    if not px:
        return 0.0, WHITE
    return len(px) / 4096, tuple(sum(p[k] for p in px) / len(px) for k in range(3))


def check(orig, got):
    """What looks wrong with a returned item, in words; '' when nothing does."""
    a, ca = _ink(orig)
    b, cb = _ink(got)
    if a < 0.02:
        return ''
    if b < 0.02:
        return 'empty'
    out = []
    if math.dist(ca, cb) > 45:
        out.append('colour changed')
    if b < a * 0.4 or b > min(1.0, a * 2.5):
        out.append('size changed')
    return ', '.join(out)


# ---- providers --------------------------------------------------------------------------------

def data_uri(im, fmt='JPEG'):
    buf = io.BytesIO()
    im.save(buf, fmt, quality=92)
    return f'data:image/{fmt.lower()};base64,' + base64.b64encode(buf.getvalue()).decode()


def http_json(url, body=None, headers=None, timeout=300):
    req = urllib.request.Request(url, data=None if body is None else json.dumps(body).encode(),
                                 headers={'Content-Type': 'application/json', **(headers or {})})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        raise RuntimeError(f'HTTP {e.code} from {url}: {e.read().decode("utf-8", "replace")[:600]}') from None


def to_image(ref):
    """An image from what an API gave back: a data URI, a link, or bare base64."""
    if isinstance(ref, dict):
        ref = ref.get('url') or ref.get('b64_json') or ref.get('image')
    if isinstance(ref, list):
        ref = ref[0] if ref else None
        return to_image(ref)
    if not isinstance(ref, str) or not ref:
        raise RuntimeError('no image in the answer')
    if ref.startswith('data:'):
        raw = base64.b64decode(ref.split(',', 1)[1])
    elif ref.startswith('http'):
        with urllib.request.urlopen(ref, timeout=300) as r:
            raw = r.read()
    else:
        raw = base64.b64decode(ref)
    return Image.open(io.BytesIO(raw)).convert('RGB')


def key(name):
    v = os.environ.get(name)
    if not v:
        raise RuntimeError(f'set {name} (see tool/cleanup/README.md)')
    return v


def byteplus(sheet, prompt, model):
    side = max(sheet.width, 2048)  # the smallest it gives is above 1024
    r = http_json('https://ark.ap-southeast.bytepluses.com/api/v3/images/generations', {
        'model': model, 'prompt': prompt, 'image': data_uri(sheet), 'size': f'{side}x{side}',
        'response_format': 'b64_json', 'watermark': False, 'sequential_image_generation': 'disabled',
    }, {'Authorization': 'Bearer ' + key('ARK_API_KEY')})
    return to_image(r['data'][0])


def alibaba(sheet, prompt, model):
    base = os.environ.get('DASHSCOPE_BASE_URL', 'https://dashscope-intl.aliyuncs.com').rstrip('/')
    r = http_json(base + '/api/v1/services/aigc/multimodal-generation/generation', {
        'model': model,
        'input': {'messages': [{'role': 'user', 'content': [{'image': data_uri(sheet)}, {'text': prompt}]}]},
        'parameters': {'watermark': False},
    }, {'Authorization': 'Bearer ' + key('DASHSCOPE_API_KEY')})
    for part in r['output']['choices'][0]['message']['content']:
        if part.get('image'):
            return to_image(part['image'])
    raise RuntimeError('no image in the answer')


def fal(sheet, prompt, model):
    r = http_json('https://fal.run/' + model, {
        'prompt': prompt, 'image_url': data_uri(sheet), 'aspect_ratio': '1:1',
        'output_format': 'png', 'sync_mode': True,
    }, {'Authorization': 'Key ' + key('FAL_KEY')})
    return to_image(r.get('images') or r.get('image'))


def replicate(sheet, prompt, model):
    head = {'Authorization': 'Bearer ' + key('REPLICATE_API_TOKEN'), 'Prefer': 'wait'}
    r = http_json(f'https://api.replicate.com/v1/models/{model}/predictions', {
        'input': {'prompt': prompt, 'input_image': data_uri(sheet), 'aspect_ratio': '1:1', 'output_format': 'png'},
    }, head)
    for _ in range(120):  # "wait" holds the call open for a minute at most; then ask again
        if r.get('status') in ('succeeded', 'failed', 'canceled'):
            break
        time.sleep(2)
        r = http_json(r['urls']['get'], headers=head)
    if r.get('status') != 'succeeded':
        raise RuntimeError(f'prediction {r.get("status")}: {r.get("error")}')
    return to_image(r['output'])


def mock(sheet, prompt, model):
    return sheet.copy()


# name: (call, default model, largest side it gives back, US dollars a call when this was written)
PROVIDERS = {
    'mock': (mock, '-', 4096, 0.0),
    'byteplus': (byteplus, 'seedream-4-0-250828', 4096, 0.03),
    'alibaba': (alibaba, 'qwen-image-edit', 2048, 0.045),
    'fal': (fal, 'fal-ai/flux-pro/kontext', 2048, 0.04),
    'replicate': (replicate, 'black-forest-labs/flux-kontext-pro', 2048, 0.04),
}


# ---- the run ----------------------------------------------------------------------------------

def run(photos, providers, grids, out, models, max_calls, item_side=768, rupees=93.0):
    os.makedirs(out, exist_ok=True)
    names = [os.path.splitext(os.path.basename(p))[0] for p in photos]
    originals = [load_square(p, item_side) for p in photos]
    columns, rows = [('original', originals, [''] * len(photos))], []
    for prov in providers:
        call, model, cap, usd = PROVIDERS[prov]
        model = models.get(prov, model)
        for g in grids:
            per = g * g
            sheets = [photos[i:i + per] for i in range(0, len(photos), per)][:max_calls]
            label, d = f'{prov} {g}x{g}', os.path.join(out, prov, f'g{g}')
            os.makedirs(os.path.join(d, 'items'), exist_ok=True)
            got, flags, calls, secs, err = [None] * len(photos), ['not sent'] * len(photos), 0, 0.0, ''
            for k, group in enumerate(sheets):
                sheet = pack(group, g, sheet_side(g, cap))
                sheet.save(os.path.join(d, f'sheet{k}_in.jpg'), quality=92)
                t = time.time()
                try:
                    ans = call(sheet, ONE if g == 1 else sheet_prompt(g, len(group)), model)
                except Exception as e:  # one provider failing must not stop the others
                    err = str(e)
                    print(f'  {label}: {err}', file=sys.stderr)
                    break
                secs += time.time() - t
                calls += 1
                if ans.width != ans.height:  # asked for a square; fit what came back on one
                    ans = ImageOps.pad(ans, (max(ans.size),) * 2, color=WHITE)
                ans.save(os.path.join(d, f'sheet{k}_out.png'))
                for j, item in enumerate(unpack(ans, len(group), g, item_side)):
                    i = k * per + j
                    got[i], flags[i] = item, check(originals[i], item)
                    item.save(os.path.join(d, 'items', names[i] + '.png'))
            done = [i for i in range(len(photos)) if got[i] is not None]
            bad = [i for i in done if flags[i]]
            rows.append({
                'provider': prov, 'model': model, 'grid': g, 'calls': calls, 'items': len(done),
                'flagged': len(bad), 'seconds_per_call': round(secs / calls, 1) if calls else None,
                'rupees_per_item': round(calls * usd * rupees / len(done), 2) if done else None,
                'error': err, 'flags': {names[i]: flags[i] for i in bad},
            })
            columns.append((label, got, flags))
            print(f'{label}: {calls} call(s), {len(done)} item(s), {len(bad)} flagged')
    compare(columns, names, item_side).save(os.path.join(out, 'compare.jpg'), quality=88)
    with open(os.path.join(out, 'report.json'), 'w') as f:
        json.dump(rows, f, indent=1)
    with open(os.path.join(out, 'report.md'), 'w') as f:
        f.write('| Provider | Model | Sheet | Calls | Items | Flagged | Seconds a call | Rupees an item |\n|---|---|---|---|---|---|---|---|\n')
        for r in rows:
            f.write(f"| {r['provider']} | {r['model']} | {r['grid']}x{r['grid']} | {r['calls']} | {r['items']} | "
                    f"{r['flagged']} | {r['seconds_per_call'] or '-'} | {r['rupees_per_item'] if r['items'] else '-'} |\n")
        for r in rows:
            if r['error']:
                f.write(f"\n{r['provider']} {r['grid']}x{r['grid']} stopped: {r['error']}\n")
    return rows


def compare(columns, names, item_side, thumb=256):
    """One row per item, one column per run; a red frame and the reason on a flagged answer."""
    head = 28
    im = Image.new('RGB', (thumb * len(columns), head + thumb * len(names)), (238, 238, 238))
    dr = ImageDraw.Draw(im)
    for c, (label, items, flags) in enumerate(columns):
        dr.text((c * thumb + 6, 8), label, fill=(0, 0, 0))
        for r, item in enumerate(items):
            x, y = c * thumb, head + r * thumb
            if item is None:
                continue
            im.paste(item.resize((thumb - 4, thumb - 4), Image.LANCZOS), (x + 2, y + 2))
            if flags[r]:
                dr.rectangle((x + 1, y + 1, x + thumb - 2, y + thumb - 2), outline=(210, 30, 30), width=3)
                dr.text((x + 8, y + 8), flags[r], fill=(210, 30, 30))
    return im


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--photos', required=True, help='folder of clothing photos (jpg, png, webp)')
    ap.add_argument('--providers', default='mock', help='comma-separated: ' + ', '.join(PROVIDERS))
    ap.add_argument('--grids', default='1,2,3,5', help='sheet sizes to try; 1 is one item per call')
    ap.add_argument('--out', default='e2e-out/cleanup')
    ap.add_argument('--max-calls', type=int, default=5, help='calls per provider and sheet size (free quotas are small)')
    ap.add_argument('--model', action='append', default=[], metavar='PROVIDER=MODEL', help='use another model of a provider')
    a = ap.parse_args(argv)
    photos = sorted(os.path.join(a.photos, f) for f in os.listdir(a.photos)
                    if f.lower().endswith(('.jpg', '.jpeg', '.png', '.webp')))
    if not photos:
        ap.error(f'no photos in {a.photos}')
    providers = [p.strip() for p in a.providers.split(',') if p.strip()]
    for p in providers:
        if p not in PROVIDERS:
            ap.error(f'unknown provider {p}')
    run(photos, providers, [int(g) for g in a.grids.split(',')], a.out,
        dict(m.split('=', 1) for m in a.model), a.max_calls)
    print(f'see {a.out}/compare.jpg and {a.out}/report.md')


if __name__ == '__main__':
    main()
