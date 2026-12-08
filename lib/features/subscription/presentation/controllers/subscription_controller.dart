import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:intl/intl.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart'
    show SK2PurchaseDetails;
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart'
    show SK2Transaction;
import 'package:loci/core/iap/iap.dart';
import 'package:loci/features/subscription/data/config/loci_iap_products.dart';
import 'package:loci/features/subscription/data/models/apple_transaction.dart';
import 'package:loci/features/subscription/data/models/my_subscription_model.dart';
import 'package:loci/features/subscription/data/models/purchase_evidence.dart';
import 'package:loci/features/subscription/data/models/store_subscription_plan.dart';
import 'package:loci/features/subscription/data/models/verify_result.dart';
import 'package:loci/features/subscription/data/storage/pending_verification_queue.dart';
import 'package:loci/features/subscription/domain/services/subscription_service.dart';
import 'package:loci/features/subscription/presentation/controllers/my_subscription_controller.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_status_controller.dart';
import 'package:loci/features/subscription/presentation/subscription_messages.dart';

/// Result of a user-initiated purchase, as decided by the backend.
enum PurchaseOutcome {
  /// `200` from `/subscriptions/verify` and the status was refreshed.
  success,

  /// Store / server say the payment is still pending (Ask to Buy, slow card).
  pending,

  /// Temporary failure — activation will be retried automatically.
  deferred,

  /// Definitive failure (rejected purchase, store error, not started).
  failed,

  /// The user dismissed the store sheet.
  cancelled,

  /// The store accepted a plan change that starts at the next renewal
  /// (e.g. an App Store downgrade/crossgrade). The current plan stays active
  /// until then; nothing new is unlocked now.
  scheduled,
}

/// Result of Restore Purchases, for the UI to explain.
enum RestoreOutcome {
  /// At least one purchase was verified by the backend.
  restored,

  /// The store returned nothing for this Apple ID / Google account.
  nothing,

  /// A purchase was found but the backend says it's no longer active (or it
  /// belongs to another Loci account) — see [SubscriptionController.errorMessage].
  inactive,

  /// Found, but activation is still pending / will be retried.
  pending,

  /// The restore itself failed (store / network) — see errorMessage.
  failed,
}

/// Copy for a plan change the store applies at the next renewal. Pure for
/// testing.
String scheduledSwitchMessage({
  required String newPlan,
  required String currentPlan,
  DateTime? startsAt,
  DateFormat? format,
}) {
  final String when = startsAt == null
      ? 'when your current billing period ends'
      : 'on ${(format ?? DateFormat('MMM d, yyyy')).format(startsAt.toLocal())}';
  return 'Your switch to $newPlan is scheduled. You keep $currentPlan until '
      'it renews $when, then $newPlan starts.';
}

/// Owns the store purchase stream (from app start), the verify → complete
/// pipeline, the persistent pending-verification queue and restore.
///
/// Golden rule: the store says "a purchase happened"; only the backend says
/// "this account has access". Nothing here unlocks a feature on its own.
/// A Loci subscription transaction the device's store account holds (iOS
/// `Transaction.all`), with the Loci account token it was bought under.
/// [originalId] and [purchased] are iOS only (null on Play).
typedef DeviceSubscription = ({
  String productId,
  String? accountToken,
  DateTime? expires,
  String? originalId,
  DateTime? purchased,
});

/// True when this device's store account can't buy a plan for this Loci
/// account because it belongs to a *different* one:
/// - it has an active Loci subscription bought for another account, or
/// - (iOS) its subscription was first bought for another account, even if it
///   has since expired. Buying again reuses that subscription's original
///   transaction id, which the backend keeps linked to the first account and
///   rejects — after the store has already charged.
/// Anything tied to this account (active, or first bought by it) wins.
/// Unknown tokens never block; the backend still guards.
bool storeAccountOwnedElsewhere(
  List<DeviceSubscription> subs, {
  required String? accountToken,
  required DateTime now,
}) {
  final String? mine = accountToken?.trim().toLowerCase();
  if (mine == null || mine.isEmpty) return false;
  String? tokenOf(DeviceSubscription s) {
    final String? t = s.accountToken?.trim().toLowerCase();
    return t == null || t.isEmpty ? null : t;
  }

  final Iterable<DeviceSubscription> loci = subs.where(
    (DeviceSubscription s) => LociIapProducts.all.contains(s.productId),
  );

  // Owner of each subscription = the token of its earliest transaction.
  final Map<String, DeviceSubscription> first = <String, DeviceSubscription>{};
  for (final DeviceSubscription s in loci) {
    final String? id = s.originalId;
    final DateTime? at = s.purchased;
    if (id == null || id.isEmpty || at == null) continue;
    final DeviceSubscription? seen = first[id];
    if (seen == null || at.isBefore(seen.purchased!)) first[id] = s;
  }
  final Iterable<String?> firstOwners = first.values.map(tokenOf);

  bool elsewhere = false;
  for (final DeviceSubscription s in loci) {
    final DateTime? expires = s.expires;
    if (expires == null || !expires.isAfter(now)) continue;
    final String? owner = tokenOf(s);
    if (owner == null) continue;
    if (owner == mine) return false;
    elsewhere = true;
  }
  if (firstOwners.contains(mine)) return false;
  return elsewhere ||
      firstOwners.any((String? owner) => owner != null && owner != mine);
}

/// A plan change that starts at the next renewal.
typedef PendingPlanSwitch = ({String name, String? productId, DateTime? at});

/// The plan change waiting for [current]'s next renewal, if any. The
/// backend's `pendingPlanName` wins; otherwise the switch the store reported
/// on this device ([localProductId], starting [localAt]). Nothing while the
/// plan is cancelled, or once the switch has taken effect. Pure for testing.
PendingPlanSwitch? pendingPlanSwitch(
  MySubscriptionModel? current, {
  String? localProductId,
  DateTime? localAt,
}) {
  if (current == null || current.cancelAtPeriodEnd) return null;
  final DateTime? periodEnd = DateTime.tryParse(current.currentPeriodEnd ?? '');
  final String? serverName = current.pendingPlanName;
  if (serverName != null && serverName.isNotEmpty) {
    return (
      name: serverName,
      productId: MySubscriptionController.pendingProductIdFor(current),
      at: periodEnd,
    );
  }
  if (localProductId == null ||
      localProductId == MySubscriptionController.productIdFor(current)) {
    return null;
  }
  String? name;
  for (final StoreSubscriptionPlan plan in StoreSubscriptionPlan.catalog) {
    if (plan.productId == localProductId) name = plan.name;
  }
  if (name == null) return null;
  return (name: name, productId: localProductId, at: localAt ?? periodEnd);
}

