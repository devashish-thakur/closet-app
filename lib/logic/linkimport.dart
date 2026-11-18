// From a shop or social link to the pictures on that page.
//
// The phone fetches the page itself (nothing goes through a server of ours) and reads the
// pictures a page declares for sharing and for search engines: Open Graph / Twitter cards,
// schema.org product data, and the gallery data the big Indian stores embed.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class PagePictures {
  final String title;
  final List<String> images; // best first
  PagePictures(this.title, this.images);
}

class LinkImportError implements Exception {
  final String message; // in words for the person
  LinkImportError(this.message);
  @override
  String toString() => message;
}

/// The first web link in a piece of shared text ("Check this out: https://…").
Uri? linkIn(String text) {
  final m = RegExp(r'https?://[^\s<>"]+', caseSensitive: false).firstMatch(text);
  var s = m?.group(0);
  if (s == null) {
    // a bare address such as myntra.com/shirts/123
    final b = RegExp(r'^[\w-]+(\.[\w-]+)+(/\S*)?$').firstMatch(text.trim());
    if (b == null) return null;
    s = 'https://${b.group(0)}';
  }
  s = s.replaceFirst(RegExp(r'[)\].,;!?]+$'), '');
  final u = Uri.tryParse(s);
  return u != null && u.host.contains('.') ? u : null;
}

String _unescape(String s) => s
    // JSON escapes inside pages (spelled with an escaped backslash, so tools leave them alone)
    .replaceAll('\\u002F', '/')
    .replaceAll('\\u0026', '&')
    .replaceAll(r'\/', '/')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#x2F;', '/')
    .replaceAll('&#47;', '/')
    .replaceAll('&#39;', "'")
    .trim();

final _notPictures = RegExp(r'(sprite|logo|icon|favicon|placeholder|loader|spinner|pixel|blank|avatar|badge|flag|banner-ad)|\.(svg|gif)(\?|$)', caseSensitive: false);

/// Does the address ask for a small rendition (under 300 pixels)?
bool _small(Uri u) {
  final p = u.toString();
  for (final m in RegExp(r'(?:^|[^0-9])(\d{2,4})x(\d{2,4})(?:[^0-9]|$)').allMatches(p)) {
    if (int.parse(m.group(1)!) < 300 && int.parse(m.group(2)!) < 300) return true;
  }
  for (final m in RegExp(r'(?:[/_,?&]|^)(?:w|h|width|height)[_=](\d{2,4})(?:[^0-9]|$)').allMatches(p)) {
    if (int.parse(m.group(1)!) < 300) return true;
  }
  return false;
}

