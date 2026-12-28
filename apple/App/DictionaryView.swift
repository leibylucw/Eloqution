// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UniformTypeIdentifiers

/// A chosen file, with what the app still has to ask about it.
struct DictionaryAddition: Identifiable {
    var file: DictionaryFile
    let contents: Data
    /// The list already has a file of this name and format.
    let listed: Bool
    var replaces: Bool
    /// An Eloquence file whose name does not say its language and type.
    let unnamed: Bool
    var id: String { file.id }

    init(file: DictionaryFile, contents: Data, listed: Bool) {
        self.file = file
        self.contents = contents
        self.listed = listed
        replaces = listed
        unnamed = file.format == .eloquence && DictionarySnapshot.standardFile(file.name) == nil
    }
}

struct DictionaryQuestions: Identifiable {
    let id = UUID()
    let additions: [DictionaryAddition]
}

/// The dictionary list, shared by the main screen and each file's own screen.
@MainActor
final class DictionaryModel: ObservableObject {
    @Published private(set) var active = DictionarySnapshot()
    @Published private(set) var busy = false
    @Published private(set) var status = ""
    /// Set while the app asks about added files.
    @Published var questions: DictionaryQuestions?
    private var rejected: [String] = []

    func report(_ message: String) {
        status = message
        announce(message)
    }

    func load() async {
        do { active = try await DictionaryStore.shared.current() }
        catch { report(error.localizedDescription) }
    }

    func change(source: DictionarySnapshot.Source? = nil, update: Bool = false,
                files: [DictionaryFile]? = nil, contents: [String: Data] = [:],
                message: String = "Dictionaries saved.") {
        guard !busy else { return }
        busy = true
        status = update ? "Checking for updates…" : "Preparing dictionaries…"
        Task {
            defer { busy = false }
            do {
                let revision = active.revision
                active = try await DictionaryStore.shared.apply(source: source, update: update,
                                                                 files: files, contents: contents)
                if update && active.revision == revision {
                    report("Dictionaries are up to date.")
                } else {
                    report(message + " Changes apply to the next utterance.")
                }
            } catch {
                report(error.localizedDescription + " The previous dictionaries are unchanged.")
            }
        }
    }

    // MARK: Adding files

    func add(_ urls: [URL]) {
        guard !busy else { return }
        busy = true
        status = "Reading files…"
        Task {
            var additions: [DictionaryAddition] = []
            rejected = []
            for url in urls {
                do {
                    let (file, contents) = try await DictionaryStore.shared.recognize(
                        url, language: ReLoqCatalog.defaultLanguage.dialect)
                    additions.append(DictionaryAddition(file: file, contents: contents,
                                                        listed: existing(file) != nil))
                } catch {
                    rejected.append(url.lastPathComponent + " was not added. " + error.localizedDescription)
                }
            }
            if additions.isEmpty {
                busy = false
                report(rejected.joined(separator: " "))
            } else if additions.contains(where: { $0.listed || $0.unnamed }) {
                // The file picker must be gone before another sheet can open.
                try? await Task.sleep(nanoseconds: 700_000_000)
                busy = false
                status = ""
                questions = DictionaryQuestions(additions: additions)
            } else {
                busy = false
                save(additions)
            }
        }
    }

    private func existing(_ file: DictionaryFile) -> Int? {
        active.files.firstIndex { $0.name == file.name && $0.format == file.format }
    }

    /// A replaced file keeps its place, language and type.
    func save(_ additions: [DictionaryAddition]) {
        questions = nil
        var files = active.files
        var contents: [String: Data] = [:]
        var messages: [String] = []
        for addition in additions {
            var file = addition.file
            if addition.replaces, let index = existing(file) {
                file.id = files[index].id
                file.dialect = files[index].dialect
                file.type = files[index].type
                files[index] = file
            } else {
                files.append(file)
            }
            contents[file.id] = addition.contents
            messages.append("\(file.name) added. \(file.summary).")
        }
        change(files: files, contents: contents, message: (messages + rejected).joined(separator: " "))
    }

    // MARK: Changing files

    func index(of id: String) -> Int? { active.files.firstIndex { $0.id == id } }

    func move(_ id: String, by offset: Int) {
        guard let from = index(of: id), active.files.indices.contains(from + offset) else { return }
        var files = active.files
        files.swapAt(from, from + offset)
        change(files: files, message: "\(files[from + offset].name) is now \(from + offset + 1) of \(files.count).")
    }

    func update(_ id: String, _ edit: (inout DictionaryFile) -> Void) {
        guard let index = index(of: id) else { return }
        var files = active.files
        edit(&files[index])
        change(files: files, message: "\(files[index].name): \(files[index].summary).")
    }

    func remove(_ id: String) {
        guard let index = index(of: id) else { return }
        var files = active.files
        let name = files.remove(at: index).name
        change(files: files, message: name + " removed.")
    }
}

extension DictionaryFile {
    static let types = [("main", "Main"), ("Root", "Root"), ("abbr", "Abbreviations")]

    var summary: String {
        var parts = [format == .nvda ? "NVDA" : "Eloquence"]
        if format == .eloquence {
            parts.append((Self.types.first { $0.0 == type }?.1 ?? type).lowercased())
        }
        parts.append(ReLoqCatalog.languages.first { $0.dialect == dialect }?.name ?? "all languages")
        if let entries { parts.append(entries == 1 ? "1 entry" : "\(entries) entries") }
        if skipped > 0 { parts.append(skipped == 1 ? "1 line skipped" : "\(skipped) lines skipped") }
        return parts.joined(separator: ", ")
    }
}