class SubscriptionController extends GetxController
    with WidgetsBindingObserver {
  SubscriptionController({
    SubscriptionService? service,
    PendingVerificationQueue? queue,
    InAppPurchase? store,
    StorePlatform? platform,
    String? Function()? currentUserId,
    Future<void> Function()? refreshStatus,
    Stream<Object?>? sessionChanges,
    Stream<bool>? connectivityRestored,
    bool observeLifecycle = true,
    Duration purchaseTimeout = const Duration(minutes: 3),
    Duration restoreQuietPeriod = const Duration(seconds: 2),
    Future<List<PurchaseDetails>> Function()? unfinishedTransactions,
    DateTime Function()? clock,
    QueueStore? switchStore,
    Future<List<DeviceSubscription>> Function()? deviceSubscriptions,
    Duration pendingGrace = const Duration(seconds: 8),
  }) : _serviceOverride = service,
       _pendingGrace = pendingGrace,
       _deviceSubscriptionsOverride = deviceSubscriptions,
       _switchStore = switchStore ?? SecureQueueStore(),
       _now = clock ?? DateTime.now,
       _unfinishedOverride = unfinishedTransactions,
       _queue = queue ?? PendingVerificationQueue(),
       _store = store,
       _platform = platform ?? _detectPlatform(),
       _currentUserId = currentUserId ?? (() => null),
       _refreshStatus = refreshStatus ?? (() async {}),
       _sessionChanges = sessionChanges,
       _connectivityRestored = connectivityRestored,
       _observeLifecycle = observeLifecycle,
       _purchaseTimeout = purchaseTimeout,
       _restoreQuietPeriod = restoreQuietPeriod;

  final SubscriptionService? _serviceOverride;
  final PendingVerificationQueue _queue;
  final InAppPurchase? _store;
  final StorePlatform? _platform;
  final String? Function() _currentUserId;
  final Future<void> Function() _refreshStatus;
  final Stream<Object?>? _sessionChanges;
  final Stream<bool>? _connectivityRestored;
  final bool _observeLifecycle;
  final Duration _purchaseTimeout;
  final Duration _restoreQuietPeriod;
  final Future<List<PurchaseDetails>> Function()? _unfinishedOverride;
  final DateTime Function() _now;
  final QueueStore _switchStore;
  final Future<List<DeviceSubscription>> Function()?
  _deviceSubscriptionsOverride;

  /// After the store reports "pending", how long to wait for it to complete
  /// (e.g. a quick bank confirmation) before telling the user it's pending.
  final Duration _pendingGrace;
  bool _recovering = false;

  /// The user tapped a plan during this visit to the plans screen (so a
  /// late-loading current plan must not override their choice).
  bool _userPicked = false;

  /// The store account on this device already subscribes for another Loci
  /// account (iOS). Shown on the plans screen before anyone taps Buy.
  final RxBool storeAccountInUseElsewhere = false.obs;

  static const String _switchKey = 'loci.iap.scheduled_switch.v1';

  SubscriptionService get _service =>
      _serviceOverride ?? Get.find<SubscriptionService>();

  static StorePlatform? _detectPlatform() {
    if (Platform.isIOS) return StorePlatform.apple;
    if (Platform.isAndroid) return StorePlatform.google;
    return null;
  }

  late final IapService _iapService;
  final List<StreamSubscription<Object?>> _subs =
      <StreamSubscription<Object?>>[];

  Completer<PurchaseOutcome>? _purchaseResult;
  String? _pendingProductId;
  bool _processingQueue = false;

  /// One in-flight verify per transaction: an app-resume queue retry must not
  /// send the same purchase again while the first request is still open.
  final Map<String, Future<VerifyResult>> _inFlightVerify =
      <String, Future<VerifyResult>>{};

  /// When the current store purchase began (to recognise the store handing
  /// back an existing transaction for a scheduled plan change).
  DateTime? _purchaseStartedAt;

  // Restore bookkeeping.
  bool _restoring = false;
  int _restoredOk = 0;

  /// Restored transactions still waiting for the backend's answer. Restore
  /// can't conclude "nothing to restore" while any are in flight.
  int _restoreInFlight = 0;
  String? _restoreError;
  Timer? _restoreQuietTimer;

  final Rxn<ProductDetails> monthlyProduct = Rxn<ProductDetails>();
  final Rxn<ProductDetails> yearlyProduct = Rxn<ProductDetails>();
  final RxBool isLoading = true.obs;
  final RxBool isPurchasing = false.obs;
  final RxBool isRestoring = false.obs;

  /// Store reported the payment as pending ("Waiting for approval…").
  final RxBool isAwaitingApproval = false.obs;

  /// The store accepted the payment on screen and its transaction arrived;
  /// the backend is now verifying it and activating the plan.
  final RxBool isActivating = false.obs;

  /// Times each step of the purchase on screen (debug / profile logs only).
  Stopwatch? _purchaseClock;
  int _lastMarkMs = 0;

  /// Logs how long the purchase on screen took to reach [step] since the
  /// tap and since the previous step. Never logs in release builds.
  void markPurchaseStep(String step, {bool end = false}) {
    final Stopwatch? clock = _purchaseClock;
    if (clock == null) return;
    final int now = clock.elapsedMilliseconds;
    if (!kReleaseMode) {
      debugPrint(
        '[iap-timing] $step: +${now - _lastMarkMs} ms (total $now ms)',
      );
    }
    _lastMarkMs = now;
    if (end) _purchaseClock = null;
  }

  /// Product the store has already scheduled as the next plan. Kept on the
  /// device (per account, until the current period ends) so a relaunch still
  /// shows "Switch scheduled". Buying it again is blocked until it starts.
  final RxnString scheduledSwitchProductId = RxnString();

  /// When [scheduledSwitchProductId] starts (the current period's end).
  final Rxn<DateTime> scheduledSwitchAt = Rxn<DateTime>();

  /// The switch to show for [current] (server first, then this device).
  PendingPlanSwitch? pendingSwitchFor(MySubscriptionModel? current) =>
      pendingPlanSwitch(
        current,
        localProductId: upcomingSwitchProductId,
        localAt: scheduledSwitchAt.value,
      );

  bool isSwitchScheduled(String? productId) =>
      productId != null && upcomingSwitchProductId == productId;

  /// This device's scheduled switch while it is still ahead. Once its start
  /// time has passed it has either taken effect or been replaced, so it is
  /// no longer "scheduled" (same rule as [_loadScheduledSwitch]).
  String? get upcomingSwitchProductId {
    final String? productId = scheduledSwitchProductId.value;
    final DateTime? at = scheduledSwitchAt.value;
    if (productId == null || (at != null && !at.isAfter(_now()))) return null;
    return productId;
  }

  final RxnString errorMessage = RxnString();

  /// Neutral feedback (pending, deferred activation, restore result).
  final RxnString infoMessage = RxnString();
  final RxList<StoreSubscriptionPlan> plans = <StoreSubscriptionPlan>[].obs;
  final Rxn<StoreSubscriptionPlan> selectedPlan = Rxn<StoreSubscriptionPlan>();

  bool get isSupportedPlatform => _platform != null;

  ProductDetails? productFor(String? productId) =>
      productId == LociIapProducts.monthly
      ? monthlyProduct.value
      : productId == LociIapProducts.yearly
      ? yearlyProduct.value
      : null;

  @override
  void onInit() {
    super.onInit();
    plans.assignAll(StoreSubscriptionPlan.catalog);
    _selectDefaultPlan();
    final InAppPurchase store = _store ?? InAppPurchase.instance;
    _iapService = IapService(
      config: const IapConfig(productIds: LociIapProducts.all),
      verifyPurchase: _verify,
      store: store,
      isAndroid: _platform == StorePlatform.google,
      googlePastPurchases: _platform == StorePlatform.google
          ? () => _loadGooglePurchases(store)
          : null,
      finishWithoutPurchaseId: _platform == StorePlatform.apple
          ? _finishAppleById
          : null,
    );
    _subs.add(_iapService.events.listen(_handleEvent));
    unawaited(_loadScheduledSwitch());
    if (_observeLifecycle) WidgetsBinding.instance.addObserver(this);

    final Stream<Object?>? session = _sessionChanges;
    if (session != null) {
      _subs.add(
        session.listen((_) {
          // Nothing from the previous account may carry over: its plan
          // choice, its errors, its store-ownership check.
          storeAccountInUseElsewhere.value = false;
          _forgetSubscriptionAnswers();
          if (!isPurchasing.value && !_restoring) {
            _userPicked = false;
            _selectDefaultPlan();
            clearMessages();
          }
          scheduledSwitchProductId.value = null;
          scheduledSwitchAt.value = null;
          unawaited(_loadScheduledSwitch());
          unawaited(processPendingQueue(ignoreBackoff: true));
          unawaited(recoverUnfinishedTransactions());
        }),
      );
    }
    final Stream<bool>? restored = _connectivityRestored;
    if (restored != null) {
      _subs.add(
        restored.listen((bool online) {
          if (online) unawaited(processPendingQueue());
        }),
      );
    }

    // Subscribe to the purchase stream at app start (not inside the paywall).
    unawaited(initialize().then((_) => recoverUnfinishedTransactions()));
    unawaited(processPendingQueue(ignoreBackoff: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appInForeground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      unawaited(processPendingQueue());
      unawaited(recoverUnfinishedTransactions());
    }
  }

  /// StoreKit 2 does not re-deliver unfinished transactions on the purchase
  /// stream by itself (verified on the simulator), so a transaction left open
  /// — signed out at purchase time, crash before finishing, retryable server
  /// error — would be lost. Query `Transaction.unfinished` and run each one
  /// through the normal verify → complete pipeline (server is idempotent).
  Future<void> recoverUnfinishedTransactions() async {
    if (_recovering || !_iapService.isAvailable) return;
    if ((_currentUserId() ?? '').isEmpty) return;
    final String userId = _currentUserId() ?? '';
    final InAppPurchase store = _store ?? InAppPurchase.instance;
    final Future<List<PurchaseDetails>> Function()? loader =
        _unfinishedOverride ??
        switch (_platform) {
          StorePlatform.apple => _loadUnfinishedApple,
          StorePlatform.google => () => _loadUnacknowledgedGoogle(store),
          null => null,
        };
    if (loader == null) return;
    _recovering = true;
    try {
      final List<PurchaseDetails> unfinished = await loader();
      if (unfinished.isEmpty) return;
      if (_platform == StorePlatform.apple) {
        // Same snapshot picks each subscription's newest transaction.
        _unfinishedSnapshot = Future<List<PurchaseDetails>>.value(unfinished);
        _unfinishedSnapshotAt = _now();
      }
      // Only this account's transactions: another account's stay open for
      // it (verifying them here would be rejected — or worse, on Android,
      // acknowledged for the wrong account).
      final String? token = await _accountToken(userId);
      if (token == null || _currentUserId() != userId) return;
      final List<PurchaseDetails> mine = unfinished
          .where(
            (PurchaseDetails p) => sameAccountToken(accountTokenOf(p), token),
          )
          .toList();
      if (mine.isEmpty) return;
      _recoveredIds.addAll(
        mine.map((PurchaseDetails p) => p.purchaseID).whereType<String>(),
      );
      await _iapService.handleRecoveredPurchases(mine);
    } catch (_) {
      // Try again on the next launch / resume.
    } finally {
      _recovering = false;
    }
  }

  static Future<List<PurchaseDetails>> _loadUnfinishedApple() async {
    final List<SK2Transaction> transactions =
        await SK2Transaction.unfinishedTransactions();
    return transactions
        .map(
          (SK2Transaction t) => SK2PurchaseDetails(
            productID: t.productId,
            purchaseID: t.id,
            verificationData: PurchaseVerificationData(
              localVerificationData: t.jsonRepresentation ?? '',
              serverVerificationData: t.receiptData ?? '',
              source: 'app_store',
            ),
            transactionDate: t.purchaseDate,
            status: PurchaseStatus.purchased,
            appAccountToken: t.appAccountToken,
          ),
        )
        .toList();
  }

  /// Play purchases that were paid but never acknowledged (app killed before
  /// verify, verify failed, pending payment approved while closed). Play
  /// refunds them after 3 days unless they're verified + acknowledged.
  static Future<List<PurchaseDetails>> _loadUnacknowledgedGoogle(
    InAppPurchase store,
  ) async {
    final List<GooglePlayPurchaseDetails> owned = await _loadGooglePurchases(
      store,
    );
    return owned
        .where(
          (GooglePlayPurchaseDetails p) =>
              !p.billingClientPurchase.isAcknowledged &&
              p.status == PurchaseStatus.purchased,
        )
        .toList();
  }

  /// The account token a store transaction was bought under, if known.
  static String? accountTokenOf(PurchaseDetails p) => switch (p) {
    SK2PurchaseDetails() => p.appAccountToken,
    GooglePlayPurchaseDetails() => p.billingClientPurchase.obfuscatedAccountId,
    _ => null,
  };

  /// Transactions handed in by recovery — never the store's reply to the
  /// purchase in progress.
  final Set<String> _recoveredIds = <String>{};

  static Future<List<GooglePlayPurchaseDetails>> _loadGooglePurchases(
    InAppPurchase store,
  ) async {
    final InAppPurchaseAndroidPlatformAddition addition = store
        .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
    final QueryPurchaseDetailsResponse response = await addition
        .queryPastPurchases();
    return response.pastPurchases;
  }

  /// StoreKit 2 id 0 (Xcode StoreKit testing) has no `purchaseID`; finish it
  /// by the id inside its signed transaction.
  static Future<bool> _finishAppleById(PurchaseDetails purchase) async {
    final int? id = int.tryParse(appleTransactionId(purchase) ?? '');
    if (id == null) return false;
    await SK2Transaction.finish(id);
    return true;
  }

  String? get _currentProductId => MySubscriptionController.productIdFor(
    Get.isRegistered<SubscriptionStatusController>()
        ? Get.find<SubscriptionStatusController>().subscription.value
        : null,
  );

  /// The plan a visit starts on: the user's current plan, highlighted —
  /// the backend's paid plan, or Free once the status has loaded with no
  /// paid plan. An unknown status (not loaded / failed) preselects nothing
  /// rather than guess.
  void _selectDefaultPlan() {
    // Assign once: a null step in between would notify listeners twice.
    selectedPlan.value = _defaultPlan();
  }

  StoreSubscriptionPlan? _defaultPlan() {
    final String? productId = _currentProductId;
    if (productId != null) {
      return plans.firstWhereOrNull(
        (StoreSubscriptionPlan plan) => plan.productId == productId,
      );
    }
    final SubscriptionStatusController? status =
        Get.isRegistered<SubscriptionStatusController>()
        ? Get.find<SubscriptionStatusController>()
        : null;
    if (status != null &&
        status.hasLoaded.value &&
        status.subscription.value == null) {
      return plans.firstWhereOrNull(
        (StoreSubscriptionPlan plan) => !plan.isPaid,
      );
    }
    return null;
  }

  /// Call when the plans screen opens: start clean on the current plan
  /// (never on whatever was tapped last time) and re-check the store
  /// account. Leaves an in-flight purchase/restore untouched.
  void openPlans() {
    if (isPurchasing.value || _restoring) return;
    _userPicked = false;
    _selectDefaultPlan();
    clearMessages();
    unawaited(checkStoreAccount());
  }

  /// The backend's current plan arrived/changed while the screen is open.
  void syncSelectionWithCurrent() {
    if (_userPicked || isPurchasing.value) return;
    _selectDefaultPlan();
  }

  /// iOS only: does this device's Apple ID already subscribe for another
  /// Loci account? Never throws; unknown → false (the backend still guards).
  Future<bool> checkStoreAccount() async {
    final StorePlatform? platform = _platform;
    if (platform == null) return false;
    final String userId = _currentUserId() ?? '';
    if (userId.isEmpty) return false;
    try {
      final String? token = await _accountToken(userId);
      final InAppPurchase store = _store ?? InAppPurchase.instance;
      final List<DeviceSubscription> subs =
          await (_deviceSubscriptionsOverride ??
              (platform == StorePlatform.apple
                  ? _loadAppleSubscriptions
                  : () => _loadGoogleSubscriptions(store)))();
      if (_currentUserId() != userId) return false; // account switched
      final bool elsewhere = storeAccountOwnedElsewhere(
        subs,
        accountToken: token,
        now: _now(),
      );
      storeAccountInUseElsewhere.value = elsewhere;
      return elsewhere;
    } catch (error) {
      logSubscriptionError('store account check', error);
      return false;
    }
  }

  /// Play only returns subscriptions that are currently owned.
  static Future<List<DeviceSubscription>> _loadGoogleSubscriptions(
    InAppPurchase store,
  ) async {
    final List<GooglePlayPurchaseDetails> owned = await _loadGooglePurchases(
      store,
    );
    final DateTime owning = DateTime.now().add(const Duration(days: 1));
    return owned
        .where(
          (GooglePlayPurchaseDetails p) => p.status == PurchaseStatus.purchased,
        )
        .map(
          (GooglePlayPurchaseDetails p) => (
            productId: p.productID,
            accountToken: p.billingClientPurchase.obfuscatedAccountId,
            expires: owning,
            originalId: null,
            purchased: null,
          ),
        )
        .toList();
  }

  static Future<List<DeviceSubscription>> _loadAppleSubscriptions() async {
    final List<SK2Transaction> all = await SK2Transaction.transactions();
    DateTime? millis(String? v) {
      final int? ms = int.tryParse(v ?? '');
      return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    }

    return all
        .map(
          (SK2Transaction t) => (
            productId: t.productId,
            accountToken: t.appAccountToken,
            expires: millis(t.expirationDate),
            originalId: t.originalId,
            purchased: millis(t.purchaseDate),
          ),
        )
        .toList();
  }

  /// Selects the catalog plan for [productId]; no-op when unknown.
  void selectPlanForProduct(String? productId) {
    if (productId == null) return;
    for (final StoreSubscriptionPlan plan in plans) {
      if (plan.productId == productId) {
        selectedPlan.value = plan;
        return;
      }
    }
  }

  void selectPlan(StoreSubscriptionPlan plan) {
    _userPicked = true;
    selectedPlan.value = plan;
    clearMessages();
  }

  /// Drops feedback from an earlier action (e.g. a finished restore) so it
  /// isn't shown on the next screen.
  void clearMessages() {
    if (isPurchasing.value || _restoring) return;
    errorMessage.value = null;
    infoMessage.value = null;
  }

  Future<PurchaseOutcome> subscribe() async {
    final StoreSubscriptionPlan? plan = selectedPlan.value;
    if (plan == null || !plan.isPaid) return PurchaseOutcome.failed;
    return purchase(plan.productId!);
  }

  Future<void> initialize() async {
    if (!isSupportedPlatform) {
      isLoading.value = false;
      errorMessage.value = SubscriptionMessages.storeUnavailable;
      return;
    }
    try {
      isLoading.value = true;
      errorMessage.value = null;
      await _iapService.initialize();
      if (!_iapService.isAvailable) {
        errorMessage.value = SubscriptionMessages.storeUnavailable;
      }
      _updateProducts();
    } catch (error) {
      logSubscriptionError('initialize', error);
      errorMessage.value = friendlySubscriptionError(
        error,
        fallback: SubscriptionMessages.plansUnavailable,
      );
    } finally {
      isLoading.value = false;
    }
  }

  void _updateProducts() {
    monthlyProduct.value = _iapService.productById(LociIapProducts.monthly);
    yearlyProduct.value = _iapService.productById(LociIapProducts.yearly);
  }

  // ── Verification pipeline ────────────────────────────────────────────────

  /// Called by [IapService] for every `purchased` / `restored` event. The
  /// service finishes the transaction only on verified / rejected.
  Future<IapVerificationResult> _verify(PurchaseDetails purchase) async {
    final StorePlatform? platform = _platform;
    final String userId = _currentUserId() ?? '';
    if (platform == null || userId.isEmpty) {
      // Not signed in: leave the transaction open; the store re-delivers it.
      return const IapVerificationResult(
        IapVerification.retryLater,
        message: 'Sign in to finish activating your plan.',
      );
    }

    final Map<String, dynamic> body = buildVerifyBody(
      purchase,
      platform: platform,
    );
    if (!hasVerifiableEvidence(body)) {
      return const IapVerificationResult(
        IapVerification.rejected,
        message: SubscriptionMessages.purchaseUnverified,
      );
    }

    if (kDebugMode) {
      debugPrint(
        '[subscription] store ${purchase.status.name}: '
        '${describeAppleTransaction(purchase.verificationData.serverVerificationData) ?? purchase.productID}',
      );
    }

    // A StoreKit transaction nobody on screen is waiting for (renewal,
    // launch-time redelivery, recovery): answer per subscription, silently.
    final AppleTransactionInfo? info = platform == StorePlatform.apple
        ? AppleTransactionInfo.of(purchase)
        : null;
    if (info != null &&
        purchase.status == PurchaseStatus.purchased &&
        !_isPurchaseReply(purchase, purchase.productID)) {
      return _verifyInBackground(userId, purchase, info);
    }

    // Survive crash / restart between purchase and verify.
    await _queue.save(userId, body);
    final VerifyResult result = await _verifyBody(userId, body);
    if (kDebugMode) {
      debugPrint('[subscription] verify → ${result.kind.name}');
    }
    if (result.kind != VerifyResultKind.success) {
      logSubscriptionError('verify ${result.kind.name}', result.message);
    }
    // A redelivery of this transaction (resume-time recovery, the updates
    // listener) reuses the answer instead of asking again.
    final String? subscription = info?.subscriptionKey;
    if (info != null &&
        subscription != null &&
        !info.revoked &&
        result.isDefinitive &&
        _currentUserId() == userId) {
      _subscriptionAnswers['$userId|$subscription'] = (
        transactionId: info.transactionId,
        result: result,
        at: _now(),
      );
    }
    return _toVerificationResult(purchase, result);
  }

  IapVerificationResult _toVerificationResult(
    PurchaseDetails purchase,
    VerifyResult result,
  ) {
    return IapVerificationResult(
      _toIapVerification(result.kind),
      reason: result.reason,
      // Backend text is shown only when it's written for users; JWS /
      // certificate validation details go to the log.
      message: result.kind == VerifyResultKind.invalid
          ? userFacingOr(
              result.message,
              purchase.status == PurchaseStatus.restored
                  ? SubscriptionMessages.restoredInactive
                  : SubscriptionMessages.purchaseUnverified,
            )
          : null,
    );
  }

  // ── Background transactions (per subscription) ───────────────────────────

  /// How long a definitive backend answer for a subscription's newest
  /// transaction is reused for its older, superseded transactions.
  static const Duration _subscriptionAnswerTtl = Duration(minutes: 10);

  /// A pending / retryable answer only covers the burst it came from (the
  /// other transactions of the same launch or recovery pass); the next
  /// launch, resume or reconnect asks the backend again.
  static const Duration _openAnswerTtl = Duration(seconds: 5);

  /// How long one `Transaction.unfinished` snapshot serves a burst of
  /// launch-time redeliveries.
  static const Duration _unfinishedSnapshotTtl = Duration(seconds: 30);

  /// `user|originalTransactionId|environment` → the definitive answer for the
  /// newest transaction of that subscription.
  final Map<String, ({String transactionId, VerifyResult result, DateTime at})>
  _subscriptionAnswers =
      <String, ({String transactionId, VerifyResult result, DateTime at})>{};

  /// One verification per subscription at a time.
  final Map<String, Future<VerifyResult>> _subscriptionInFlight =
      <String, Future<VerifyResult>>{};

  Future<List<PurchaseDetails>>? _unfinishedSnapshot;
  DateTime? _unfinishedSnapshotAt;

  /// Unfinished StoreKit transactions, shared by a burst of callers. Never
  /// throws: no snapshot simply means "no other candidates".
  Future<List<PurchaseDetails>> _unfinishedCandidates() {
    final DateTime now = _now();
    final DateTime? at = _unfinishedSnapshotAt;
    final Future<List<PurchaseDetails>>? cached = _unfinishedSnapshot;
    if (cached != null &&
        at != null &&
        now.difference(at).abs() < _unfinishedSnapshotTtl) {
      return cached;
    }
    final Future<List<PurchaseDetails>> Function() loader =
        _unfinishedOverride ?? _loadUnfinishedApple;
    _unfinishedSnapshotAt = now;
    return _unfinishedSnapshot = Future<List<PurchaseDetails>>(
      loader,
    ).catchError((Object _) => <PurchaseDetails>[]);
  }

  void _forgetSubscriptionAnswers() {
    _subscriptionAnswers.clear();
    _unfinishedSnapshot = null;
    _unfinishedSnapshotAt = null;
  }

  /// Background Apple transaction: verify only the newest transaction of its
  /// subscription (grouped by original transaction id + environment). Older,
  /// superseded transactions are finished only once the backend has given a
  /// definitive answer for that newest one; pending / retryable answers keep
  /// every transaction open. Refunds are never folded into another answer.
  Future<IapVerificationResult> _verifyInBackground(
    String userId,
    PurchaseDetails purchase,
    AppleTransactionInfo info,
  ) async {
    // Another Loci account's transaction stays open for that account.
    final String? owner = accountTokenOf(purchase);
    if (owner != null && owner.isNotEmpty) {
      final String? mine = await _accountToken(userId);
      if (mine == null || !sameAccountToken(owner, mine)) {
        return const IapVerificationResult(IapVerification.retryLater);
      }
    }
    if (_currentUserId() != userId) {
      return const IapVerificationResult(IapVerification.retryLater);
    }

    final String? subscription = info.subscriptionKey;
    final PurchaseDetails latest = subscription == null || info.revoked
        ? purchase
        : latestOfSubscription(purchase, info, await _unfinishedCandidates());
    final AppleTransactionInfo latestInfo =
        AppleTransactionInfo.of(latest) ?? info;
    final String key = '$userId|${subscription ?? 'tx:${info.transactionId}'}';

    final VerifyResult result = await _verifySubscriptionLatest(
      userId,
      key,
      latest,
      latestInfo,
    );
    final bool superseded = latestInfo.transactionId != info.transactionId;
    if (kDebugMode) {
      debugPrint(
        superseded
            ? '[subscription] background tx=${info.transactionId} superseded '
                  'by tx=${latestInfo.transactionId} → ${result.kind.name}'
            : '[subscription] background verify → ${result.kind.name}',
      );
    }
    if (result.kind != VerifyResultKind.success) {
      logSubscriptionError(
        'background verify ${result.kind.name}',
        result.message,
      );
    }
    return _toVerificationResult(purchase, result);
  }

  /// Verifies the newest transaction of a subscription once: concurrent
  /// callers share the request; a definitive answer is reused for
  /// [_subscriptionAnswerTtl] while that transaction is still the newest.
  Future<VerifyResult> _verifySubscriptionLatest(
    String userId,
    String key,
    PurchaseDetails latest,
    AppleTransactionInfo latestInfo,
  ) {
    final ({String transactionId, VerifyResult result, DateTime at})? known =
        _subscriptionAnswers[key];
    if (known != null &&
        known.transactionId == latestInfo.transactionId &&
        _now().difference(known.at).abs() <
            (known.result.isDefinitive
                ? _subscriptionAnswerTtl
                : _openAnswerTtl)) {
      return Future<VerifyResult>.value(known.result);
    }
    final Future<VerifyResult>? running = _subscriptionInFlight[key];
    if (running != null) return running;

    final Future<VerifyResult> request = () async {
      final Map<String, dynamic> body = buildVerifyBody(
        latest,
        platform: StorePlatform.apple,
      );
      if (!hasVerifiableEvidence(body)) {
        return const VerifyResult(
          VerifyResultKind.invalid,
          message: SubscriptionMessages.purchaseUnverified,
        );
      }
      await _queue.save(userId, body);
      final VerifyResult result = await _verifyBody(userId, body);
      // An answer for a previous account is never reused for a new one.
      if (_currentUserId() == userId) {
        _subscriptionAnswers[key] = (
          transactionId: latestInfo.transactionId,
          result: result,
          at: _now(),
        );
      }
      return result;
    }();
    _subscriptionInFlight[key] = request;
    request.whenComplete(() {
      if (identical(_subscriptionInFlight[key], request)) {
        _subscriptionInFlight.remove(key);
      }
    }).ignore();
    return request;
  }

  /// Sends one body and updates the queue per spec §5. Refreshes status after
  /// a `200` (before the caller shows any success UI).
  Future<VerifyResult> _verifyBody(String userId, Map<String, dynamic> body) {
    final String key = '$userId|${verifyBodyKey(body)}';
    return _inFlightVerify[key] ??= _sendVerify(userId, body).whenComplete(() {
      // Block body: returning the removed future would make whenComplete
      // wait on itself.
      _inFlightVerify.remove(key);
    });
  }

  Future<VerifyResult> _sendVerify(
    String userId,
    Map<String, dynamic> body,
  ) async {
    VerifyResult result;
    try {
      result = await _service.verifyPurchase(body);
    } catch (error) {
      logSubscriptionError('verify request', error);
      result = const VerifyResult(VerifyResultKind.retryable);
    }
    markPurchaseStep('backend verify → ${result.kind.name}');

    switch (result.kind) {
      case VerifyResultKind.success:
        await _queue.remove(userId, body);
        await _safeRefreshStatus();
        markPurchaseStep('subscription status fetched');
      case VerifyResultKind.invalid:
        await _queue.remove(userId, body);
      case VerifyResultKind.pending:
      case VerifyResultKind.retryable:
        await _queue.markAttempt(userId, body);
    }
    return result;
  }

  static IapVerification _toIapVerification(VerifyResultKind kind) {
    switch (kind) {
      case VerifyResultKind.success:
        return IapVerification.verified;
      case VerifyResultKind.pending:
        return IapVerification.pending;
      case VerifyResultKind.invalid:
        return IapVerification.rejected;
      case VerifyResultKind.retryable:
        return IapVerification.retryLater;
    }
  }

  Future<void> _safeRefreshStatus() async {
    try {
      await _refreshStatus();
    } catch (_) {
      // Status keeps its last known value; it is refreshed again on resume.
    }
  }

  /// Retries queued verifications for the signed-in user only (§5). Never
  /// shows success UI — the status refresh after a `200` updates the app.
  Future<void> processPendingQueue({bool ignoreBackoff = false}) async {
    if (_processingQueue) return;
    final String userId = _currentUserId() ?? '';
    if (userId.isEmpty) return;
    _processingQueue = true;
    try {
      final List<PendingVerification> due = await _queue.due(
        userId,
        ignoreBackoff: ignoreBackoff,
      );
      for (final PendingVerification entry in due) {
        // Stop if the account changed mid-run.
        if ((_currentUserId() ?? '') != userId) break;
        await _verifyBody(userId, entry.body);
      }
    } catch (_) {
      // Storage failure — try again on the next trigger.
    } finally {
      _processingQueue = false;
    }
  }

  // ── Store events ─────────────────────────────────────────────────────────

  void _handleEvent(IapEvent event) {
    switch (event.type) {
      case IapEventType.productsLoaded:
        _updateProducts();
        isLoading.value = false;
        logSubscriptionError('products', event.message);
        errorMessage.value = event.products.isEmpty
            ? SubscriptionMessages.plansUnavailable
            : null;
      case IapEventType.purchasePending:
        if (_isCurrent(event.productId)) {
          // Ask to Buy / slow payment: the answer may take days. After a
          // short grace, tell the user instead of spinning until the
          // timeout; the purchase stream + queue still activate the plan
          // when it completes.
          isAwaitingApproval.value = true;
          infoMessage.value = SubscriptionMessages.awaitingApproval;
          final Completer<PurchaseOutcome>? result = _purchaseResult;
          _purchaseTimer?.cancel();
          _purchaseTimer = Timer(_pendingGrace, () {
            if (result == null || !identical(_purchaseResult, result)) return;
            _finishPurchase(PurchaseOutcome.pending);
            infoMessage.value = SubscriptionMessages.awaitingApproval;
          });
        }
      // Verification outcomes reach the UI only when they answer the
      // purchase on screen or a Restore in progress. Everything else
      // (renewals, launch-time redelivery, recovery) is silent: the status
      // refresh after a `200` is all the app needs.
      case IapEventType.verificationStarted:
        if (_isRestoreEvent(event)) {
          _restoreInFlight++;
          _restoreQuietTimer?.cancel();
        }
        if (event.purchase?.status == PurchaseStatus.purchased &&
            _isPurchaseReply(event.purchase, event.productId)) {
          isActivating.value = true;
          markPurchaseStep('StoreKit transaction received (incl. Apple sheet)');
        }
      case IapEventType.purchaseCompleted:
      case IapEventType.purchaseRestored:
        final bool restore = _isRestoreEvent(event);
        if (restore) {
          _restoreVerificationDone();
          _restoredOk++;
        }
        if (_isPurchaseReply(event.purchase, event.productId)) {
          markPurchaseStep('transaction finished at Apple');
          final String? switchMessage = _scheduledSwitchMessageFor(event);
          if (switchMessage != null) {
            infoMessage.value = switchMessage;
            _rememberScheduledSwitch(_pendingProductId, _expiresOf(event));
            _finishPurchase(PurchaseOutcome.scheduled);
          } else {
            // A new plan replaces whatever the store had scheduled.
            _forgetScheduledSwitch();
            _finishPurchase(PurchaseOutcome.success);
          }
        }
        if (restore) _bumpRestoreQuietTimer();
      case IapEventType.verificationPending:
        final bool restore = _isRestoreEvent(event);
        if (restore) _restoreVerificationDone();
        final bool reply = _isPurchaseReply(event.purchase, event.productId);
        if (reply || restore) {
          infoMessage.value =
              'Your payment is pending. We\'ll activate your plan as soon as it completes.';
        }
        if (reply) _finishPurchase(PurchaseOutcome.pending);
        if (restore) _bumpRestoreQuietTimer();
      case IapEventType.verificationDeferred:
        final bool restore = _isRestoreEvent(event);
        if (restore) _restoreVerificationDone();
        final bool reply = _isPurchaseReply(event.purchase, event.productId);
        if (reply || restore) {
          infoMessage.value = 'We\'ll finish activating your plan shortly.';
        }
        if (reply) _finishPurchase(PurchaseOutcome.deferred);
        if (restore) _bumpRestoreQuietTimer();
      case IapEventType.verificationFailed:
        final bool restore = _isRestoreEvent(event);
        if (restore) _restoreVerificationDone();
        final bool reply = _isPurchaseReply(event.purchase, event.productId);
        if (!reply && !restore) {
          logSubscriptionError('background verify rejected', event.message);
          break;
        }
        String message =
            event.message ?? SubscriptionMessages.purchaseUnverified;
        if (_isExistingSubscriptionReply(event.purchase, event.productId) &&
            isAccountMismatch(reason: event.reason, message: message)) {
          message = SubscriptionMessages.storeAccountUsedElsewhere(
            isIOS: _platform == StorePlatform.apple,
          );
        }
        errorMessage.value = message;
        if (restore) {
          _restoreError = message;
          _bumpRestoreQuietTimer();
        }
        if (reply) _finishPurchase(PurchaseOutcome.failed);
      case IapEventType.purchaseCanceled:
        _finishPurchase(PurchaseOutcome.cancelled, productId: event.productId);
      case IapEventType.purchaseFailed:
        logSubscriptionError('purchase failed', event.error ?? event.message);
        if (_isCurrent(event.productId)) {
          errorMessage.value = friendlySubscriptionError(
            event.error,
            fallback: SubscriptionMessages.storeFailed,
          );
        }
        _finishPurchase(PurchaseOutcome.failed, productId: event.productId);
      case IapEventType.error:
        // Internal store problems (e.g. finishing an already-verified
        // transaction) are retried by the store; the verification outcome
        // event that follows decides what the user sees. Never fail a
        // purchase or show raw text here.
        logSubscriptionError('store', event.error ?? event.message);
      case IapEventType.storeUnavailable:
        errorMessage.value = SubscriptionMessages.storeUnavailable;
      case IapEventType.restoreFinished:
        if (_restoring) _bumpRestoreQuietTimer();
      default:
        break;
    }
  }

  /// While buying plan B, the App Store may answer with the *existing*
  /// plan-A transaction: the change is scheduled for the next renewal
  /// (downgrade / crossgrade in the subscription group). Recognised by a
  /// verified, same-group, different-product transaction that was purchased
  /// before this purchase started. Returns the copy to show, else null.
  String? _scheduledSwitchMessageFor(IapEvent event) {
    final String? pending = _pendingProductId;
    if (event.type != IapEventType.purchaseCompleted ||
        pending == null ||
        !_isExistingSubscriptionReply(event.purchase, event.productId)) {
      return null;
    }
    final Map<String, dynamic>? payload = jwsPayload(
      event.purchase!.verificationData.serverVerificationData,
    );
    final int? expiresMs = (payload?['expiresDate'] as num?)?.toInt();
    return scheduledSwitchMessage(
      newPlan: _planName(pending),
      currentPlan: _planName(event.productId),
      startsAt: expiresMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expiresMs, isUtc: true),
    );
  }

  /// True when the store answered the purchase in progress with the
  /// subscription this store account ALREADY has (another product of the
  /// same group, bought before this purchase started) — StoreKit 2 does this
  /// for "You're currently subscribed" and for scheduled plan changes.
  /// Whatever the backend says about that transaction is the answer to the
  /// current purchase; waiting for the requested product would only time out.
  ///
  /// Only a subscription that is still running can be "the existing one":
  /// an expired or refunded historical transaction (e.g. old sandbox
  /// renewals redelivered at launch) is never the store's reply.
  bool _isExistingSubscriptionReply(
    PurchaseDetails? purchase,
    String? productId,
  ) {
    final String? pending = _pendingProductId;
    final DateTime? startedAt = _purchaseStartedAt;
    if (pending == null ||
        purchase == null ||
        startedAt == null ||
        _recoveredIds.contains(purchase.purchaseID) ||
        productId == pending ||
        !LociIapProducts.all.contains(productId)) {
      return false;
    }
    final AppleTransactionInfo? info = AppleTransactionInfo.of(purchase);
    if (info != null && !info.isActiveAt(_now())) return false;
    final Map<String, dynamic>? payload = jwsPayload(
      purchase.verificationData.serverVerificationData,
    );
    final int? purchasedMs =
        (payload?['purchaseDate'] as num?)?.toInt() ??
        int.tryParse(purchase.transactionDate ?? '');
    // A transaction created after the purchase started is genuinely new
    // (e.g. a renewal), not the store's reply.
    return purchasedMs != null &&
        DateTime.fromMillisecondsSinceEpoch(
          purchasedMs,
        ).isBefore(startedAt.subtract(const Duration(seconds: 5)));
  }

  static DateTime? _expiresOf(IapEvent event) {
    final Map<String, dynamic>? payload = jwsPayload(
      event.purchase?.verificationData.serverVerificationData ?? '',
    );
    final int? ms = (payload?['expiresDate'] as num?)?.toInt();
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  void _rememberScheduledSwitch(String? productId, DateTime? until) {
    scheduledSwitchProductId.value = productId;
    scheduledSwitchAt.value = until;
    final String? user = _currentUserId();
    if (productId == null || user == null) return;
    // Without an expiry, fall back to the longest monthly period.
    final DateTime end = until ?? _now().add(const Duration(days: 31));
    unawaited(
      _switchStore
          .write(
            _switchKey,
            jsonEncode(<String, Object>{
              'user': user,
              'product': productId,
              'until': end.toUtc().toIso8601String(),
            }),
          )
          .catchError((Object e) => logSubscriptionError('save switch', e)),
    );
  }

  void _forgetScheduledSwitch() {
    if (scheduledSwitchProductId.value == null) return;
    scheduledSwitchProductId.value = null;
    scheduledSwitchAt.value = null;
    unawaited(
      _switchStore
          .delete(_switchKey)
          .catchError((Object e) => logSubscriptionError('clear switch', e)),
    );
  }

  /// Restores a store-scheduled plan change for the signed-in account; a
  /// record for another account or a past period is dropped.
  Future<void> _loadScheduledSwitch() async {
    try {
      final String? raw = await _switchStore.read(_switchKey);
      if (raw == null) return;
      final Object? json = jsonDecode(raw);
      final String? user = _currentUserId();
      if (json is! Map || user == null || json['user'] != user) return;
      final DateTime? until = DateTime.tryParse('${json['until']}');
      final Object? product = json['product'];
      if (until == null || !until.isAfter(_now()) || product is! String) {
        await _switchStore.delete(_switchKey);
        return;
      }
      if (scheduledSwitchProductId.value == null) {
        scheduledSwitchProductId.value = product;
        scheduledSwitchAt.value = until;
      }
    } catch (e) {
      logSubscriptionError('load switch', e);
    }
  }

  static String _planName(String? productId) {
    for (final StoreSubscriptionPlan plan in StoreSubscriptionPlan.catalog) {
      if (plan.productId == productId) return plan.name;
    }
    return 'your new plan';
  }

  bool _isCurrent(String? productId) =>
      _pendingProductId != null && productId == _pendingProductId;

  /// True when [purchase] is the store's answer to the purchase the user
  /// started — the only transaction allowed to end it or show its result.
  ///
  /// Same product: a brand-new transaction (bought after the purchase
  /// started) or the still-running subscription. An expired or refunded
  /// historical renewal of the same product never qualifies, so it can't
  /// fail a new purchase. Another product: see
  /// [_isExistingSubscriptionReply]. Without a StoreKit 2 payload (Google
  /// Play, store errors/cancellations) the product id decides, as before.
  bool _isPurchaseReply(PurchaseDetails? purchase, String? productId) {
    if (_pendingProductId == null || purchase == null) return false;
    if (productId != _pendingProductId) {
      return _isExistingSubscriptionReply(purchase, productId);
    }
    // Same product: recovery may pick up the very transaction being bought
    // (the app resumes when Apple's sheet closes, before it is finished), so
    // being "recovered" doesn't disqualify it — its dates do.
    final AppleTransactionInfo? info = AppleTransactionInfo.of(purchase);
    if (info == null) return true;
    if (info.revoked) return false;
    final DateTime? startedAt = _purchaseStartedAt;
    final DateTime? bought = info.purchaseDate;
    final bool boughtNow =
        startedAt != null &&
        bought != null &&
        !bought.isBefore(startedAt.subtract(const Duration(seconds: 5)));
    return boughtNow || info.isActiveAt(_now());
  }

  /// A restored transaction while Restore Purchases is running. Renewals and
  /// redeliveries that happen to arrive during a restore don't count.
  bool _isRestoreEvent(IapEvent event) =>
      _restoring && event.purchase?.status == PurchaseStatus.restored;

  // ── Purchase ─────────────────────────────────────────────────────────────

  Future<PurchaseOutcome> purchase(String productId) async {
    if (!isSupportedPlatform) {
      errorMessage.value = SubscriptionMessages.storeUnavailable;
      return PurchaseOutcome.failed;
    }
    if (isPurchasing.value || productFor(productId) == null) {
      return PurchaseOutcome.failed;
    }
    final String userId = _currentUserId() ?? '';
    if (userId.isEmpty) {
      errorMessage.value = 'Sign in to subscribe.';
      return PurchaseOutcome.failed;
    }

    errorMessage.value = null;
    infoMessage.value = null;
    isAwaitingApproval.value = false;
    isActivating.value = false;
    isPurchasing.value = true;
    _purchaseClock = Stopwatch()..start();
    _lastMarkMs = 0;
    final Completer<PurchaseOutcome> result = Completer<PurchaseOutcome>();
    _purchaseResult = result;
    _pendingProductId = productId;
    _purchaseStartedAt = _now();

    try {
      final String? token = await _accountToken(userId);
      if (token == null) {
        // Fail closed: a purchase without the account token can't be tied
        // to this Loci account and could be claimed by whoever verifies it
        // first (e.g. another account signed in later on this device).
        errorMessage.value = SubscriptionMessages.storeFailed;
        _finishPurchase(PurchaseOutcome.failed);
      } else if (await checkStoreAccount()) {
        // Don't open the store sheet for a purchase that can't succeed.
        errorMessage.value = SubscriptionMessages.storeAccountUsedElsewhere(
          isIOS: _platform == StorePlatform.apple,
        );
        _finishPurchase(PurchaseOutcome.failed);
      } else {
        final bool started = await _iapService.purchase(
          productId,
          applicationUserName: token,
        );
        if (!started) _finishPurchase(PurchaseOutcome.failed);
      }
    } on IapOwnedByAnotherAccountException {
      storeAccountInUseElsewhere.value = true;
      errorMessage.value = SubscriptionMessages.storeAccountUsedElsewhere(
        isIOS: _platform == StorePlatform.apple,
      );
      _finishPurchase(PurchaseOutcome.failed);
    } on IapStoreLookupException catch (error) {
      logSubscriptionError('purchase lookup', error);
      errorMessage.value = SubscriptionMessages.storeOffline;
      _finishPurchase(PurchaseOutcome.failed);
    } catch (error) {
      logSubscriptionError('purchase', error);
      errorMessage.value = friendlySubscriptionError(
        error,
        fallback: SubscriptionMessages.storeFailed,
      );
      _finishPurchase(PurchaseOutcome.failed);
    }

    if (!result.isCompleted) _armPurchaseTimeout(result);
    return result.future;
  }

  bool _appInForeground = true;
  Timer? _purchaseTimer;

  /// The store gives no answer: report "still processing" after
  /// [_purchaseTimeout] — but never while the store sheet is still open (the
  /// app is inactive/paused then; the user may be typing card details).
  void _armPurchaseTimeout(Completer<PurchaseOutcome> result) {
    _purchaseTimer?.cancel();
    _purchaseTimer = Timer(_purchaseTimeout, () {
      if (result.isCompleted || !identical(_purchaseResult, result)) return;
      if (!_appInForeground) {
        _armPurchaseTimeout(result);
        return;
      }
      // Still pending in the store; the stream + queue keep handling it.
      infoMessage.value =
          'Your purchase is still being processed. We\'ll activate your plan once it completes.';
      _finishPurchase(PurchaseOutcome.pending);
    });
  }

  /// Account token binds a purchase to this Loci account; null when it
  /// couldn't be fetched (purchases then refuse to start).
  Future<String?> _accountToken(String userId) async {
    try {
      return await _service.getAccountToken(userId);
    } catch (_) {
      return null;
    }
  }

  void _finishPurchase(PurchaseOutcome outcome, {String? productId}) {
    if (productId != null && productId != _pendingProductId) return;
    final Completer<PurchaseOutcome>? result = _purchaseResult;
    _purchaseResult = null;
    _pendingProductId = null;
    _purchaseTimer?.cancel();
    _purchaseTimer = null;
    isPurchasing.value = false;
    isAwaitingApproval.value = false;
    isActivating.value = false;
    // Success is timed until its screen shows (see the details screen).
    if (outcome != PurchaseOutcome.success) {
      markPurchaseStep('ended: ${outcome.name}', end: true);
    }
    if (result != null && !result.isCompleted) result.complete(outcome);
  }

  // ── Restore ──────────────────────────────────────────────────────────────

  Completer<RestoreOutcome>? _restoreResult;

  /// Restores store purchases and completes once the backend has answered
  /// for every restored transaction.
  Future<RestoreOutcome> restorePurchases() async {
    if (_restoring) {
      return _restoreResult?.future ?? Future.value(RestoreOutcome.failed);
    }
    if (!isSupportedPlatform) {
      errorMessage.value = SubscriptionMessages.storeUnavailable;
      return RestoreOutcome.failed;
    }
    final String userId = _currentUserId() ?? '';
    if (userId.isEmpty) {
      errorMessage.value = 'Sign in to restore purchases.';
      return RestoreOutcome.failed;
    }
    final Completer<RestoreOutcome> result = Completer<RestoreOutcome>();
    _restoreResult = result;
    errorMessage.value = null;
    infoMessage.value = null;
    _restoring = true;
    isRestoring.value = true;
    _restoredOk = 0;
    _restoreInFlight = 0;
    _restoreError = null;
    try {
      final String? token = await _accountToken(userId);
      await _iapService.restorePurchases(applicationUserName: token);
      _bumpRestoreQuietTimer();
    } catch (error) {
      logSubscriptionError('restore', error);
      errorMessage.value = friendlySubscriptionError(
        error,
        fallback: SubscriptionMessages.restoreFailed,
      );
      _endRestore(RestoreOutcome.failed);
    }
    return result.future;
  }

  /// Restored items arrive on the purchase stream; finish once it has been
  /// quiet for [_restoreQuietPeriod].
  void _bumpRestoreQuietTimer() {
    _restoreQuietTimer?.cancel();
    _restoreQuietTimer = Timer(_restoreQuietPeriod, () async {
      // Still waiting on the backend for a restored transaction; its outcome
      // event re-arms this timer.
      if (_restoreInFlight > 0) return;
      await _safeRefreshStatus();
      final RestoreOutcome outcome;
      if (_restoredOk > 0) {
        errorMessage.value = null;
        infoMessage.value = 'Your purchases have been restored.';
        outcome = RestoreOutcome.restored;
      } else if (_restoreError != null) {
        errorMessage.value = _restoreError;
        outcome = RestoreOutcome.inactive;
      } else if (infoMessage.value == null) {
        infoMessage.value = 'No purchases to restore.';
        outcome = RestoreOutcome.nothing;
      } else {
        // Pending / deferred activation message already set.
        outcome = RestoreOutcome.pending;
      }
      _endRestore(outcome);
    });
  }

  void _restoreVerificationDone() {
    if (_restoreInFlight > 0) _restoreInFlight--;
  }

  void _endRestore(RestoreOutcome outcome) {
    _restoreQuietTimer?.cancel();
    _restoreQuietTimer = null;
    _restoring = false;
    isRestoring.value = false;
    final Completer<RestoreOutcome>? result = _restoreResult;
    _restoreResult = null;
    if (result != null && !result.isCompleted) result.complete(outcome);
  }

  // ── Plans retry ──────────────────────────────────────────────────────────

  /// No store product loaded (offline, store hiccup) — the plans screen
  /// offers "Try again".
  bool get plansUnavailable =>
      monthlyProduct.value == null && yearlyProduct.value == null;

  Future<void> retryLoadingPlans() async {
    if (isLoading.value || !isSupportedPlatform) return;
    isLoading.value = true;
    errorMessage.value = null;
    try {
      await _iapService.initialize();
      if (!_iapService.isAvailable) {
        errorMessage.value = SubscriptionMessages.storeUnavailable;
        return;
      }
      if (plansUnavailable) await _iapService.reloadProducts();
      _updateProducts();
      errorMessage.value = plansUnavailable
          ? SubscriptionMessages.plansUnavailable
          : null;
    } catch (error) {
      logSubscriptionError('reload plans', error);
      errorMessage.value = friendlySubscriptionError(
        error,
        fallback: SubscriptionMessages.plansUnavailable,
      );
    } finally {
      isLoading.value = false;
    }
  }

  /// User-facing text for an error. Never shows a raw platform exception or
  /// native stack trace (e.g. StoreKit's `PlatformException(unknown,
  /// StoreKitError, Stacktrace: …)` when the Apple ID is already subscribed).
  @visibleForTesting
  static String friendlyError(Object error) => _friendly(error);

  static String _friendly(Object error) => friendlySubscriptionError(
    error,
    fallback: SubscriptionMessages.storeFailed,
  );

  @override
  void onClose() {
    if (_observeLifecycle) WidgetsBinding.instance.removeObserver(this);
    _restoreQuietTimer?.cancel();
    for (final StreamSubscription<Object?> sub in _subs) {
      sub.cancel();
    }
    _iapService.dispose();
    super.onClose();
  }
}

/// Whether a verify rejection means the store purchase belongs to another Loci
/// account. Uses the server's `reason`; older servers only say it in the
/// message text.
@visibleForTesting
bool isAccountMismatch({String? reason, String? message}) {
  if (reason != null && reason.isNotEmpty) {
    return reason == PurchaseRejectionReasons.accountMismatch;
  }
  return RegExp(
    r'(another|different).*account',
    caseSensitive: false,
  ).hasMatch(message ?? '');
}