/// Pictures a page offers, best first.
PagePictures picturesIn(String html, Uri page) {
  final found = <String>[];
  final seen = <String>{};
  void add(String? raw) {
    if (raw == null) return;
    var s = _unescape(raw);
    if (s.isEmpty || s.startsWith('data:')) return;
    // Flipkart's picture addresses are templates: ask for a large one
    s = s.replaceAll('{@width}', '832').replaceAll('{@height}', '832').replaceAll('{@quality}', '90');
    if (s.startsWith('//')) s = '${page.scheme}:$s';
    final u = Uri.tryParse(s);
    if (u == null) return;
    final abs = page.resolveUri(u);
    if (!abs.hasScheme || !abs.scheme.startsWith('http')) return;
    if (_notPictures.hasMatch(abs.path)) return;
    // the same picture at another size counts once
    final key = '${abs.host}${abs.path}'.replaceAll(RegExp(r'[_-]?\d{2,4}x\d{2,4}|/w_\d+|/h_\d+|,q_\d+'), '');
    if (seen.add(key)) found.add(abs.toString());
  }

  String? attr(String tag, String name) =>
      RegExp('$name\\s*=\\s*"([^"]*)"', caseSensitive: false).firstMatch(tag)?.group(1) ?? RegExp("$name\\s*=\\s*'([^']*)'", caseSensitive: false).firstMatch(tag)?.group(1);

  // 1. what the page declares for sharing
  String? title;
  for (final m in RegExp(r'<meta\b[^>]*>', caseSensitive: false).allMatches(html)) {
    final tag = m.group(0)!;
    final key = (attr(tag, 'property') ?? attr(tag, 'name') ?? '').toLowerCase();
    final content = attr(tag, 'content');
    if (key == 'og:image' || key == 'og:image:secure_url' || key == 'og:image:url' || key == 'twitter:image' || key == 'twitter:image:src') add(content);
    if (key == 'og:title' && content != null && content.trim().isNotEmpty) title ??= _unescape(content);
  }
  for (final m in RegExp(r'<link\b[^>]*>', caseSensitive: false).allMatches(html)) {
    final tag = m.group(0)!;
    if ((attr(tag, 'rel') ?? '').toLowerCase() == 'image_src') add(attr(tag, 'href'));
  }
  // 2. schema.org product data
  for (final m in RegExp(r'<script\b[^>]*application/ld\+json[^>]*>(.*?)</script>', caseSensitive: false, dotAll: true).allMatches(html)) {
    try {
      void walk(Object? v, [bool image = false]) {
        if (v is String) {
          if (image) add(v);
        } else if (v is List) {
          for (final x in v) {
            walk(x, image);
          }
        } else if (v is Map) {
          if (image) add(v['url'] as String? ?? v['contentUrl'] as String?);
          for (final e in v.entries) {
            walk(e.value, e.key == 'image' || e.key == 'thumbnailUrl');
          }
          final t = v['name'];
          if (t is String && (v['@type'] == 'Product' || v['@type'] == 'ProductGroup')) title ??= t;
        }
      }

      walk(jsonDecode(m.group(1)!.trim()));
    } catch (_) {
      // a page's data that is not valid JSON: skip it
    }
  }
  // 3. gallery data the stores embed in the page
  for (final re in [
    RegExp(r'"hiRes"\s*:\s*"(https?:[^"]+)"'), // Amazon
    RegExp(r'data-old-hires\s*=\s*"(https?:[^"]+)"'), // Amazon
    RegExp(r'"imageURL"\s*:\s*"(https?:[^"]+)"'), // Myntra
    RegExp(r'"(?:zoomImage|largeImage|image_url|imageUrl|display_url|originalImageUrl)"\s*:\s*"(https?:[^"]+)"'),
    RegExp(r'"url"\s*:\s*"(https?:[^"]*rukminim[^"]+)"'), // Flipkart
    RegExp(r'"url"\s*:\s*"(https?:[^"]*assets\.ajio\.com[^"]+)"'), // Ajio
  ]) {
    for (final m in re.allMatches(html).take(8)) {
      add(m.group(1));
    }
  }
  // Amazon's main picture: {"https://…jpg":[w,h], …}
  final dyn = RegExp(r"data-a-dynamic-image\s*=\s*'([^']+)'").firstMatch(html) ?? RegExp(r'data-a-dynamic-image\s*=\s*"([^"]+)"').firstMatch(html);
  if (dyn != null) {
    try {
      final map = jsonDecode(_unescape(dyn.group(1)!)) as Map;
      final byArea = map.entries.toList()
        ..sort((a, b) {
          int area(Object? v) => v is List && v.length >= 2 ? ((v[0] as num) * (v[1] as num)).toInt() : 0;
          return area(b.value).compareTo(area(a.value));
        });
      if (byArea.isNotEmpty) add(byArea.first.key as String);
    } catch (_) {}
  }
  // 4. nothing declared: the page's own pictures
  if (found.isEmpty) {
    for (final m in RegExp(r'<img\b[^>]*>', caseSensitive: false).allMatches(html).take(60)) {
      final tag = m.group(0)!;
      final w = int.tryParse(attr(tag, 'width') ?? '');
      if (w != null && w < 200) continue;
      add(attr(tag, 'data-src') ?? attr(tag, 'src'));
      if (found.length >= 8) break;
    }
  }
  // 5. a page that builds itself with scripts (no pictures in its markup): picture addresses in its
  // data, from the host that serves most of them (the store's picture server, not ads or icons)
  if (found.isEmpty) {
    final byHost = <String, List<String>>{};
    final address = RegExp(r'''https?:(?:\\?/){2}[^"'\s<>()]+?\.(?:jpe?g|webp|png)(?:\?[^"'\s<>()]*)?''', caseSensitive: false);
    for (final m in address.allMatches(html).take(400)) {
      final u = Uri.tryParse(_unescape(m.group(0)!));
      if (u == null || _notPictures.hasMatch(u.path)) continue;
      // tiny renditions (thumbnails) say so in the address: 100x100, w_150, /150/
      if (_small(u)) continue;
      (byHost[u.host] ??= []).add(u.toString());
    }
    if (byHost.isNotEmpty) {
      final best = byHost.entries.reduce((a, b) => b.value.length > a.value.length ? b : a);
      for (final u in best.value) {
        add(u);
        if (found.length >= 8) break;
      }
    }
  }
  title ??= RegExp(r'<title[^>]*>(.*?)</title>', caseSensitive: false, dotAll: true).firstMatch(html)?.group(1);
  return PagePictures(_unescape(title ?? '').replaceAll(RegExp(r'\s+'), ' '), found.take(8).toList());
}

