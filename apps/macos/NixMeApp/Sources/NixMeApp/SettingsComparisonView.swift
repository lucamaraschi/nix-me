import SwiftUI

struct SettingsPropertyComparisonView: View {
    let comparison: AppSettingsComparison
    let written: Bool
    var settings: [AppStateExportableSetting] = []
    @Binding var selection: Set<String>
    var canSelect: Bool
    var againstEffective = false
    var revealFile: ((String) -> Void)?
    @State private var showUnchanged = false

    private var changed: [AppSettingsProperty] {
        comparison.properties.filter(\.isDifference)
    }

    private var unchanged: [AppSettingsProperty] {
        comparison.properties.filter { $0.status == .matching }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !changed.isEmpty {
                HStack {
                    Text(written ? "What you saved" : "Preferences that differ").font(.headline)
                    Spacer()
                    Text("\(selection.count) selected · \(changed.count) different")
                        .font(.caption).foregroundStyle(.secondary)
                    if !selection.isEmpty {
                        Button("Clear") { selection = [] }.buttonStyle(.link).disabled(!canSelect)
                    }
                }
                Text(againstEffective
                     ? "Save writes the selected values to your chosen file. Restore uses the effective value, which can come from any active layer."
                     : "Select preferences to save from this Mac or restore from this saved copy. Only supported scalar preferences can be restored.")
                    .font(.callout).foregroundStyle(.secondary)
                groupedPreferences(changed)
            }
            if !unchanged.isEmpty {
                DisclosureGroup("\(unchanged.count) \(unchanged.count == 1 ? "preference already matches" : "preferences already match")", isExpanded: $showUnchanged) {
                    groupedPreferences(unchanged).padding(.top, 12)
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            let kept = comparison.preservedCount + comparison.properties.filter { $0.status == .preserved }.count
            if kept > 0 {
                Label(againstEffective
                      ? "\(kept) configured \(kept == 1 ? "preference could" : "preferences could") not be compared."
                      : "\(kept) other saved \(kept == 1 ? "preference stays" : "preferences stay") untouched.",
                      systemImage: "checkmark.shield")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func groupedPreferences(_ properties: [AppSettingsProperty]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(AppSettingsPropertyGroup.groups(properties, settings: settings)) { group in
                VStack(alignment: .leading, spacing: 0) {
                    Text(group.title).font(.callout.weight(.semibold))
                        .foregroundStyle(OxidePalette.green).padding(.horizontal, 16).padding(.vertical, 12)
                    ForEach(group.properties) { property in
                        Divider()
                        HStack(alignment: .top, spacing: 12) {
                            if !written && (property.canSave || property.canRestore == true) {
                                Toggle(isOn: Binding(
                                    get: { selection.contains(property.path) },
                                    set: { if $0 { selection.insert(property.path) } else { selection.remove(property.path) } }
                                )) { Text(property.displayName(settings: settings)) }
                                    .labelsHidden().toggleStyle(.checkbox)
                                    .disabled(!canSelect || (!selection.contains(property.path) && selection.count >= 100))
                            }
                            preference(property).frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(16)
                    }
                }
                .background(OxidePalette.panel)
                .overlay(Rectangle().stroke(OxidePalette.border))
            }
        }
    }

    @ViewBuilder
    private func preference(_ property: AppSettingsProperty) -> some View {
        if property.isReviewedSource(settings: settings) {
            VStack(alignment: .leading, spacing: 10) {
                Text(settings[0].source).font(.caption.monospaced()).foregroundStyle(.secondary)
                ScrollView([.horizontal, .vertical]) {
                    Text(property.displayValue).font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled).padding(12)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(height: 200).background(OxidePalette.background)
                Text("The complete file is shown above. Scroll to read it before saving.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(property.displayName(settings: settings)).font(.callout.weight(.medium))
                        .help(property.path).textSelection(.enabled)
                    Spacer()
                    if property.canSave != (property.canRestore == true), property.canSave || property.canRestore == true {
                        Text(property.canSave ? "SAVE ONLY" : "RESTORE ONLY").oxideLabel()
                    }
                }
                HStack(alignment: .top, spacing: 16) {
                    preferenceValue("This Mac", value: property.displayValue)
                    preferenceValue(againstEffective ? "Effective configuration" : "Saved copy", value: property.savedDisplayValue
                        ?? (property.status == .notSaved ? (againstEffective ? "Not configured" : "Not saved here")
                            : (property.status == .matching ? property.displayValue : "Not available for preview")))
                }
                if againstEffective, let source = property.effectiveSource {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(source.label).oxideLabel(color: OxidePalette.green)
                        Button(source.path, systemImage: "doc.text") { revealFile?(source.path) }
                            .buttonStyle(.link).font(.caption.monospaced()).help("Reveal source file in Finder")
                    }
                }
                if againstEffective && property.isDifference && property.canSaveToDestination == false && property.status != .missingLocally {
                    Text("This value is already saved to the selected file. Another layer supplies the effective value.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func preferenceValue(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            if value.count > 200 || value.contains("\n") {
                ScrollView {
                    Text(value).font(.caption.monospaced()).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 110)
            } else {
                Text(value).font(.callout).textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10).background(OxidePalette.background)
    }
}

struct SettingsOverviewCard: View {
    let catalog: AppStateSettingsCatalog?
    let target: AppSettingsTarget
    let reviews: [String: AppSettingsReview]
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("APP SETTINGS", systemImage: "slider.horizontal.3")
                .oxideLabel(color: OxidePalette.green)
            Text(target.label).font(.title3.weight(.semibold))
            if let catalog {
                let summary = AppSettingsSummary(applications: catalog.applications, target: target, reviews: reviews)
                Text(
                    reviews.isEmpty
                        ? "Check your apps for unsaved settings"
                        : "\(summary.differentCount) apps have settings to review"
                )
                .font(.headline).foregroundStyle(summary.differentCount > 0 ? OxidePalette.amber : OxidePalette.primary)
                Text("\(summary.exportedCount) of \(summary.supported.count) supported apps have a saved copy here")
                Text("\(summary.uncheckedCount) not checked yet · \(summary.failedCount) could not be checked")
                    .foregroundStyle(.secondary)
                Text(
                    "Open App Settings to find what has changed and keep the preferences you care about. Nothing is saved automatically."
                )
                .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Settings catalog unavailable. Refresh to retry.").foregroundStyle(.secondary)
            }
            Button("Review App Settings", systemImage: "arrow.right", action: openSettings)
                .buttonStyle(OxideButtonStyle(variant: .secondary))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .oxidePanel()
    }
}
