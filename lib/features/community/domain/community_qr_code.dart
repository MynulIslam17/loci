/// Community join codes, as issued by `GET /communities/:id` (`qrCode`) and
/// `GET /communities/:id/qr`, look like `COMMUNITY-0A4EC9F7` or
/// `COMMUNITY-SUNRISE-<uuid>`. Personal connect codes are signed tokens
/// (`<base64 json>.<signature>`) and never start with this prefix.
const String communityJoinCodePrefix = 'COMMUNITY-';

/// Whether a scanned QR value is a community join code (sent to
/// `POST /communities/join`) rather than a person's connect code.
bool isCommunityJoinCode(String code) {
  final value = code.trim();
  return value.length > communityJoinCodePrefix.length &&
      value.toUpperCase().startsWith(communityJoinCodePrefix);
}
