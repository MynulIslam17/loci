/// One page of an attendee list (RSVPs, check-ins, raffle participants)
/// with the server's `meta` totals.
class AttendeePage<T> {
  const AttendeePage({
    required this.items,
    required this.total,
    required this.hasNextPage,
  });

  final List<T> items;
  final int total;
  final bool hasNextPage;

  /// Reads `{data: [...], meta: {total, page, totalPages, hasNextPage}}`.
  /// Without `meta`, the list is treated as complete.
  factory AttendeePage.fromBody(
    Map<String, dynamic> body,
    T Function(Map<String, dynamic>) parse,
  ) {
    final raw = body['data'];
    final items = raw is List
        ? raw.whereType<Map<String, dynamic>>().map(parse).toList()
        : <T>[];
    final meta = body['meta'];
    if (meta is! Map) {
      return AttendeePage(
        items: items,
        total: items.length,
        hasNextPage: false,
      );
    }
    final total = _int(meta['total']) ?? items.length;
    final page = _int(meta['page']);
    final totalPages = _int(meta['totalPages']);
    final hasNext = meta['hasNextPage'] is bool
        ? meta['hasNextPage'] as bool
        : (page != null && totalPages != null && page < totalPages);
    return AttendeePage(items: items, total: total, hasNextPage: hasNext);
  }

  static int? _int(Object? v) =>
      v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));
}
