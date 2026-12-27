import Foundation
import SwiftUI
import CallKit
import Combine
import UniformTypeIdentifiers

enum AppInfo {
    static var displayName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? "Caller Guard"
    }

    static var versionString: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case vi, en
    var id: String { rawValue }
    var locale: Locale { Locale(identifier: rawValue) }
}

enum AppTheme: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct CountryPreset: Identifiable, Hashable {
    let code: String
    let flag: String
    let name: String
    var id: String { code }

    static let all: [CountryPreset] = [
        CountryPreset(code: "84", flag: "🇻🇳", name: "Vietnam"),
        CountryPreset(code: "1",  flag: "🇺🇸", name: "US / Canada"),
        CountryPreset(code: "81", flag: "🇯🇵", name: "Japan"),
        CountryPreset(code: "82", flag: "🇰🇷", name: "South Korea"),
        CountryPreset(code: "44", flag: "🇬🇧", name: "UK"),
        CountryPreset(code: "61", flag: "🇦🇺", name: "Australia"),
        CountryPreset(code: "65", flag: "🇸🇬", name: "Singapore"),
        CountryPreset(code: "66", flag: "🇹🇭", name: "Thailand")
    ]
}

@MainActor
final class AppSettings: ObservableObject {
    private static let viBundle: Bundle = {
        Bundle.main.path(forResource: "vi", ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }()
    private static let enBundle: Bundle? = {
        Bundle.main.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:))
    }()

    @AppStorage("appLanguage") var languageRaw: String = AppLanguage.vi.rawValue {
        didSet { objectWillChange.send() }
    }
    @AppStorage("appTheme") var themeRaw: String = AppTheme.system.rawValue {
        didSet { objectWillChange.send() }
    }
    @AppStorage("defaultCountryCode") var defaultCountryCode: String = "84" {
        didSet {
            UserDefaults(suiteName: appGroupID)?.set(defaultCountryCode, forKey: "defaultCountryCode")
            objectWillChange.send()
        }
    }

    var language: AppLanguage {
        get { AppLanguage(rawValue: languageRaw) ?? .vi }
        set { languageRaw = newValue.rawValue }
    }

    var theme: AppTheme {
        get { AppTheme(rawValue: themeRaw) ?? .system }
        set { themeRaw = newValue.rawValue }
    }

    var currentCountryLabel: String {
        if let preset = CountryPreset.all.first(where: { $0.code == defaultCountryCode }) {
            return "\(preset.flag) +\(preset.code)"
        }
        return "+\(defaultCountryCode)"
    }

    func text(_ key: String, _ args: CVarArg...) -> String {
        let format: String
        switch language {
        case .vi:
            format = NSLocalizedString(key, bundle: Self.viBundle, comment: "")
        case .en:
            format = Self.enBundle.map { NSLocalizedString(key, bundle: $0, comment: "") } ?? key
        }
        guard !args.isEmpty else { return format }
        return String(format: format, locale: language.locale, arguments: args)
    }
}

enum BlockKind: String, Codable { case number, prefix }
enum RuleAction: String, Codable { case block, identify }

struct BlockRule: Identifiable, Codable, Hashable {
    var id = UUID()
    var kind: BlockKind
    var action: RuleAction = .block
    var value: String
    var totalLength: Int?
    var note: String = ""
    var isEnabled: Bool = true

    init(id: UUID = UUID(), kind: BlockKind, action: RuleAction = .block, value: String, totalLength: Int? = nil, note: String = "", isEnabled: Bool = true) {
        self.id = id
        self.kind = kind
        self.action = action
        self.value = value
        self.totalLength = totalLength
        self.note = note
        self.isEnabled = isEnabled
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, action, value, totalLength, note, isEnabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decode(BlockKind.self, forKey: .kind)
        action = try c.decodeIfPresent(RuleAction.self, forKey: .action) ?? .block
        value = try c.decode(String.self, forKey: .value)
        totalLength = try c.decodeIfPresent(Int.self, forKey: .totalLength)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
    }
}

