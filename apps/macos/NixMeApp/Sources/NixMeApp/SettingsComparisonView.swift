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
    let summary: AppSettingsDriftSummary
    let isScanning: Bool
    let error: String?
    let canScan: Bool
    let scan: () -> Void
    let openChanges: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("APP SETTINGS DRIFT", systemImage: "slider.horizontal.3")
                .oxideLabel(color: OxidePalette.green)
            if isScanning {
                HStack { ProgressView().controlSize(.small); Text("Checking app settings…") }
            } else if let error {
                Text("App settings check unavailable").font(.headline)
                Text(error).font(.caption).foregroundStyle(.secondary)
            } else if summary.available.isEmpty {
                Text("No installed apps with supported settings.").foregroundStyle(.secondary)
            } else {
                if summary.differenceCount > 0 {
                    HStack(alignment: .firstTextBaseline) {
                        Text(summary.differenceCount, format: .number)
                            .font(.system(size: 36, weight: .semibold, design: .monospaced))
                            .foregroundStyle(OxidePalette.amber)
                        Text(summary.differenceCount == 1 ? "setting differs" : "settings differ")
                        Text("in \(summary.affected.count) \(summary.affected.count == 1 ? "app" : "apps")")
                            .foregroundStyle(.secondary)
                    }
                } else if summary.automatic.isEmpty {
                    Text("App settings need your approval to check.").font(.headline)
                } else if summary.uncheckedCount == summary.automatic.count {
                    Text("App settings have not been checked yet.").font(.headline)
                } else {
                    Text("No differences found in the settings checked.").font(.headline)
                }
                let coverage = [
                    summary.uncheckedCount > 0 && summary.uncheckedCount < summary.automatic.count
                        ? "\(summary.uncheckedCount) not checked yet" : nil,
                    summary.incompleteCount > 0 ? "\(summary.incompleteCount) \(summary.incompleteCount == 1 ? "app" : "apps") could not be fully checked" : nil,
                    summary.manualCount > 0 ? "\(summary.manualCount) \(summary.manualCount == 1 ? "app needs" : "apps need") approval" : nil,
                ].compactMap { $0 }
                if !coverage.isEmpty { Text(coverage.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
            }
            if !summary.available.isEmpty {
                HStack {
                    Button(summary.differenceCount > 0 ? "Review Differences" : "Open App Settings Changes",
                           systemImage: "arrow.right", action: openChanges)
                        .buttonStyle(OxideButtonStyle(variant: .secondary))
                        .disabled(isScanning)
                    if !summary.automatic.isEmpty {
                        Button("Check Again", systemImage: "arrow.clockwise", action: scan)
                            .buttonStyle(.borderless).disabled(!canScan)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .oxidePanel()
    }
}