struct DictionaryView: View {
    @StateObject private var model = DictionaryModel()
    @State private var importing = false
    @State private var removing: DictionaryFile?

    var body: some View {
        Form {
            Section {
                Button("Add dictionary files…") { importing = true }
                ForEach(model.active.files) { file in
                    row(file)
                }
            } header: {
                Text("Your dictionaries")
            } footer: {
                Text("Add NVDA dictionaries, such as default.dic, or Eloquence dictionaries. Eloqution recognizes the format. NVDA dictionaries are used first, from top to bottom. If several Eloquence dictionaries contain the same word, the lowest one in the list wins. Open a file to change its settings or its place in the list.")
            }
            Section {
                Picker("Dictionary source", selection: Binding(
                    get: { model.active.source }, set: { model.change(source: $0) })) {
                    Text("Off").tag(DictionarySnapshot.Source.off)
                    Text("Community, German and US English").tag(DictionarySnapshot.Source.community)
                    Text("Alternative, US English and Spanish (Spain)").tag(DictionarySnapshot.Source.alternative)
                }
                if model.active.source != .off {
                    Text("Installed revision: " + String(model.active.revision.prefix(10)))
                    Button("Check for updates and install") { model.change(update: true) }
                }
            } header: {
                Text("Shared dictionaries")
            } footer: {
                Text("Community dictionaries are included. Selecting the alternative source for the first time downloads it from GitHub. Updates are manual. No speech text is sent. Your own dictionaries take priority and remain active when this is off.")
            }
            DictionaryStatus(model: model)
        }
        .disabled(model.busy)
        .navigationTitle("Pronunciation dictionaries")
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .task { await model.load() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): model.add(urls)
            case .failure(let error): model.report(error.localizedDescription)
            }
        }
        .sheet(item: $model.questions) { questions in
            DictionaryQuestionsView(model: model, additions: questions.additions)
        }
        .confirmationDialog("Remove this dictionary?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing) { file in
                Button("Remove " + file.name, role: .destructive) { model.remove(file.id) }
        }
    }

    /// VoiceOver offers moving and removing as actions on the row itself.
    private func row(_ file: DictionaryFile) -> some View {
        NavigationLink {
            DictionaryFileView(model: model, id: file.id)
        } label: {
            VStack(alignment: .leading) {
                Text(file.name)
                Text(file.summary).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityAction(named: "Move up") { model.move(file.id, by: -1) }
        .accessibilityAction(named: "Move down") { model.move(file.id, by: 1) }
        .accessibilityAction(named: "Remove") { removing = file }
    }
}

/// Asks only what the files themselves don't answer.
struct DictionaryQuestionsView: View {
    @ObservedObject var model: DictionaryModel
    @State var additions: [DictionaryAddition]

    var body: some View {
        NavigationStack {
            Form {
                ForEach($additions) { $addition in
                    if addition.listed || addition.unnamed {
                        Section {
                            if addition.listed {
                                Picker("Already in the list", selection: $addition.replaces) {
                                    Text("Replace it").tag(true)
                                    Text("Keep both").tag(false)
                                }
                            }
                            if addition.unnamed && !addition.replaces {
                                DictionaryKindPickers(file: $addition.file)
                            }
                        } header: {
                            Text(addition.file.name)
                        } footer: {
                            if addition.unnamed && !addition.replaces {
                                Text("This is an Eloquence dictionary, but its name doesn't say its language and type. Main matches a word exactly as written. Root also covers forms such as plurals. Abbreviations are for short forms. If you're not sure, choose Main.")
                            }
                        }
                    }
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .navigationTitle("Add dictionaries")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { model.questions = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { model.save(additions) }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 320)
        #endif
    }
}

private struct DictionaryKindPickers: View {
    @Binding var file: DictionaryFile

    var body: some View {
        Picker("Language", selection: $file.dialect) {
            if file.format == .nvda { Text("All languages").tag(Int32(0)) }
            ForEach(ReLoqCatalog.languages) { Text($0.name).tag($0.dialect) }
        }
        if file.format == .eloquence {
            Picker("Dictionary type", selection: $file.type) {
                ForEach(DictionaryFile.types, id: \.0) { Text($0.1).tag($0.0) }
            }
        }
    }
}

struct DictionaryFileView: View {
    @ObservedObject var model: DictionaryModel
    let id: String
    @State private var removing = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            if let index = model.index(of: id) {
                let file = model.active.files[index]
                Section {
                    Text(file.summary)
                    if file.skipped > 0 {
                        Text("Lines Eloqution can't use: " +
                             file.skippedLines.map { String($0) }.joined(separator: ", ") +
                             (file.skipped > file.skippedLines.count ? " and more" : ""))
                    }
                    DictionaryKindPickers(file: Binding(
                        get: { file }, set: { value in model.update(id) { $0 = value } }))
                }
                Section("Order") {
                    Text("\(index + 1) of \(model.active.files.count)")
                    Button("Move up") { model.move(id, by: -1) }
                        .disabled(index == 0)
                    Button("Move down") { model.move(id, by: 1) }
                        .disabled(index == model.active.files.count - 1)
                }
                Section {
                    Button("Remove dictionary", role: .destructive) { removing = true }
                }
            }
            DictionaryStatus(model: model)
        }
        .disabled(model.busy)
        .navigationTitle(model.index(of: id).map { model.active.files[$0].name } ?? "")
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .confirmationDialog("Remove this dictionary?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                model.remove(id)
                dismiss()
            }
        }
    }
}

private struct DictionaryStatus: View {
    @ObservedObject var model: DictionaryModel

    var body: some View {
        if model.busy { ProgressView() }
        if !model.status.isEmpty { Text(model.status) }
    }
}