/// How pages and pictures are fetched (tests swap in a fake).
Future<http.Response> Function(Uri url, Map<String, String> headers) pageGet = (url, headers) => http.get(url, headers: headers).timeout(const Duration(seconds: 20));

// stores answer a phone's browser; many refuse anything else
const _browser = {
  'User-Agent': 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
  'Accept': 'text/html,application/xhtml+xml,image/avif,image/webp,image/*,*/*;q=0.8',
  'Accept-Language': 'en-IN,en;q=0.9',
};

bool _isImage(http.Response r) => (r.headers['content-type'] ?? '').toLowerCase().startsWith('image/');

/// The pictures behind a link: the link's own picture, or those on the page it opens.
/// Returns the picture bytes directly when the link is itself a picture.
Future<(PagePictures, Uint8List?)> fetchLink(Uri url) async {
  try {
    return await _fetchLink(url);
  } on LinkImportError {
    // an Instagram post often answers apps with a sign-in page; its picture can still be asked for
    final post = _instagramPost(url);
    if (post == null) rethrow;
    try {
      final r = await pageGet(post, _browser);
      if (r.statusCode < 400 && _isImage(r) && r.bodyBytes.length > 2000) return (PagePictures('', [post.toString()]), r.bodyBytes);
    } catch (_) {}
    rethrow;
  }
}

/// The address of an Instagram post's picture, for a link to the post (or reel).
Uri? _instagramPost(Uri url) {
  final h = url.host.replaceFirst(RegExp(r'^(www|m)\.'), '');
  if (h != 'instagram.com' && h != 'instagr.am') return null;
  final seg = url.pathSegments.where((s) => s.isNotEmpty).toList();
  final i = seg.indexWhere((s) => s == 'p' || s == 'reel' || s == 'tv');
  if (i < 0 || i + 1 >= seg.length) return null;
  return Uri.parse('https://www.instagram.com/p/${seg[i + 1]}/media/?size=l');
}

Future<(PagePictures, Uint8List?)> _fetchLink(Uri url) async {
  http.Response r;
  try {
    r = await pageGet(url, _browser);
  } on TimeoutException {
    throw LinkImportError('That page took too long to answer');
  } catch (_) {
    throw LinkImportError('Could not open that link — check the connection, or save the picture and choose it instead');
  }
  if (r.statusCode == 401 || r.statusCode == 403 || r.statusCode == 429) {
    throw LinkImportError('${_site(url)} did not let the app read that page — take a screenshot of it and choose the picture instead');
  }
  if (r.statusCode >= 400) throw LinkImportError('That link did not open (error ${r.statusCode})');
  if (_isImage(r)) return (PagePictures('', [url.toString()]), r.bodyBytes);
  final pics = picturesIn(utf8.decode(r.bodyBytes, allowMalformed: true), r.request?.url ?? url);
  if (pics.images.isEmpty) {
    throw LinkImportError('No pictures found on that page — take a screenshot of it and choose the picture instead');
  }
  return (pics, null);
}

