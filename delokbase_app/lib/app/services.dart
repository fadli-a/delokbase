import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../core/util/format.dart';
import '../data/ai/hybrid_ai_engine.dart';
import '../data/ai/on_device_engine.dart';
import '../data/catalog/firestore_catalog.dart';
import '../data/firebase/firebase_backend.dart';
import '../data/firebase/auth_service.dart';
import '../data/firebase/push_service.dart';
import '../data/firebase/gemini_cloud_engine.dart';
import '../data/rag/local_guidance_retriever.dart';
import '../domain/cost_calculator.dart';
import '../domain/models.dart';
import '../domain/services.dart';

class AppServices extends ChangeNotifier {
  AppServices({
    required this.backend,
    required this.ai,
    required this.guidance,
    required List<RateCard> rateCards,
    this.catalog,
    this.auth,
    this.push,
    this._rateOverrides = const [],
    ValueNotifier<ChatQuota?>? chatQuota,
  }) : _rateCards = _byCurrency(rateCards),
       chatQuota = chatQuota ?? ValueNotifier<ChatQuota?>(null);

  final InspectionBackend backend;
  final AiEngine ai;
  final GuidanceRetriever guidance;
  final FirestoreCatalog? catalog;

  /// Latest remaining daily cloud chat quota (null until the first cloud turn).
  final ValueNotifier<ChatQuota?> chatQuota;

  /// Signed-in account; null in widget tests.
  final AuthService? auth;

  /// Push notifications for this device; null where unsupported and in tests.
  final PushService? push;

  /// Unregisters push for this device, then signs out.
  Future<void> signOut() async {
    await push?.stop();
    await auth?.signOut();
  }
  Map<String, RateCard> _rateCards;

  static Map<String, RateCard> _byCurrency(List<RateCard> cards) =>
      Map.unmodifiable({for (final card in cards) card.currency: card});

  Map<String, RateCard> get rateCards => _rateCards;

  List<RateOverride> _rateOverrides;

  /// The inspector's own unit rates, all currencies.
  List<RateOverride> get rateOverrides => _rateOverrides;

  Future<void> refreshRateOverrides() async {
    final source = catalog;
    if (source == null) return;
    _rateOverrides = await source.loadRateOverrides();
    notifyListeners();
  }

  /// Saves a custom rate and reloads them (in tests, without a catalog,
  /// keeps it in memory).
  Future<void> saveRateOverride(RateOverride o) async {
    final source = catalog;
    if (source == null) {
      _rateOverrides = [
        ..._rateOverrides.where((x) => RateOverride.keyOf(x.currency, x.category, x.element, x.name) != RateOverride.keyOf(o.currency, o.category, o.element, o.name)),
        o,
      ];
      notifyListeners();
      return;
    }
    await source.saveRateOverride(o);
    await refreshRateOverrides();
  }

  /// Removes one of the inspector's own rates.
  Future<void> removeRateOverride(RateOverride o) async {
    final source = catalog;
    if (source == null) {
      final key = RateOverride.keyOf(o.currency, o.category, o.element, o.name);
      _rateOverrides = [
        for (final x in _rateOverrides)
          if (RateOverride.keyOf(x.currency, x.category, x.element, x.name) != key) x,
      ];
      notifyListeners();
      return;
    }
    await source.removeRateOverride(o.id);
    await refreshRateOverrides();
  }

  /// Saves and removes several of the inspector's own rates at once (the
  /// element rates of a rate card).
  Future<void> writeRateOverrides({List<RateOverride> upserts = const [], List<RateOverride> removals = const []}) async {
    final source = catalog;
    if (source == null) {
      String key(RateOverride o) => RateOverride.keyOf(o.currency, o.category, o.element, o.name);
      final drop = {for (final o in [...upserts, ...removals]) key(o)};
      _rateOverrides = [
        for (final x in _rateOverrides)
          if (!drop.contains(key(x))) x,
        ...upserts,
      ];
      notifyListeners();
      return;
    }
    await source.writeRateOverrides(upserts: upserts, removals: removals);
    await refreshRateOverrides();
  }

  /// Saves [draft] as the inspector's rate card for its currency and makes
  /// it the current one (in tests, without a catalog, in memory).
  Future<RateCard> saveRateCard(RateCard draft) async {
    final source = catalog;
    final RateCard saved;
    if (source == null) {
      saved = draft.withVersion('personal-local-${DateTime.now().microsecondsSinceEpoch}');
      _rateCards = Map.unmodifiable({..._rateCards, saved.currency: saved});
      notifyListeners();
      return saved;
    }
    saved = await source.saveRateCard(draft);
    await refreshRateCards();
    return saved;
  }

  final List<DamageName> _localDamageNames = [];

  /// The damage catalog: project defaults per element and the inspector's own.
  Future<List<DamageName>> loadDamageNames() async =>
      await catalog?.loadDamageNames() ?? List.unmodifiable(_localDamageNames);

  Future<DamageName> addDamageName({required String element, required String name, required DamageType category}) async {
    final source = catalog;
    if (source != null) return source.addDamageName(element: element, name: name, category: category);
    final d = DamageName(
      id: 'local-${_localDamageNames.length}',
      element: element,
      name: name.trim(),
      category: category,
      custom: true,
    );
    _localDamageNames.add(d);
    return d;
  }

  Future<void> removeDamageName(DamageName d) async {
    final source = catalog;
    if (source == null) {
      _localDamageNames.removeWhere((x) => x.id == d.id);
      return;
    }
    await source.removeDamageName(d.id);
  }

  Future<void> refreshRateCards() async {
    final source = catalog;
    if (source == null) return;
    _rateCards = _byCurrency(await source.loadRateCards());
    notifyListeners();
  }

  List<String> get currencies {
    final order = Fmt.currencies.keys.toList();
    int rank(String code) =>
        order.contains(code) ? order.indexOf(code) : order.length;
    return rateCards.keys.toList()..sort((a, b) {
      final difference = rank(a).compareTo(rank(b));
      return difference == 0 ? a.compareTo(b) : difference;
    });
  }

  String get defaultCurrency =>
      rateCards.containsKey('IDR') ? 'IDR' : (currencies.firstOrNull ?? '');

  RateCard rateCardFor(String currency) =>
      rateCards[currency] ??
      (throw StateError('No rate card is available for $currency.'));

  /// Services for the signed-in [uid]. Firebase is already initialized.
  static Future<AppServices> create(String uid, {required AuthService auth}) async {
    final catalog = FirestoreCatalog(FirebaseFirestore.instance, uid);
    final backend = FirebaseBackend();
    final chatQuota = ValueNotifier<ChatQuota?>(null);
    return AppServices(
      backend: backend,
      ai: HybridAiEngine(
        onDevice: createOnDeviceEngine(),
        cloud: GeminiCloudEngine(),
        beforeCloudChat: () async {
          chatQuota.value = await backend.consumeChatQuota();
        },
      ),
      guidance: LocalGuidanceRetriever(catalog.loadGuidance),
      rateCards: await catalog.loadRateCards(),
      rateOverrides: await catalog.loadRateOverrides(),
      catalog: catalog,
      auth: auth,
      push: PushService.supported ? PushService() : null,
      chatQuota: chatQuota,
    );
  }
}

class ServicesScope extends InheritedNotifier<AppServices> {
  const ServicesScope({
    super.key,
    required AppServices services,
    required super.child,
  }) : super(notifier: services);

  static AppServices of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ServicesScope>()!.notifier!;
}
