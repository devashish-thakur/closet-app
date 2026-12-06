"""Tests for cleanup_test.py. Run: python3 -m unittest discover -s tool/cleanup

The "photos" are drawn here (a coloured shape on white); no provider is called.
"""

import json
import os
import sys
import tempfile
import unittest

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(__file__))
import cleanup_test as ct  # noqa: E402

COLOURS = [(200, 30, 30), (30, 60, 160), (20, 130, 60), (230, 180, 20), (90, 40, 130), (20, 20, 20), (240, 120, 30)]


def photos(folder, n, size=(300, 420)):
    for i in range(n):
        im = Image.new('RGB', size, ct.WHITE)
        ImageDraw.Draw(im).rectangle((60, 50, size[0] - 60, size[1] - 50), fill=COLOURS[i % len(COLOURS)])
        im.save(os.path.join(folder, f'item{i:02d}.png'))
    return sorted(os.path.join(folder, f) for f in os.listdir(folder))


class Sheets(unittest.TestCase):
    def test_cells_tile_the_sheet(self):
        for g in (1, 2, 3, 5):
            boxes = [ct.cell_box(i, g, 2048) for i in range(g * g)]
            self.assertEqual(boxes[0][:2], (0, 0))
            self.assertEqual(boxes[-1][2:], (2048, 2048))
            self.assertEqual(sum((b[2] - b[0]) * (b[3] - b[1]) for b in boxes), 2048 * 2048)

    def test_photo_is_whole_and_inside_the_margin(self):
        with tempfile.TemporaryDirectory() as d:
            cell = ct.load_square(photos(d, 1)[0], 400)
        self.assertEqual(cell.size, (400, 400))
        m = round(400 * ct.GUTTER) - 1
        for xy in ((m, 200), (399 - m, 200), (200, m), (200, 399 - m)):
            self.assertEqual(cell.getpixel(xy), ct.WHITE)
        self.assertEqual(cell.getpixel((200, 200)), COLOURS[0])

    def test_each_item_comes_back_from_its_own_cell(self):
        with tempfile.TemporaryDirectory() as d:
            paths = photos(d, 7)
            sheet = ct.pack(paths, 3, 1536)
            # the answer may come back at another size: cells are found by share, not by pixel
            items = ct.unpack(sheet.resize((1024, 1024)), 7, 3, 256)
            for i, item in enumerate(items):
                self.assertEqual(item.getpixel((128, 128)), COLOURS[i])
                self.assertEqual(ct.check(ct.load_square(paths[i], 256), item), '')


class Check(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.TemporaryDirectory()
        self.addCleanup(self.d.cleanup)
        self.red, self.blue = (ct.load_square(p, 256) for p in photos(self.d.name, 2))

    def test_empty_cell(self):
        self.assertEqual(ct.check(self.red, Image.new('RGB', (256, 256), ct.WHITE)), 'empty')

    def test_another_items_colour(self):
        self.assertIn('colour changed', ct.check(self.red, self.blue))

    def test_shrunk_item(self):
        small = Image.new('RGB', (256, 256), ct.WHITE)
        small.paste(self.red.resize((80, 80)), (88, 88))
        self.assertIn('size changed', ct.check(self.red, small))


class Run(unittest.TestCase):
    def test_mock_run_writes_items_report_and_comparison(self):
        with tempfile.TemporaryDirectory() as d, tempfile.TemporaryDirectory() as out:
            rows = ct.run(photos(d, 7), ['mock'], [1, 2, 5], out, {}, max_calls=2, item_side=128)
            by = {r['grid']: r for r in rows}
            self.assertEqual((by[1]['calls'], by[1]['items']), (2, 2))  # capped at two calls
            self.assertEqual((by[2]['calls'], by[2]['items']), (2, 7))
            self.assertEqual((by[5]['calls'], by[5]['items']), (1, 7))
            self.assertTrue(all(r['flagged'] == 0 for r in rows))
            self.assertTrue(os.path.exists(os.path.join(out, 'mock', 'g5', 'items', 'item06.png')))
            self.assertEqual(Image.open(os.path.join(out, 'compare.jpg')).size, (256 * 4, 28 + 256 * 7))
            self.assertEqual(len(json.load(open(os.path.join(out, 'report.json')))), 3)

    def test_a_failing_provider_does_not_stop_the_run(self):
        def broken(sheet, prompt, model):
            raise RuntimeError('HTTP 401')
        ct.PROVIDERS['broken'] = (broken, '-', 2048, 0.01)
        self.addCleanup(ct.PROVIDERS.pop, 'broken')
        with tempfile.TemporaryDirectory() as d, tempfile.TemporaryDirectory() as out:
            rows = ct.run(photos(d, 3), ['broken', 'mock'], [2], out, {}, max_calls=2, item_side=128)
        self.assertEqual((rows[0]['items'], rows[0]['error']), (0, 'HTTP 401'))
        self.assertEqual(rows[1]['items'], 3)

    def test_missing_key_says_which(self):
        os.environ.pop('FAL_KEY', None)
        with self.assertRaisesRegex(RuntimeError, 'FAL_KEY'):
            ct.fal(Image.new('RGB', (64, 64), ct.WHITE), 'x', 'fal-ai/flux-pro/kontext')


if __name__ == '__main__':
    unittest.main()
