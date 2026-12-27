import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shared UI Components

private struct IconBadge: View {
    let systemName: String
    let color: Color
    var fontSize: CGFloat = 13
    var weight: Font.Weight = .semibold

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: fontSize, weight: weight))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

private struct ClearFieldButton: View {
    @Binding var text: String

    var body: some View {
        if !text.isEmpty {
            Button { text = "" } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Root

struct ContentView: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        TabView {
            BlockedView()
                .tabItem { Label(settings.text("Blocked"), systemImage: "phone.down.fill") }
            SettingsView()
                .tabItem { Label(settings.text("Settings"), systemImage: "gearshape.fill") }
        }
    }
}

// MARK: - Blocked Tab

struct BlockedView: View {
    @EnvironmentObject var blocks: BlockStore
    @EnvironmentObject var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @State private var activeSheet: BlockSheet?
    @State private var searchText = ""

    enum BlockSheet: Identifiable {
        case add
        case edit(BlockRule)

        var id: String {
            switch self {
            case .add: return "add"
            case .edit(let r): return "edit-\(r.id.uuidString)"
            }
        }
    }

    private var filteredRules: [BlockRule] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return blocks.rules }
        let digits = BlockStore.digits(q)
        let normalized = BlockStore.normalize(q, countryCode: settings.defaultCountryCode)
        return blocks.rules.filter {
            (!digits.isEmpty && $0.value.contains(digits))
                || (!normalized.isEmpty && $0.value.contains(normalized))
                || ("+" + $0.value).contains(q)
                || $0.note.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                statusSection

                if blocks.rules.isEmpty {
                    emptyStateSection
                } else {
                    rulesSection
                }
            }
            .listStyle(.insetGrouped)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text(settings.text("Search blocked numbers"))
            )
            .refreshable { blocks.reload() }
            .navigationTitle(settings.text("Blocked"))
            .task { blocks.checkStatus() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { blocks.checkStatus() }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Image("LaunchIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { activeSheet = .add } label: { Image(systemName: "plus") }
                }
            }
            .sheet(item: $activeSheet) { sheet in
                Group {
                    switch sheet {
                    case .add: AddBlockView()
                    case .edit(let rule): AddBlockView(editingRule: rule)
                    }
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(24)
                .preferredColorScheme(settings.theme.colorScheme)
                .environment(\.locale, settings.language.locale)
            }
            .alert(settings.text("Enable Call Blocking"), isPresented: $blocks.showEnableAlert) {
                Button(settings.text("Open Settings")) { blocks.openSettings() }
                Button(settings.text("Later"), role: .cancel) {}
            } message: {
                Text(settings.text("Enable Call Blocking message"))
            }
        }
    }

    private var statusSection: some View {
        Section {
            if !blocks.hasAppGroup {
                HStack(spacing: 12) {
                    IconBadge(systemName: "exclamationmark.triangle.fill", color: .red, fontSize: 14)
                    Text(settings.text("App Group not configured. Data cannot be shared with the Call Blocking extension."))
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            let statusText = blocks.formattedStatus(using: settings)
            HStack(spacing: 12) {
                IconBadge(
                    systemName: blocks.isEnabled ? "checkmark.shield.fill" : "exclamationmark.shield.fill",
                    color: blocks.isEnabled ? .green : .orange,
                    fontSize: 15
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusText.isEmpty ? settings.text("Blocked") : statusText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(settings.text("Loaded in iOS: %lld numbers", blocks.loadedCount))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var rulesSection: some View {
        let visible = filteredRules
        return Section(settings.text("Block List")) {
            ForEach(visible) { r in
                HStack(spacing: 12) {
                    Button { activeSheet = .edit(r) } label: {
                        HStack(spacing: 12) {
                            ruleIcon(for: r)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.kind == .number ? "+" + r.value : "+" + r.value + "…")
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(.primary)
                                if !r.note.isEmpty {
                                    Text(r.note)
                                        .font(.subheadline)
                                        .foregroundStyle(r.action == .identify ? .blue : .secondary)
                                        .lineLimit(1)
                                }
                                Text(ruleSubtitle(for: r))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Toggle("", isOn: Binding(
                        get: { r.isEnabled },
                        set: { blocks.setEnabled(r.id, enabled: $0) }
                    ))
                    .labelsHidden()
                }
                .opacity(r.isEnabled ? 1.0 : 0.45)
                .padding(.vertical, 2)
            }
            .onDelete { offsets in
                let ids = Set(offsets.map { visible[$0].id })
                blocks.rules.removeAll { ids.contains($0.id) }
            }
        }
    }

    private var emptyStateSection: some View {
        Section {
            VStack(spacing: 14) {
                Image(systemName: "phone.down.circle")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
                VStack(spacing: 4) {
                    Text(settings.text("No Blocked Numbers"))
                        .font(.headline)
                    Text(settings.text("Add phone numbers or prefixes to block unwanted calls."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Button { activeSheet = .add } label: {
                    Label(settings.text("Block"), systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .foregroundStyle(.white)
                        .background(Color.accentColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
            .listRowBackground(Color.clear)
        }
    }

    private func ruleIcon(for rule: BlockRule) -> IconBadge {
        if rule.action == .identify {
            return IconBadge(systemName: "person.text.rectangle.fill", color: .blue, weight: .bold)
        } else if rule.kind == .prefix {
            return IconBadge(systemName: "textformat.123", color: .orange, fontSize: 11, weight: .bold)
        }
        return IconBadge(systemName: "phone.down.fill", color: .red, weight: .bold)
    }

    private func ruleSubtitle(for rule: BlockRule) -> String {
        let actionLabel = rule.action == .identify ? settings.text("Caller ID") : settings.text("Block Call")
        if rule.kind == .prefix {
            return "\(actionLabel) · \(settings.text("Prefix · %lld digits total", rule.totalLength ?? 0))"
        }
        return "\(actionLabel) · \(settings.text("Number"))"
    }
}

// MARK: - Add / Edit Sheet

struct AddBlockView: View {
    enum InputMode: String, CaseIterable { case number, prefix, bulk }

    @EnvironmentObject var blocks: BlockStore
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isInputFocused: Bool

    let editingRule: BlockRule?
    @State private var action: RuleAction
    @State private var mode: InputMode
    @State private var value: String
    @State private var bulkText: String
    @State private var length: Int
    @State private var note: String

    init(editingRule: BlockRule? = nil) {
        self.editingRule = editingRule
        if let r = editingRule {
            _action = State(initialValue: r.action)
            _mode = State(initialValue: r.kind == .prefix ? .prefix : .number)
            _value = State(initialValue: r.value)
            _bulkText = State(initialValue: "")
            _length = State(initialValue: r.totalLength ?? 11)
            _note = State(initialValue: r.note)
        } else {
            _action = State(initialValue: .block)
            _mode = State(initialValue: .number)
            _value = State(initialValue: "")
            _bulkText = State(initialValue: "")
            _length = State(initialValue: 11)
            _note = State(initialValue: "")
        }
    }

    private var normalized: String { BlockStore.normalize(value, countryCode: settings.defaultCountryCode) }
    private var missingDigits: Int { length - normalized.count }
    private var maxMissingDigits: Int { action == .identify ? 5 : 6 }
    private var parsedBulk: [String] { BlockStore.parseBulkNumbers(bulkText, countryCode: settings.defaultCountryCode) }
    private var trimmedNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isDuplicate: Bool {
        guard mode != .bulk, !normalized.isEmpty else { return false }
        return blocks.hasDuplicate(
            kind: mode == .prefix ? .prefix : .number,
            action: action,
            value: normalized,
            totalLength: mode == .prefix ? length : nil,
            excluding: editingRule?.id
        )
    }

    private var canSave: Bool {
        if action == .identify && trimmedNote.isEmpty { return false }
        if isDuplicate { return false }
        switch mode {
        case .number: return !normalized.isEmpty
        case .prefix: return !normalized.isEmpty && missingDigits > 0 && missingDigits <= maxMissingDigits
        case .bulk:   return !parsedBulk.isEmpty
        }
    }

    private var presetLabels: [String] {
        settings.language == .vi
            ? ["Quảng cáo", "Shipper", "Tài chính", "Spam"]
            : ["Telemarketer", "Delivery", "Finance", "Spam"]
    }

    var body: some View {
        NavigationStack {
            Form {
                if editingRule == nil {
                    Section {
                        Picker(settings.text("Type"), selection: $mode) {
                            Text(settings.text("Number")).tag(InputMode.number)
                            Text(settings.text("Prefix")).tag(InputMode.prefix)
                            Text(settings.text("Bulk")).tag(InputMode.bulk)
                        }
                        .pickerStyle(.segmented)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Color.clear)
                    }
                }

                inputSection
                actionAndNoteSection
                previewSection
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editingRule == nil ? settings.text("Block") : settings.text("Edit Rule"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if editingRule == nil { isInputFocused = true }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(settings.text("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editingRule == nil ? settings.text("Add") : settings.text("Save")) {
                        saveAndDismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(settings.text("Done")) { isInputFocused = false }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private var inputSection: some View {
        Section {
            if mode == .bulk {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(settings.text("One number per line"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        ClearFieldButton(text: $bulkText)
                        PasteButton(payloadType: String.self) { items in
                            guard let cleaned = items.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                                  !cleaned.isEmpty else { return }
                            bulkText = bulkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? cleaned
                                : bulkText + "\n" + cleaned
                        }
                        .controlSize(.small)
                        .buttonBorderShape(.capsule)
                    }
                    Divider()
                    ZStack(alignment: .topLeading) {
                        if bulkText.isEmpty {
                            Text("0901234567\n0987654321")
                                .font(.body.monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: $bulkText)
                            .font(.body.monospacedDigit())
                            .frame(height: 150)
                            .scrollContentBackground(.hidden)
                            .focused($isInputFocused)
                    }
                }
                .padding(.vertical, 2)
            } else {
                HStack(spacing: 12) {
                    IconBadge(
                        systemName: action == .identify ? "person.text.rectangle.fill" : (mode == .number ? "phone.down.fill" : "textformat.123"),
                        color: action == .identify ? .blue : (mode == .number ? .red : .orange),
                        fontSize: mode == .prefix && action == .block ? 11 : 13,
                        weight: .bold
                    )
                    TextField(mode == .number
                              ? settings.text("Phone number (e.g. 0901234567 or +84901234567)")
                              : settings.text("Prefix (e.g. 09012 or 849012)"), text: $value)
                        .keyboardType(.phonePad)
                        .font(.body.monospacedDigit())
                        .focused($isInputFocused)
                    ClearFieldButton(text: $value)
                }

                if mode == .prefix {
                    Stepper(settings.text("Total E.164 digits: %lld", length), value: $length, in: 5...15)
                }
            }
        } footer: {
            if mode == .prefix {
                Text(settings.text("VN mobile = 11 digits (+84 + 9 digits), VN landline = 12 digits."))
            }
        }
    }

    private var actionAndNoteSection: some View {
        Section {
            Picker(selection: $action) {
                Label(settings.text("Block Call"), systemImage: "phone.down.fill").tag(RuleAction.block)
                Label(settings.text("Caller ID"), systemImage: "person.text.rectangle.fill").tag(RuleAction.identify)
            } label: {
                HStack(spacing: 12) {
                    IconBadge(
                        systemName: action == .identify ? "person.text.rectangle.fill" : "hand.raised.fill",
                        color: action == .identify ? .blue : .red
                    )
                    Text(settings.text("Action"))
                }
            }

            HStack(spacing: 12) {
                IconBadge(systemName: action == .identify ? "tag.fill" : "note.text", color: .gray)
                TextField(action == .identify
                          ? settings.text("Label shown on incoming calls (e.g. Spam)")
                          : settings.text("Reason or note (e.g. Real estate spam)"), text: $note)
                ClearFieldButton(text: $note)
            }

            if action == .identify {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presetLabels, id: \.self) { preset in
                            Button(preset) { note = preset }
                                .font(.caption.weight(.medium))
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                                .tint(note == preset ? .blue : .secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    @ViewBuilder
    private var previewSection: some View {
        if mode == .bulk, !bulkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let valid = parsedBulk
            Section(settings.text("Preview")) {
                HStack(spacing: 10) {
                    Image(systemName: valid.isEmpty ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(valid.isEmpty ? .red : .green)
                    Text(settings.text("Detected %lld valid numbers", valid.count))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(valid.isEmpty ? .red : .primary)
                }
                if !valid.isEmpty {
                    let previewList = valid.prefix(5).map { "+" + $0 }.joined(separator: ", ")
                    let suffix = valid.count > 5 ? " … (+\(valid.count - 5))" : ""
                    Text(previewList + suffix)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        } else if mode != .bulk, !normalized.isEmpty {
            Section(settings.text("Preview")) {
                if isDuplicate {
                    previewRow("exclamationmark.circle.fill", color: .orange, text: settings.text("This rule already exists in your list."), textColor: .orange)
                } else if mode == .number {
                    previewRow("checkmark.circle.fill", color: .green, text: settings.text("Will block: +%@", normalized), monospaced: true)
                } else if missingDigits > maxMissingDigits {
                    let msg = action == .identify
                        ? settings.text("Too broad: Caller ID prefix allows at most 5 missing digits (100,000 numbers).")
                        : settings.text("Too broad: use at most 6 missing digits (1,000,000 numbers).")
                    previewRow("exclamationmark.triangle.fill", color: .red, text: msg, textColor: .red)
                } else if missingDigits > 0 {
                    let zeros = String(repeating: "0", count: missingDigits)
                    let nines = String(repeating: "9", count: missingDigits)
                    let count = BlockStore.powerOf10(missingDigits)
                    previewRow("checkmark.circle.fill", color: .green,
                               text: settings.text("Blocks %lld numbers: +%@%@ – +%@%@", count, normalized, zeros, normalized, nines),
                               textColor: .secondary, monospaced: true)
                } else {
                    previewRow("exclamationmark.triangle.fill", color: .red,
                               text: settings.text("Total digits must be greater than prefix length (%lld).", normalized.count),
                               textColor: .red)
                }
            }
        }
    }

    private func previewRow(_ symbol: String, color: Color, text: String, textColor: Color = .primary, monospaced: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text)
                .font(monospaced ? .footnote.monospacedDigit() : .footnote)
                .foregroundStyle(textColor)
        }
    }

    private func saveAndDismiss() {
        guard canSave else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if var existing = editingRule {
            existing.action = action
            existing.kind = mode == .prefix ? .prefix : .number
            existing.value = normalized
            existing.totalLength = mode == .prefix ? length : nil
            existing.note = trimmedNote
            blocks.updateRule(existing)
        } else {
            switch mode {
            case .number:
                blocks.addNumber(value, countryCode: settings.defaultCountryCode, action: action, note: trimmedNote)
            case .prefix:
                blocks.addPrefix(value, totalLength: length, countryCode: settings.defaultCountryCode, action: action, note: trimmedNote)
            case .bulk:
                _ = blocks.addBulkNumbers(bulkText, countryCode: settings.defaultCountryCode, action: action, note: trimmedNote)
            }
        }
        dismiss()
    }
}

// MARK: - Settings Tab

struct SettingsView: View {
    @EnvironmentObject var blocks: BlockStore
    @EnvironmentObject var settings: AppSettings
    @State private var activePopup: SettingPopup?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var backupMessage: String?

    enum SettingPopup: Equatable { case language, theme, country }

    private var currentLanguageName: String {
        settings.language == .vi ? "Tiếng Việt" : "English"
    }

    private var currentThemeName: String {
        switch settings.theme {
        case .system: return settings.text("System")
        case .light:  return settings.text("Light")
        case .dark:   return settings.text("Dark")
        }
    }

    var body: some View {
        ZStack {
            NavigationStack {
                List {
                    generalSection
                    backupSection
                    infoSection
                }
                .listStyle(.insetGrouped)
                .navigationTitle(settings.text("Settings"))
                .fileExporter(
                    isPresented: $showExporter,
                    document: RulesBackupDocument(rules: blocks.rules),
                    contentType: .json,
                    defaultFilename: "CallerGuard-Backup"
                ) { result in
                    switch result {
                    case .success:
                        backupMessage = settings.text("Backup exported successfully.")
                    case .failure(let error):
                        backupMessage = settings.text("Export failed: %@", error.localizedDescription)
                    }
                }
                .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                    switch result {
                    case .success(let url):
                        do {
                            let count = try blocks.importBackup(from: url)
                            backupMessage = settings.text("Imported %lld new rules.", count)
                        } catch {
                            backupMessage = settings.text("Import failed: %@", error.localizedDescription)
                        }
                    case .failure(let error):
                        backupMessage = settings.text("Import failed: %@", error.localizedDescription)
                    }
                }
                .alert(settings.text("Backup"), isPresented: Binding(
                    get: { backupMessage != nil },
                    set: { if !$0 { backupMessage = nil } }
                )) {
                    Button(settings.text("Done"), role: .cancel) { backupMessage = nil }
                } message: {
                    Text(backupMessage ?? "")
                }
            }

            if let popup = activePopup {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { dismissPopup() }
                    .transition(.opacity)

                centeredPopup(for: popup)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                    .zIndex(1)
            }
        }
    }

    private var generalSection: some View {
        Section(settings.text("General")) {
            settingPickerRow(icon: "globe", color: .blue, title: settings.text("Language"), value: currentLanguageName) {
                presentPopup(.language)
            }
            settingPickerRow(icon: "circle.lefthalf.filled", color: .indigo, title: settings.text("Theme"), value: currentThemeName) {
                presentPopup(.theme)
            }
            settingPickerRow(icon: "flag.fill", color: .green, title: settings.text("Country Code"), value: settings.currentCountryLabel) {
                presentPopup(.country)
            }
        }
    }

    private var backupSection: some View {
        Section(settings.text("Backup")) {
            Button { showExporter = true } label: {
                HStack(spacing: 12) {
                    IconBadge(systemName: "square.and.arrow.up.fill", color: .blue, fontSize: 14)
                    Text(settings.text("Export Backup")).foregroundStyle(.primary)
                    Spacer()
                    Text("\(blocks.rules.count)").foregroundStyle(.secondary)
                }
            }
            .disabled(blocks.rules.isEmpty)

            Button { showImporter = true } label: {
                HStack(spacing: 12) {
                    IconBadge(systemName: "square.and.arrow.down.fill", color: .orange, fontSize: 14)
                    Text(settings.text("Import Backup")).foregroundStyle(.primary)
                }
            }
        }
    }

    private var infoSection: some View {
        Section {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(1...5, id: \.self) { i in
                        if i > 1 { Divider() }
                        termBlock(title: "FAQ \(i) Q", body: "FAQ \(i) A")
                    }
                }
                .padding(.vertical, 6)
            } label: {
                HStack(spacing: 12) {
                    IconBadge(systemName: "questionmark.circle.fill", color: .purple, fontSize: 14)
                    Text(settings.text("FAQ"))
                }
            }

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Image("LaunchIcon")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(AppInfo.displayName).font(.headline)
                            Text(settings.text("Version %@", AppInfo.versionString))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(settings.text("About description"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 6)
            } label: {
                HStack(spacing: 12) {
                    IconBadge(systemName: "info", color: .teal, fontSize: 14)
                    Text(settings.text("About"))
                }
            }

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(1...4, id: \.self) { i in
                        if i > 1 { Divider() }
                        termBlock(title: "Terms section \(i) title", body: "Terms section \(i) body")
                    }
                }
                .padding(.vertical, 6)
            } label: {
                HStack(spacing: 12) {
                    IconBadge(systemName: "doc.text.fill", color: .gray, fontSize: 14)
                    Text(settings.text("Terms of Use"))
                }
            }
        } header: {
            Text(settings.text("Information"))
        } footer: {
            Text("\(AppInfo.displayName) · \(settings.text("Version %@", AppInfo.versionString))")
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
        }
    }

    private func settingPickerRow(icon: String, color: Color, title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconBadge(systemName: icon, color: color, fontSize: 14)
                Text(title).foregroundStyle(.primary)
                Spacer()
                Text(value).foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func presentPopup(_ popup: SettingPopup) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            activePopup = popup
        }
    }

    private func dismissPopup() {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
            activePopup = nil
        }
    }

    @ViewBuilder
    private func centeredPopup(for popup: SettingPopup) -> some View {
        switch popup {
        case .language:
            optionPopover(
                title: settings.text("Language"),
                options: [
                    ("Tiếng Việt", settings.language == .vi, { settings.language = .vi; dismissPopup() }),
                    ("English", settings.language == .en, { settings.language = .en; dismissPopup() })
                ]
            )
        case .theme:
            optionPopover(
                title: settings.text("Theme"),
                options: [
                    (settings.text("System"), settings.theme == .system, { settings.theme = .system; dismissPopup() }),
                    (settings.text("Light"), settings.theme == .light, { settings.theme = .light; dismissPopup() }),
                    (settings.text("Dark"), settings.theme == .dark, { settings.theme = .dark; dismissPopup() })
                ]
            )
        case .country:
            optionPopover(
                title: settings.text("Country Code"),
                options: CountryPreset.all.map { c in
                    ("\(c.flag) \(c.name) (+\(c.code))", settings.defaultCountryCode == c.code, {
                        settings.defaultCountryCode = c.code
                        dismissPopup()
                    })
                },
                scrollable: true
            )
        }
    }

    private func optionPopover(title: String, options: [(String, Bool, () -> Void)], scrollable: Bool = false) -> some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
                .padding(.bottom, 2)

            if scrollable {
                ScrollView(showsIndicators: false) { optionButtons(options) }
                    .frame(maxHeight: 300)
            } else {
                optionButtons(options)
            }
        }
        .padding(16)
        .frame(width: 270)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
    }

    private func optionButtons(_ options: [(String, Bool, () -> Void)]) -> some View {
        VStack(spacing: 10) {
            ForEach(options.indices, id: \.self) { i in
                let opt = options[i]
                Button(action: opt.2) {
                    HStack(spacing: 6) {
                        Text(opt.0)
                        if opt.1 {
                            Image(systemName: "checkmark")
                                .font(.footnote.weight(.semibold))
                        }
                    }
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(.quaternary, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func termBlock(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(settings.text(title)).font(.subheadline.weight(.semibold))
            Text(settings.text(body)).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(BlockStore())
        .environmentObject(AppSettings())
}
