import SwiftUI

struct AppSettingsProvenance: Decodable {
    let schemaVersion: Int
    let enabled: Bool
    let properties: [AppSettingsProvenanceProperty]
}

struct AppSettingsProvenanceProperty: Decodable, Identifiable {
    let path: String
    let effective: AppSettingsContribution
    let inherited: [AppSettingsContribution]
    var id: String { path }

    func label(settings: [AppStateExportableSetting]) -> String {
        AppSettingsProperty(path: path, currentValue: "", status: .matching).displayName(settings: settings)
    }
}

struct AppSettingsContribution: Decodable {
    let value: String?
    let source: AppSettingsContributionSource
    var displayValue: String { value.map(AppSettingsProperty.formatValue) ?? "Private value hidden" }
}

struct AppSettingsContributionSource: Codable {
    let path: String
    let label: String
    let scope: String
    let profile: String?
}

struct SettingsProvenanceView: View {
    let application: AppStateSettingsApplication
    let load: (String) async throws -> AppSettingsProvenance
    let revealFile: (String) -> Void
    @State private var result: AppSettingsProvenance?
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Effective settings").font(.title2.bold())
                    Text("What the current checkout would apply to this Mac. These are not live values.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Recheck", systemImage: "arrow.clockwise") { attempt += 1 }
                    .buttonStyle(OxideButtonStyle(variant: .secondary))
                    .disabled(result == nil && error == nil)
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(OxidePalette.amber)
            } else if let result {
                if !result.enabled {
                    Label("App settings are disabled for this Mac. These values are configured but will not be applied.",
                          systemImage: "info.circle")
                        .font(.callout).foregroundStyle(OxidePalette.amber)
                }
                if result.properties.isEmpty {
                    Text("No supported values to show in the active settings files.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    ForEach(result.properties) { property in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(property.label(settings: application.exportableSettings)).font(.headline)
                            contribution(property.effective, winning: true)
                            if !property.inherited.isEmpty {
                                DisclosureGroup("Overridden values (\(property.inherited.count))") {
                                    ForEach(Array(property.inherited.enumerated()), id: \.offset) { _, entry in
                                        contribution(entry, winning: false).padding(.top, 8)
                                    }
                                }.font(.callout)
                            }
                        }.oxidePanel()
                    }
                    Text("Only values supported by the app's recipe are shown. Whole-file text and private values are not previewed here.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Reading the settings files for this Mac…").font(.callout)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: attempt) {
            result = nil
            error = nil
            do {
                let report = try await load(application.id)
                if !Task.isCancelled { result = report }
            } catch {
                if !Task.isCancelled {
                    if let failure = error as? ManagementAPIError, case let .commandFailed(_, message) = failure {
                        self.error = message
                    } else {
                        self.error = error.localizedDescription
                    }
                }
            }
        }
    }

    private func contribution(_ entry: AppSettingsContribution, winning: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(winning ? "EFFECTIVE · \(entry.source.label)" : entry.source.label)
                .oxideLabel(color: winning ? OxidePalette.green : OxidePalette.muted)
            Text(entry.displayValue).font(.callout).textSelection(.enabled)
            Button(entry.source.path, systemImage: "doc.text") { revealFile(entry.source.path) }
                .buttonStyle(.link).font(.caption.monospaced()).help("Reveal source file in Finder")
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12).background(OxidePalette.background)
    }
}
