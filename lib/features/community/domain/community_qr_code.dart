/// Community join codes, as issued by `GET /communities/:id` (`qrCode`) and
/// `GET /communities/:id/qr`, look like `COMMUNITY-0A4EC9F7` or
/// `COMMUNITY-SUNRISE-<uuid>`. Personal connect codes are signed tokens
/// (`<base64 json>.<signature>`) and never start with this prefix.
const String communityJoinCodePrefix = 'COMMUNITY-';

/// Community QR codes hold a join link: `https://lociapp.io/c/<code>`, so a
/// phone camera can open the app once the domain is set up for it. Older
/// posters hold the plain code; the scanner accepts both.
const String communityJoinLinkBase = 'https://lociapp.io/c/';

/// The link to draw in a community's QR code for join [code].
String communityJoinUrl(String code) =>
    '$communityJoinLinkBase${Uri.encodeComponent(code.trim())}';

bool _isPlainJoinCode(String value) =>
    value.length > communityJoinCodePrefix.length &&
    value.toUpperCase().startsWith(communityJoinCodePrefix);

/// App scheme for join links that open the app without the website:
/// `loci://c/<code>`.
const String communityJoinAppScheme = 'loci';

/// The join code in a scanned QR value, or null when it isn't a community QR.
///
/// Accepts the plain code (`COMMUNITY-0A4EC9F7`), a Loci join link
/// (`https://lociapp.io/c/COMMUNITY-0A4EC9F7`, also with `www.`, a trailing
/// slash or a query string) or the app link `loci://c/COMMUNITY-0A4EC9F7`.
String? communityJoinCodeFrom(String scanned) {
  final value = scanned.trim();
  if (_isPlainJoinCode(value)) return value;

  // Only Loci's own join links: a code inside any other site's URL is ignored.
  final uri = Uri.tryParse(value);
  if (uri == null) return null;
  return communityJoinCodeFromLink(uri);
}

/// The join code in an opened link, or null when it isn't a join link.
String? communityJoinCodeFromLink(Uri uri) {
  final base = Uri.parse(communityJoinLinkBase);
  if (uri.scheme == communityJoinAppScheme) {
    // loci://c/<code>: "c" is the host, the code the only path segment.
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (uri.host != base.pathSegments.first || segments.length != 1) {
      return null;
    }
    final code = Uri.decodeComponent(segments.single).trim();
    return _isPlainJoinCode(code) ? code : null;
  }
  if (!(uri.scheme == 'https' || uri.scheme == 'http')) {
    return null;
  }
  final host = uri.host.toLowerCase();
  if (host != base.host && host != 'www.${base.host}') return null;
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.length != 2 || segments.first != base.pathSegments.first) {
    return null;
  }
  final code = Uri.decodeComponent(segments.last).trim();
  return _isPlainJoinCode(code) ? code : null;
}

/// Whether a scanned QR value is a community join code or join link (sent to
/// `POST /communities/join`) rather than a person's connect code.
bool isCommunityJoinCode(String code) => communityJoinCodeFrom(code) != null;
