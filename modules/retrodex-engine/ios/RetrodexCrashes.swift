import Foundation
import MetricKit

/// Crashes of the engine (or of the app) become a report by themselves, as on
/// Android: at the next start iOS hands over what stopped the app, with the
/// calls that led there, and the log the game had written until then is added.
final class RetrodexCrashes: NSObject, MXMetricManagerSubscriber {
  static let shared = RetrodexCrashes()

  func start() {
    MXMetricManager.shared.add(self)
  }

  func didReceive(_ payloads: [MXDiagnosticPayload]) {
    for crash in payloads.flatMap({ $0.crashDiagnostics ?? [] }) {
      let frames = Self.frames(crash.callStackTree.jsonRepresentation())
      var message = "iOS crash: signal \(crash.signal?.intValue ?? 0), exception \(crash.exceptionType?.intValue ?? 0)"
      if let reason = crash.terminationReason { message += ", \(reason)" }
      if #available(iOS 17.0, *), let reason = crash.exceptionReason { message += ", \(reason.composedMessage)" }
      // The first call of the app itself tells one crash from another.
      if let own = frames.first(where: { $0.hasPrefix("Retrodex") }) { message += " at \(own)" }
      var report: [String: Any] = [
        "kind": "native",
        "message": String(message.prefix(900)),
        "backtrace": frames.prefix(80).joined(separator: "\n"),
        "extra": ["crash_build": crash.metaData.applicationBuildVersion, "crash_os": crash.metaData.osVersion],
      ]
      if let last = RetrodexEngineLog.lastRun {
        report["game_path"] = last.game
        report["log_tail"] = String(last.log.suffix(8000))
      }
      guard let data = try? JSONSerialization.data(withJSONObject: report),
            let json = String(data: data, encoding: .utf8) else { continue }
      RetrodexReports.save(json)
    }
  }

  /// The calls of the thread that crashed, innermost first: "library +offset",
  /// to be read with the build's symbols.
  static func frames(_ tree: Data) -> [String] {
    guard let root = (try? JSONSerialization.jsonObject(with: tree)) as? [String: Any],
          let stacks = root["callStacks"] as? [[String: Any]] else { return [] }
    let stack = stacks.first { $0["threadAttributed"] as? Bool == true } ?? stacks.first
    var found: [String] = []
    var frame = (stack?["callStackRootFrames"] as? [[String: Any]])?.first
    while let f = frame, found.count < 200 {
      let offset = (f["offsetIntoBinaryTextSegment"] as? NSNumber)?.intValue ?? 0
      found.append("\(f["binaryName"] as? String ?? "?") +\(offset)")
      frame = (f["subFrames"] as? [[String: Any]])?.first
    }
    return found
  }
}
