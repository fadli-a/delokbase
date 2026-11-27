import 'dart:convert';

import 'package:flutter/services.dart' show AssetManifest, rootBundle;
import 'package:material_ui/material_ui.dart';

import '../core/util/format.dart';
import '../data/ai/hybrid_ai_engine.dart';
import '../data/ai/on_device_engine.dart';
import '../data/demo/demo_ai_engine.dart';
import '../data/demo/demo_backend.dart';
import '../data/firebase/firebase_backend.dart';
import '../data/firebase/firebase_bootstrap.dart';
import '../data/firebase/gemini_cloud_engine.dart';
import '../data/rag/local_guidance_retriever.dart';
import '../domain/cost_calculator.dart';
import '../domain/services.dart';

/// Everything the screens need, chosen once at startup.
class AppServices {
  AppServices({required this.backend, required this.ai, required this.guidance, required List<RateCard> rateCards})
    : rateCards = {
        // Latest version per currency.
        for (final c in [...rateCards]..sort((a, b) => a.version.compareTo(b.version))) c.currency: c,
      };

  final InspectionBackend backend;
  final AiEngine ai;
  final GuidanceRetriever guidance;

  /// Current rate card per currency code. prepareReport is called with the
  /// version of the card matching the inspection's currency.
  final Map<String, RateCard> rateCards;

  /// Currencies an inspection can be priced in (one rate card each), in the
  /// order of [Fmt.currencies]; codes without display info go last.
  List<String> get currencies {
    final order = Fmt.currencies.keys.toList();
    int rank(String c) => order.contains(c) ? order.indexOf(c) : order.length;
    return rateCards.keys.toList()..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  /// IDR when available, otherwise the first currency with a rate card.
  String get defaultCurrency => rateCards.containsKey('IDR') ? 'IDR' : rateCards.keys.first;

  RateCard rateCardFor(String currency) => rateCards[currency] ?? rateCards[defaultCurrency]!;

  /// Every JSON under assets/rate_cards/, so adding a currency is adding a
  /// file (see tool/generate_rate_cards.py).
  static Future<List<RateCard>> _loadRateCards() async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final paths = manifest.listAssets().where((p) => p.startsWith('assets/rate_cards/') && p.endsWith('.json'));
    return [
      for (final path in paths)
        RateCard.fromJson(jsonDecode(await rootBundle.loadString(path)) as Map<String, Object?>),
    ];
  }

  /// `--dart-define=DELOK_BACKEND=firebase` selects the real backend;
  /// anything else runs the self-contained demo.
  static Future<AppServices> create({String? backend}) async {
    final mode = backend ?? const String.fromEnvironment('DELOK_BACKEND', defaultValue: 'demo');
    final cards = await _loadRateCards();
    final retriever = LocalGuidanceRetriever();

    if (mode == 'firebase') {
      await bootstrapFirebase();
      return AppServices(
        backend: FirebaseBackend(),
        ai: HybridAiEngine(onDevice: createOnDeviceEngine(), cloud: GeminiCloudEngine()),
        guidance: retriever,
        rateCards: cards,
      );
    }
    return AppServices(
      backend: DemoBackend(rateCards: cards),
      // Demo still tries the real on-device model first when the browser or
      // phone has one; otherwise the deterministic demo engine answers.
      ai: HybridAiEngine(onDevice: createOnDeviceEngine(), cloud: const DemoAiEngine()),
      guidance: retriever,
      rateCards: cards,
    );
  }
}

class ServicesScope extends InheritedWidget {
  const ServicesScope({super.key, required this.services, required super.child});
  final AppServices services;

  static AppServices of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ServicesScope>()!.services;

  @override
  bool updateShouldNotify(ServicesScope oldWidget) => services != oldWidget.services;
}