Future<Uint8List> fetchPicture(String url, {Uri? page}) async {
  http.Response r;
  try {
    r = await pageGet(Uri.parse(url), {..._browser, 'Accept': 'image/avif,image/webp,image/*,*/*;q=0.8', 'Referer': ?page?.toString()});
  } catch (_) {
    throw LinkImportError('Could not download that picture');
  }
  if (r.statusCode >= 400 || r.bodyBytes.length < 2000) throw LinkImportError('Could not download that picture');
  return r.bodyBytes;
}

String _site(Uri u) {
  final h = u.host.replaceFirst(RegExp(r'^(www|m|dl)\.'), '');
  const names = {
    'myntra.com': 'Myntra',
    'nykaafashion.com': 'Nykaa',
    'nykaa.com': 'Nykaa',
    'amazon.in': 'Amazon',
    'amazon.com': 'Amazon',
    'flipkart.com': 'Flipkart',
    'instagram.com': 'Instagram',
    'ajio.com': 'Ajio',
  };
  for (final e in names.entries) {
    if (h == e.key || h.endsWith('.${e.key}')) return e.value;
  }
  return h.isEmpty ? 'That site' : h;
}

/// A short name for where a link goes ("Myntra", "example.com").
String siteName(Uri u) => _site(u);

const _kindWords = {
  'bag': {'bag', 'bags', 'handbag', 'handbags', 'tote', 'totes', 'sling', 'slings', 'clutch', 'clutches', 'purse', 'purses', 'satchel', 'hobo', 'potli'},
  'belt': {'belt', 'belts'},
  'scarf': {'scarf', 'scarves', 'stole', 'stoles', 'dupatta', 'dupattas', 'shawl', 'shawls', 'muffler', 'mufflers'},
  'hat': {'hat', 'hats', 'cap', 'caps', 'beanie', 'beanies', 'fedora', 'fedoras', 'beret', 'berets'},
  'necklace': {'necklace', 'necklaces', 'choker', 'chokers', 'pendant', 'pendants', 'mangalsutra', 'mala', 'haar'},
  'earrings': {
    'earring', 'earrings', 'jhumka', 'jhumkas', 'jhumki', 'jhumkis', 'stud', 'studs', 'hoops', 'danglers', 'drops', 'chandbali', //
    'chandbalis', 'bali', 'balis',
  },
  'jewellery': {'jewellery', 'jewelry'},
  'bracelet': {'bangle', 'bangles', 'bracelet', 'bracelets', 'kada', 'kadas'},
  'watch': {'watch', 'watches', 'smartwatch'},
  'anklet': {'anklet', 'anklets', 'payal', 'payals', 'pajeb'},
  'ring': {'ring', 'rings'},
  // worn on the back or carried: not placed by the try-on; and
  // clothes (a page selling a "cap sleeve top" does not sell a cap)
  '': {
    'backpack', 'backpacks', 'wallet', 'wallets', 'cuff', 'cuffs', 'links', 'socks', 'sock', 'stockings', 'keyring', 'keyrings', //
    'box', 'boxes', 'winder', 'charger', 'cable', 'organiser', 'organizer', 'case', 'stand', 'holder', 'joggers', 'trackpants', //
    'top', 'tops', 'tee', 'tshirt', 'shirt', 'shirts', 'blouse', 'kurta', 'kurti', 'kurtas', 'kurtis', 'dress', 'dresses', //
    'gown', 'saree', 'sari', 'jeans', 'trousers', 'pants', 'skirt', 'skirts', 'shorts', 'leggings', 'palazzo', 'jacket', 'coat', 'blazer', //
    'sweater', 'hoodie', 'cardigan',
  },
};

