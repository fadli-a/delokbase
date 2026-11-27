import Flutter
import UIKit

#if canImport(FoundationModels)
import FoundationModels
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FoundationModelsChannel") {
      FoundationModelsChannel.register(with: registrar)
    }
  }
}

/// Apple Foundation Models for on-device text generation (step 06, repair
/// guidance). Dart side: lib/data/ai/apple_foundation_models_engine.dart.
/// Photos are analysed by Gemini cloud on iOS, so only text is exposed here.
final class FoundationModelsChannel: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "delokbase/foundation_models", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(FoundationModelsChannel(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isAvailable":
      result(Self.isAvailable())
    case "generate":
      guard let args = call.arguments as? [String: Any], let prompt = args["prompt"] as? String
      else {
        result(FlutterError(code: "bad_args", message: "Missing prompt", details: nil))
        return
      }
      Self.generate(prompt: prompt, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func isAvailable() -> Bool {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      if case .available = SystemLanguageModel.default.availability { return true }
    }
    #endif
    return false
  }

  private static func generate(prompt: String, result: @escaping FlutterResult) {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      Task {
        do {
          let session = LanguageModelSession()
          let response = try await session.respond(to: prompt)
          await MainActor.run { result(response.content) }
        } catch {
          await MainActor.run {
            result(FlutterError(code: "generation_failed", message: "\(error)", details: nil))
          }
        }
      }
      return
    }
    #endif
    result(FlutterError(code: "unavailable", message: "Foundation Models not available", details: nil))
  }
}
