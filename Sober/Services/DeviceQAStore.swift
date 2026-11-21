#if INTERNAL_BUILD
import Foundation

/// Device QA results as one small JSON file beside the research sessions, so
/// "Delete local research data" removes it with everything else and the
/// research export can pick it up. Internal builds only.
enum DeviceQAStore {
  static let fileName = "device-qa-v1.json"

  static func fileURL(in directory: URL = ResearchSessionStore.defaultDirectoryURL) -> URL {
    directory.appendingPathComponent(fileName)
  }

  /// Nil when nothing has been saved, and when the file cannot be read: a
  /// damaged checklist is started again rather than blocking the tool.
  static func load(from directory: URL = ResearchSessionStore.defaultDirectoryURL) -> DeviceQAReport? {
    guard let data = try? Data(contentsOf: fileURL(in: directory)),
      let report = try? decoder().decode(DeviceQAReport.self, from: data),
      report.schemaVersion == DeviceQAReport.currentSchemaVersion
    else { return nil }
    return report
  }

  static func save(
    _ report: DeviceQAReport, to directory: URL = ResearchSessionStore.defaultDirectoryURL
  ) throws {
    let fileManager = FileManager.default
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = fileURL(in: directory)
    try encoder().encode(report).write(to: url, options: .atomic)
    #if os(iOS)
    try? fileManager.setAttributes(
      [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
    #endif
  }

  static func delete(from directory: URL = ResearchSessionStore.defaultDirectoryURL) {
    try? FileManager.default.removeItem(at: fileURL(in: directory))
  }

  private static func encoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
  }

  private static func decoder() -> JSONDecoder { JSONDecoder() }
}
#endif
