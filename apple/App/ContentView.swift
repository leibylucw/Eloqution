// Main screen of the Eloqution app: speech test and the settings pages.
//
// ReLoq C
// Copyright (C) 2026 Karl Eick and ReLoq C contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import AVFoundation
import SwiftUI

struct ContentView: View {
    @StateObject private var store = SettingsStore()
    @StateObject private var speaker = TestSpeaker()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("testLanguage") private var languageID = ReLoqCatalog.defaultLanguage.id
    @AppStorage("testPreset") private var presetID = ReLoqCatalog.presets[0].id
    @State private var text = ReLoqCatalog.defaultLanguage.sample

    private var language: ReLoqLanguage {
        ReLoqCatalog.languages.first { $0.id == languageID } ?? ReLoqCatalog.languages[0]
    }

    private var preset: ReLoqPreset {
        ReLoqCatalog.presets.first { $0.id == presetID } ?? ReLoqCatalog.presets[0]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Eloqution speaks offline with the classic Eloquence character. Choose it as a "
                         + "system voice for VoiceOver and Spoken Content; the settings here apply to "
                         + "every Eloqution voice.")
                }

                if !store.shared {
                    Section("Live VoiceOver settings unavailable") {
                        Text("Eloqution can save changes locally but cannot share them with the system voice. Check that the app and EloqutionVoices extension are signed with the same App Group.")
                        #if os(iOS)
                        NavigationLink("Save IPA with settings") { VoicePackageView(store: store) }
                        #endif
                    }
                }

                Section("Speech test") {
                    Picker("Language", selection: $languageID) {
                        ForEach(ReLoqCatalog.languages) { Text($0.name).tag($0.id) }
                    }
                    Picker("Voice", selection: $presetID) {
                        ForEach(ReLoqCatalog.presets) { Text($0.name).tag($0.id) }
                    }
                    TextField("Sample text", text: $text, axis: .vertical)
                        .lineLimit(2...8)
                    Button(speaker.speaking ? "Stop" : "Read test text") {
                        if speaker.speaking {
                            speaker.stop()
                        } else {
                            speaker.speak(text, language: language, preset: preset, settings: store.settings)
                        }
                    }
                    if speaker.failed {
                        Text("Speech failed.").foregroundStyle(.red)
                    }
                }

                Section("Settings") {
                    NavigationLink("Voice settings") { VoiceSettingsView(store: store) }
                    NavigationLink("Output and reading") { OutputSettingsView(store: store) }
                    NavigationLink("Pronunciation dictionaries") { DictionaryView() }
                    NavigationLink("Equalizer") { EqualizerView(store: store) }
                    NavigationLink("Back up and restore settings") { BackupView(store: store) }
                }

                Section("Use Eloqution as a system voice") {
                    Text(Self.instructions)
                    Button("Refresh system voice list") {
                        AVSpeechSynthesisProviderVoice.updateSpeechVoices()
                    }
                }

                Section("About") {
                    Text("Installed version: " + Self.version)
                }
            }
            .navigationTitle("Eloqution")
            #if os(macOS)
            .formStyle(.grouped)
            #endif
        }
        .onChange(of: languageID) { _ in text = language.sample }
        .onChange(of: scenePhase) { phase in
            if phase == .active { store.reload() }
        }
    }

    /// Same version and build number as the NVDA add-on.
    private static let version: String = {
        let info = Bundle.main.infoDictionary
        let number = info?["CFBundleShortVersionString"] as? String ?? "?"
        return "\(number) (build \(info?["CFBundleVersion"] as? String ?? "?"))"
    }()

    #if os(macOS)
    private static let instructions = """
        Open System Settings, Accessibility, Spoken Content. Choose System voice, then Manage Voices, \
        and select an Eloqution voice under its language. For VoiceOver, open VoiceOver Utility, Speech, \
        and choose an Eloqution voice there. Changes apply to the next speech request.
        """
    #else
    private static let instructions = """
        Open Settings, Accessibility, VoiceOver (or Spoken Content), Speech, Voice. Choose a language \
        and select an Eloqution voice. You can add Eloqution voices to the VoiceOver rotor under Languages. \
        Changes apply to the next speech request.
        """
    #endif
}
