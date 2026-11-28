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
  }) : _rateCards = _byCurrency(rateCards);

  final InspectionBackend backend;
  final AiEngine ai;
  final GuidanceRetriever guidance;
  final FirestoreCatalog? catalog;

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
    return AppServices(
      backend: FirebaseBackend(),
      ai: HybridAiEngine(
        onDevice: createOnDeviceEngine(),
        cloud: GeminiCloudEngine(),
      ),
      guidance: LocalGuidanceRetriever(catalog.loadGuidance),
      rateCards: await catalog.loadRateCards(),
      catalog: catalog,
      auth: auth,
      push: PushService.supported ? PushService() : null,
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
