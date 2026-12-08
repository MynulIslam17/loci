import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:loci/features/subscription/data/models/my_subscription_model.dart';
import 'package:loci/features/subscription/domain/services/subscription_service.dart';
import 'package:loci/features/subscription/presentation/subscription_messages.dart';

/// App-wide, server-authoritative subscription state
/// (`GET /subscriptions/my`). The single place the UI reads entitlement from.
///
/// Refreshed on login/launch, app resume, after verify/restore and after
/// returning from the store's management page (that is a resume too).
/// A network error never downgrades to "free": the last known status is kept.
class SubscriptionStatusController extends GetxController
    with WidgetsBindingObserver {
  SubscriptionStatusController(
    this._service, {
    required bool Function() canAccess,
    Stream<Object?>? sessionChanges,
    bool observeLifecycle = true,
    String? Function()? currentUserId,
  }) : _canAccess = canAccess,
       _currentUserId = currentUserId,
       _sessionChanges = sessionChanges,
       _observeLifecycle = observeLifecycle;

  final SubscriptionService _service;

  /// True when the signed-in user may own a subscription (business owner /
  /// admin). Members never call the endpoint.
  final bool Function() _canAccess;

  /// Signed-in Loci user id, to prefer a business this user owns.
  final String? Function()? _currentUserId;
  final Stream<Object?>? _sessionChanges;
  final bool _observeLifecycle;

  final Rxn<MySubscriptionModel> subscription = Rxn<MySubscriptionModel>();

  /// A definitive server answer (200) has been received at least once.
  final RxBool hasLoaded = false.obs;
  final RxBool isLoading = false.obs;
  final RxnString errorMessage = RxnString();

  /// The user owns no business, so there is nothing to subscribe for yet.
  final RxBool hasNoBusiness = false.obs;

  String? _businessId;
  Future<void>? _inFlight;

  /// Bumped by every new request and by [clear]; an answer from an older
  /// generation is dropped so it can never overwrite newer state (e.g. the
  /// pre-purchase status arriving after a verified purchase, or the previous
  /// account's status arriving after an account switch).
  int _generation = 0;
  StreamSubscription<Object?>? _sessionSub;

  /// Re-checks the plan when it ends while the app stays open (expiry,
  /// cancellation or renewal), so the UI doesn't wait for the next resume.
  Timer? _endTimer;
  int _lateEndChecks = 0;

  /// How long after the end date to ask; the server needs a moment to switch.
  static const Duration endCheckDelay = Duration(seconds: 30);

  /// While the server still reports a plan whose end date has passed.
  static const Duration lateEndRetry = Duration(minutes: 1);
  static const int maxLateEndChecks = 5;

  String? get businessId => _businessId;

  /// `200` with `data: null` → free plan.
  bool get isFree => hasLoaded.value && subscription.value == null;

  /// UX pre-check only — the server stays the authority (§8).
  bool get canCreatePaidContent => subscription.value != null;
  bool get canSubmitSpotlight =>
      (subscription.value?.remainingCredits ?? 0) >= spotlightCost;

  static const int spotlightCost = 10;

  @override
  void onInit() {
    super.onInit();
    if (_observeLifecycle) WidgetsBinding.instance.addObserver(this);
    _sessionSub = _sessionChanges?.listen((_) {
      // New session (login / account switch / logout): never show the previous
      // user's plan.
      clear();
      unawaited(reload(force: true));
    });
    unawaited(reload());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(reload());
  }

  @override
  void onClose() {
    if (_observeLifecycle) WidgetsBinding.instance.removeObserver(this);
    _sessionSub?.cancel();
    _endTimer?.cancel();
    super.onClose();
  }

  /// Clears cached status (logout / account switch).
  void clear() {
    _endTimer?.cancel();
    _endTimer = null;
    _lateEndChecks = 0;
    _generation++;
    _inFlight = null;
    isLoading.value = false;
    subscription.value = null;
    hasLoaded.value = false;
    hasNoBusiness.value = false;
    errorMessage.value = null;
    _businessId = null;
  }

  /// Fetches the owner's subscription. Concurrent calls share one request,
  /// unless [force] — use it when the server state just changed (a verified
  /// purchase): a request already in flight may predate the change.
  Future<void> reload({bool force = false}) {
    if (!_canAccess()) return Future<void>.value();
    final Future<void>? running = _inFlight;
    if (running != null && !force) return running;
    final int generation = ++_generation;
    late final Future<void> request;
    request = _reload(generation).whenComplete(() {
      if (identical(_inFlight, request)) _inFlight = null;
    });
    return _inFlight = request;
  }

  Future<void> _reload(int generation) async {
    bool current() => generation == _generation;
    isLoading.value = true;
    try {
      final String? businessId = await _resolveBusinessId();
      if (!current()) return;
      if (businessId == null) {
        hasNoBusiness.value = true;
        subscription.value = null;
        hasLoaded.value = true;
        errorMessage.value = null;
        return;
      }
      hasNoBusiness.value = false;
      final MySubscriptionModel? result = await _service.getMySubscription(
        businessId,
      );
      if (!current()) return;
      subscription.value = result;
      hasLoaded.value = true;
      errorMessage.value = null;
      _scheduleEndCheck(result);
    } catch (e) {
      if (!current()) return;
      // Network error ≠ free plan: keep the last known status. Re-resolve the
      // business next time (it may have been deleted or transferred).
      _businessId = null;
      logSubscriptionError('status', e);
      errorMessage.value = friendlySubscriptionError(
        e,
        fallback: SubscriptionMessages.statusUnavailable,
      );
    } finally {
      if (current()) isLoading.value = false;
    }
  }

  void _scheduleEndCheck(MySubscriptionModel? sub) {
    _endTimer?.cancel();
    _endTimer = null;
    final Duration? wait = endCheckDelayFor(
      sub,
      now: DateTime.now(),
      lateChecksDone: _lateEndChecks,
    );
    if (wait == null) {
      _lateEndChecks = 0;
      return;
    }
    final DateTime? end = DateTime.tryParse(sub?.accessEndsAt ?? '');
    _lateEndChecks = end != null && end.isAfter(DateTime.now())
        ? 0
        : _lateEndChecks + 1;
    _endTimer = Timer(wait, () => unawaited(reload(force: true)));
  }

  /// When to re-check [sub] for its end, or null for no check (Free, no end
  /// date, or the server kept reporting an ended plan for a few minutes).
  /// Pure for testing.
  static Duration? endCheckDelayFor(
    MySubscriptionModel? sub, {
    required DateTime now,
    int lateChecksDone = 0,
  }) {
    final DateTime? end = DateTime.tryParse(sub?.accessEndsAt ?? '');
    if (sub == null || end == null) return null;
    if (end.isAfter(now)) return end.difference(now) + endCheckDelay;
    return lateChecksDone < maxLateEndChecks ? lateEndRetry : null;
  }

  /// Subscription is owner-level, so any business the signed-in user OWNS
  /// works as the `businessId` query parameter. With several businesses
  /// (some only managed), an owned one is preferred so the status is never
  /// another owner's plan; the first is a fallback when ownership isn't in
  /// the response (the backend still resolves and authorizes the owner).
  Future<String?> _resolveBusinessId() async {
    if (_businessId != null && _businessId!.isNotEmpty) return _businessId;
    final businesses = await _service.getMyBusinesses();
    if (businesses.isEmpty) return null;
    _businessId = preferredBusinessId(
      businesses.map((b) => (id: b.id, ownerId: b.ownerId)),
      userId: _currentUserId?.call(),
    );
    return _businessId;
  }

  /// First business owned by [userId], else the first one. Pure for testing.
  static String? preferredBusinessId(
    Iterable<({String id, String? ownerId})> businesses, {
    required String? userId,
  }) {
    final List<({String id, String? ownerId})> all = businesses
        .where((b) => b.id.isNotEmpty)
        .toList();
    if (all.isEmpty) return null;
    if (userId != null && userId.isNotEmpty) {
      for (final b in all) {
        if (b.ownerId == userId) return b.id;
      }
    }
    return all.first.id;
  }
}