struct RulesBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(rules: [BlockRule]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.data = (try? encoder.encode(rules)) ?? Data("[]".utf8)
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Shared with the Call Directory extension through an App Group.
let appGroupID = "group.com.qcaller.shared"
let callDirectoryExtensionID = "com.qcaller.app.CallDirectory"

@MainActor
final class BlockStore: ObservableObject {
    @Published var rules: [BlockRule] = [] { didSet { save() } }
    @Published var statusKey = ""
    @Published var statusArg: String?
    @Published var isEnabled = false
    @Published var showEnableAlert = false
    @Published var loadedCount: Int = 0
    @Published var hasAppGroup: Bool = false

    private let defaults: UserDefaults
    private var didPromptEnable = false
    private var reloadTask: Task<Void, Never>?

    init() {
        self.defaults = UserDefaults(suiteName: appGroupID) ?? .standard
        self.hasAppGroup = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
        if let d = defaults.data(forKey: "rules"),
           var r = try? JSONDecoder().decode([BlockRule].self, from: d) {
            var migrated = false
            for i in r.indices {
                let norm = Self.normalize(r[i].value, countryCode: "84")
                if norm != r[i].value {
                    r[i].value = norm
                    migrated = true
                }
            }
            rules = r
            if migrated, let encoded = try? JSONEncoder().encode(r) {
                defaults.set(encoded, forKey: "rules")
            }
        }
        loadedCount = defaults.integer(forKey: "lastLoadedCount")
    }

    func formattedStatus(using settings: AppSettings) -> String {
        guard !statusKey.isEmpty else { return "" }
        if let arg = statusArg { return settings.text(statusKey, arg) }
        return settings.text(statusKey)
    }

    private func save() {
        if let d = try? JSONEncoder().encode(rules) { defaults.set(d, forKey: "rules") }
        scheduleReload()
    }

    static func digits(_ s: String) -> String { s.filter(\.isNumber) }

    static func powerOf10(_ exp: Int) -> Int {
        guard exp > 0 else { return 1 }
        return (0..<exp).reduce(1) { acc, _ in acc * 10 }
    }

    static func normalize(_ raw: String, countryCode: String = "84") -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let d = digits(trimmed)
        if trimmed.hasPrefix("+") { return d }
        if d.hasPrefix("00") { return String(d.dropFirst(2)) }
        if d.hasPrefix("0") { return countryCode + String(d.dropFirst()) }
        return d
    }

    static func parseBulkNumbers(_ text: String, countryCode: String = "84") -> [String] {
        let separators = CharacterSet(charactersIn: "\n\r,;")
        var seen = Set<String>()
        var result: [String] = []
        for token in text.components(separatedBy: separators) {
            let norm = normalize(token, countryCode: countryCode)
            if norm.count >= 5, seen.insert(norm).inserted {
                result.append(norm)
            }
        }
        return result
    }

    func hasDuplicate(kind: BlockKind, action: RuleAction, value: String, totalLength: Int?, excluding id: UUID? = nil) -> Bool {
        rules.contains { r in
            r.id != id
                && r.kind == kind
                && r.action == action
                && r.value == value
                && (kind == .number || r.totalLength == totalLength)
        }
    }

    @discardableResult
    func addNumber(_ raw: String, countryCode: String = "84", action: RuleAction = .block, note: String = "") -> Bool {
        let d = Self.normalize(raw, countryCode: countryCode)
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !d.isEmpty, !(action == .identify && trimmedNote.isEmpty),
              !hasDuplicate(kind: .number, action: action, value: d, totalLength: nil) else { return false }
        rules.insert(BlockRule(kind: .number, action: action, value: d, note: trimmedNote), at: 0)
        return true
    }

    @discardableResult
    func addPrefix(_ raw: String, totalLength: Int, countryCode: String = "84", action: RuleAction = .block, note: String = "") -> Bool {
        let d = Self.normalize(raw, countryCode: countryCode)
        let maxMissing = action == .identify ? 5 : 6
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !d.isEmpty, totalLength > d.count, totalLength - d.count <= maxMissing,
              !(action == .identify && trimmedNote.isEmpty),
              !hasDuplicate(kind: .prefix, action: action, value: d, totalLength: totalLength) else { return false }
        rules.insert(BlockRule(kind: .prefix, action: action, value: d, totalLength: totalLength, note: trimmedNote), at: 0)
        return true
    }

    func addBulkNumbers(_ rawText: String, countryCode: String = "84", action: RuleAction = .block, note: String = "") -> Int {
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if action == .identify && trimmedNote.isEmpty { return 0 }
        let numbers = Self.parseBulkNumbers(rawText, countryCode: countryCode)
        let existing = Set(rules.filter { $0.kind == .number && $0.action == action }.map(\.value))
        let newRules = numbers
            .filter { !existing.contains($0) }
            .map { BlockRule(kind: .number, action: action, value: $0, note: trimmedNote) }
        guard !newRules.isEmpty else { return 0 }
        rules.insert(contentsOf: newRules, at: 0)
        return newRules.count
    }

    func updateRule(_ updated: BlockRule) {
        guard let idx = rules.firstIndex(where: { $0.id == updated.id }) else { return }
        rules[idx] = updated
    }

    func setEnabled(_ id: UUID, enabled: Bool) {
        guard let idx = rules.firstIndex(where: { $0.id == id }), rules[idx].isEnabled != enabled else { return }
        rules[idx].isEnabled = enabled
    }

    func importBackup(from url: URL) throws -> Int {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let decoded = try JSONDecoder().decode([BlockRule].self, from: data)
        var newItems: [BlockRule] = []
        for var r in decoded {
            r.id = UUID()
            let dupInStore = hasDuplicate(kind: r.kind, action: r.action, value: r.value, totalLength: r.totalLength)
            let dupInBatch = newItems.contains {
                $0.kind == r.kind && $0.action == r.action && $0.value == r.value && ($0.kind == .number || $0.totalLength == r.totalLength)
            }
            if !dupInStore && !dupInBatch {
                newItems.append(r)
            }
        }
        if !newItems.isEmpty {
            rules.insert(contentsOf: newItems, at: 0)
        }
        return newItems.count
    }

    func checkStatus() {
        hasAppGroup = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
        loadedCount = defaults.integer(forKey: "lastLoadedCount")
        Task {
            do {
                let st: CXCallDirectoryManager.EnabledStatus = try await withCheckedThrowingContinuation { cont in
                    CXCallDirectoryManager.sharedInstance.getEnabledStatusForExtension(withIdentifier: callDirectoryExtensionID) { status, error in
                        if let error { cont.resume(throwing: error) }
                        else { cont.resume(returning: status) }
                    }
                }
                self.loadedCount = self.defaults.integer(forKey: "lastLoadedCount")
                self.statusArg = nil
                switch st {
                case .enabled:
                    self.isEnabled = true
                    self.showEnableAlert = false
                    self.didPromptEnable = false
                    self.statusKey = "Blocking is ON"
                case .disabled:
                    self.isEnabled = false
                    self.statusKey = "Blocking is OFF. Enable: Settings > Apps > Phone > Call Blocking & Identification > Caller Guard"
                    if !self.didPromptEnable {
                        self.didPromptEnable = true
                        self.showEnableAlert = true
                    }
                default:
                    self.isEnabled = false
                    self.statusKey = "Status unknown (use a real iPhone, not the simulator)"
                }
            } catch {
                self.isEnabled = false
                self.statusKey = "Extension error: %@"
                self.statusArg = error.localizedDescription
            }
        }
    }

    func openSettings() {
        CXCallDirectoryManager.sharedInstance.openSettings { _ in }
    }

    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            await performReload()
        }
    }

    func reload() {
        reloadTask?.cancel()
        reloadTask = Task { await performReload() }
    }

    private func performReload() async {
        do {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                CXCallDirectoryManager.sharedInstance.reloadExtension(withIdentifier: callDirectoryExtensionID) { error in
                    if let error { cont.resume(throwing: error) }
                    else { cont.resume(returning: ()) }
                }
            }
        } catch {
            // Status check below surfaces current extension state.
        }
        checkStatus()
    }
}
