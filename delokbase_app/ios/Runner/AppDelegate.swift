import Flutter
import UIKit
import FirebaseAILogic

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

/// Firebase Apple SDK 13 uses Apple's LanguageModelSession for local text and,
/// on iOS 27+, Firebase's GeminiLanguageModel for cloud fallback.
final class FoundationModelsChannel: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "delokbase/hybrid_ai", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(FoundationModelsChannel(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    #if canImport(FoundationModels)
    if #available(iOS 26, *) {
      let localReady = SystemLanguageModel.default.availability == .available
      switch call.method {
      case "isAvailable":
        if #available(iOS 27, *) { result(true) } else { result(localReady) }
      case "generate":
        guard let args = call.arguments as? [String: Any],
              let prompt = args["prompt"] as? String, let model = args["model"] as? String else {
          result(FlutterError(code: "bad_args", message: "Missing generation parameters", details: nil))
          return
        }
        let useAgentPlatform = args["useAgentPlatform"] as? Bool ?? false
        let location = args["agentPlatformLocation"] as? String ?? "global"
        Task { @MainActor in
          if localReady {
            do {
              let answer = try await LanguageModelSession(model: SystemLanguageModel.default).respond(to: prompt)
              result(["text": answer.content, "runtime": "apple-foundation-models"])
              return
            } catch {
              // A device can lose the model or exceed its context window.
            }
          }
          if #available(iOS 27, *) {
            do {
              let backend: Backend = useAgentPlatform ? .agentPlatform(location: location) : .googleAI()
              let gemini = FirebaseAI.firebaseAI(
                backend: backend, useLimitedUseAppCheckTokens: true
              ).geminiLanguageModel(name: model)
              let answer = try await LanguageModelSession(model: gemini).respond(to: prompt)
              result(["text": answer.content, "runtime": "gemini-cloud"])
            } catch {
              result(FlutterError(code: "cloud_inference", message: error.localizedDescription, details: nil))
            }
          } else {
            result(FlutterError(code: "unavailable", message: "Use Firebase cloud inference", details: nil))
          }
        }
      default: result(FlutterMethodNotImplemented)
      }
      return
    }
    #endif
    if call.method == "isAvailable" { result(false) } else { result(FlutterMethodNotImplemented) }
  }
}
