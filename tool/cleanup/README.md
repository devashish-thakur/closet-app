# Trying cloud models for clean product pictures

The app cuts clothes out on the phone. Turning a crumpled or folded piece into a square,
wrinkle-free product picture needs a cloud image-edit model. `cleanup_test.py` runs the same
photos through several of them, one item per call and many items per call on a sheet, and lays the
answers side by side, so the model and the sheet size can be chosen by looking.

Nothing here is used by the app yet.

## Run it

It needs Python 3 with Pillow.

```bash
python3 tool/cleanup/cleanup_test.py --photos my-photos --providers mock --grids 1,2,5
```

`mock` calls nothing and returns each sheet as it is: it shows the packing and cutting without a
key. With real providers:

```bash
python3 tool/cleanup/cleanup_test.py --photos my-photos --providers byteplus,alibaba,fal,replicate --grids 1,2,3,5
```

Use 25 photos or more to fill a 5 x 5 sheet. Photos of one piece each, on any background; cutouts
from the app (PNG) work best, because every cell is then one piece on white.

It writes, under `e2e-out/cleanup/` (not committed):

- `compare.jpg`: one row per piece, one column per provider and sheet size, a red frame on an
  answer the check refused;
- `report.md` and `report.json`: calls, pieces, refused answers, seconds a call, rupees a piece;
- `<provider>/g<size>/`: every sheet as sent and as returned, and every piece cut from it.

`--max-calls` (5 by default) caps the calls per provider and sheet size, because the free quotas
are small. `--model fal=fal-ai/flux-pro/kontext/max` tries another model of a provider.

## Keys

Each provider reads its key from the environment; one without a key is skipped with a note.

| Provider | Variable | Free to start with | Model tried |
|---|---|---|---|
| `byteplus` | `ARK_API_KEY` | 200 pictures a model, reported | `seedream-4-0-250828` |
| `alibaba` | `DASHSCOPE_API_KEY` | 100 pictures, 90 days, Singapore region | `qwen-image-edit` |
| `fal` | `FAL_KEY` | a small signup credit | `fal-ai/flux-pro/kontext` |
| `replicate` | `REPLICATE_API_TOKEN` | a small signup credit | `black-forest-labs/flux-kontext-pro` |

Alibaba's newer accounts use an address of their own: set `DASHSCOPE_BASE_URL` to the one its
console shows (`https://<workspace>.ap-southeast-1.maas.aliyuncs.com`).

The four requests were written from the providers' published examples and have not been run
against a real key yet: the first run with each key is also the test of its request. The prices in
the report are the ones listed in December 2026.

## Sheets

A sheet is a square of g x g equal cells. Each photo is fitted whole into its cell with a white
margin; the model is told to redraw every piece in place; the answer is cut at the same cell
positions, whatever size it comes back at.

A sheet shares one picture's pixels between its pieces: a 4096-pixel answer gives each of 25
pieces about 820 pixels, a 2048-pixel one about 410. Only `byteplus` is asked for 4096 here.

The check on each returned piece is rough and only catches the plain failures: a cell that came
back empty, a piece whose overall colour changed (a neighbour's colour, or another garment), a
piece much bigger or smaller than it was. A changed logo, pattern or button count is not caught:
that is what `compare.jpg` is for.

## Tests

```bash
python3 -m unittest discover -s tool/cleanup
```