/// Words that make a title a pair of shoes, whatever else it names ("Football studs",
/// "Cap-toe oxfords", "Sling back pumps").
const _shoeWords = {
  'shoe', 'shoes', 'sneakers', 'heels', 'sandals', 'boots', 'flats', 'loafers', 'slippers', 'oxfords', 'pumps', 'brogues', 'derby', //
  'mules', 'clogs', 'wedges', 'trainers', 'football', 'cricket', 'spikes', 'mojari', 'mojaris', 'jutti', 'juttis', 'kolhapuri', 'flops',
};

/// The kind of accessory a shop page sells, from its title: 'bag', 'belt', 'scarf', 'hat',
/// 'necklace', 'earrings', 'jewellery' (a set of both), 'bracelet', 'watch', 'anklet' or 'ring'. The product is named in the first part
/// of the title (not the shop's department after it), before "for …" or "with …"; the last kind
/// named there wins ("Chain strap sling bag" is a bag). Null when it names none, or names shoes,
/// clothes, or something the try-on does not place (a backpack, a wallet).
String? accessoryKindFromTitle(String title) {
  String? kindOf(String w) {
    for (final e in _kindWords.entries) {
      if (e.value.contains(w)) return e.key;
    }
    return null;
  }

  for (final part in title.toLowerCase().split(RegExp(r'\s*\|\s*|\s+[:\-–—]\s+'))) {
    final raw = part.split(RegExp(r'[^a-z]+')).where((w) => w.isNotEmpty).toList();
    // "ear rings" are earrings; "earrings tops" (as studs are called in India) too
    final words = <String>[];
    for (final w in raw) {
      if ((w == 'ring' || w == 'rings') && words.isNotEmpty && words.last == 'ear') {
        words.last = 'earrings';
      } else if ((w == 'top' || w == 'tops') && words.isNotEmpty && kindOf(words.last) == 'earrings') {
        continue;
      } else {
        words.add(w);
      }
    }
    if (!words.any((w) => kindOf(w) != null || _shoeWords.contains(w))) continue;
    final cut = words.indexWhere((w) => w == 'for' || w == 'with');
    final head = cut > 0 && words.take(cut).any((w) => kindOf(w) != null) ? words.sublist(0, cut) : words;
    if (head.any(_shoeWords.contains)) return null;
    String? kind;
    for (final w in head) {
      kind = kindOf(w) ?? kind;
    }
    if (kind == null || kind.isEmpty) return null;
    if (kind == 'necklace' || kind == 'earrings' || kind == 'jewellery') {
      // a necklace sold with its earrings is a set
      final n = words.any((w) => kindOf(w) == 'necklace'), e = words.any((w) => kindOf(w) == 'earrings');
      return n && e ? 'jewellery' : (n ? 'necklace' : (e ? 'earrings' : 'jewellery'));
    }
    return kind;
  }
  return null;
}

/// Whether a shop page's title names a strapless top ("Ribbed bandeau top", "Women tube top",
/// "Strapless crop top"): laid flat it looks folded, and it is worn across the chest, so it is
/// kept with that style. Only the product's own part of the title counts (before "|" or " - "). A
/// bandeau is a top; "tube" or "strapless" only with a top named ("tube skirt", "tube socks",
/// "strapless bodysuit" are not), and never a dress, a bra or a swimsuit.
bool titleNamesStrapless(String title) {
  final product = title.toLowerCase().split(RegExp(r'\s*\|\s*|\s+[\-–—]\s+')).first;
  if (RegExp(r'\b(dress|dresses|gown|bra|bras|jumpsuit|playsuit|romper|skirt|skirts|socks?|bodysuit|swimsuit|leggings|pants|trousers|shorts)\b').hasMatch(product)) return false;
  if (RegExp(r'\bbandeau\b').hasMatch(product)) return true;
  return RegExp(r'\b(tube|strapless)\b').hasMatch(product) && RegExp(r'\b(top|tops|crop|corset|bustier|blouse|bralette)\b').hasMatch(product);
}
