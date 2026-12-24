import SwiftUI

enum ChangesSection: String, CaseIterable, Identifiable {
    case repository = "Repository → Mac"
    case machine = "Machine Drift"
    case appSettings = "App Settings"
    var id: Self { self }
}

struct SettingsDriftSelection: Identifiable {
    let appId: String
    let target: AppSettingsTarget
    let token: String
    let properties: [AppSettingsProperty]
    var paths: [String] { properties.map(\.path) }
    var id: String { token }

    init?(review: AppSettingsCaptureResponse, target: AppSettingsTarget, paths: Set<String>, restoring: Bool) {
        guard review.action == "settings-drift-preview", review.scope == target.scope,
              review.destination == target.destination,
              review.profile == (target.scope == .profile ? target.profile : nil),
              review.supportsPropertySelection == true, let token = review.reviewToken,
              let comparison = review.comparison, comparison.allows(Array(paths), restoring: restoring),
              !restoring || review.effectiveSettingsEnabled == true else { return nil }
        self.appId = review.appId
        self.target = target
        self.token = token
        self.properties = comparison.properties.filter { paths.contains($0.path) }
    }
}

struct SettingsDriftView: View {
    @ObservedObject var store: DashboardStore
    let hostname: String
    @State private var appID = ""
    @State private var scope = AppSettingsScope.machine
    @State private var profile = ""
    @State private var review: AppSettingsCaptureResponse?
    @State private var selected: Set<String> = []
    @State private var error: String?
    @State private var notice: String?
    @State private var operation: String?
    @State private var confirmation: SettingsDriftSelection?
    @State private var checkedSnapshot: String?

    private var catalog: AppStateSettingsCatalog? { store.snapshot?.appStateSettings }
    private var summary: AppSettingsDriftSummary { store.settingsDriftSummary }
    private var applications: [AppStateSettingsApplication] { summary.affected + summary.available.filter { summary.differences(for: $0.id) == 0 } }
    private var application: AppStateSettingsApplication? { applications.first { $0.id == appID } }
    private var target: AppSettingsTarget { .init(scope: scope, profile: profile, hostname: hostname) }
    private var busy: Bool { operation != nil || store.settingsDriftActionBlocked }
    private var displayedReview: AppSettingsCaptureResponse? {
        let candidate = review ?? store.settingsDriftResults[appID]?.review
        guard candidate?.appId == appID, candidate?.destination == target.destination else { return nil }
        return candidate
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("App settings drift").font(.title2.bold())
                Text("Compare what this Mac uses with what the current configuration would apply.")
                    .foregroundStyle(.secondary)
                if let application {
                    controls(application)
                    if let error = error ?? store.settingsDriftResults[appID]?.error {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(OxidePalette.amber)
                            .textSelection(.enabled)
                    }
                    if let notice {
                        Label(notice, systemImage: "checkmark.circle").foregroundStyle(OxidePalette.green)
                    }
                    if let operation {
                        HStack { ProgressView().controlSize(.small); Text(operation) }
                    } else if store.isScanningSettingsDrift {
                        HStack { ProgressView().controlSize(.small); Text("Checking app settings…") }
                    }
                    if let review = displayedReview, let comparison = review.comparison {
                        if review.effectiveSettingsEnabled == false {
                            Label("App settings are disabled for this Mac. You can save a copy, but Restore is unavailable.",
                                  systemImage: "info.circle").foregroundStyle(OxidePalette.amber)
                        }
                        if comparison.differenceCount == 0 {
                            Label(comparison.properties.isEmpty ? "No supported preferences could be compared." :
                                    "No differences in the preferences checked.", systemImage: "info.circle")
                        }
                        SettingsPropertyComparisonView(
                            comparison: comparison, written: false, settings: application.exportableSettings,
                            selection: $selected, canSelect: !busy, againstEffective: true,
                            revealFile: store.revealConfigurationFile
                        )
                        let unread = review.skipped.filter {
                            $0.kind != "manual" && !["no_declared_values", "file_missing"].contains($0.code)
                        }
                        if !unread.isEmpty {
                            DisclosureGroup("Some settings could not be checked") {
                                ForEach(unread) { entry in Text(entry.reason).font(.caption) }
                            }.foregroundStyle(OxidePalette.amber)
                        }
                    }
                } else {
                    Text("No installed apps with supported settings to review.").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let review = displayedReview, (review.comparison?.differenceCount ?? 0) > 0 {
                actionBar(review)
            }
        }
        .onAppear {
            if application == nil {
                let focus = applications.first { $0.id == store.settingsDriftFocusAppID }
                appID = focus?.id ?? summary.firstAppID ?? ""
            }
        }
        .onChange(of: applications.map(\.id)) { _, ids in
            if !ids.contains(appID) { appID = ids.first ?? "" }
        }
        .onChange(of: appID) { _, _ in resetReview() }
        .onChange(of: target) { _, _ in resetReview() }
        .onChange(of: displayedReview?.reviewToken) { _, _ in selected = [] }
        .onChange(of: store.snapshot?.generatedAt) { _, newSnapshot in
            if operation == nil && newSnapshot != checkedSnapshot { resetReview() }
        }
        .confirmationDialog("Restore selected settings on this Mac?", isPresented: Binding(
            get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
        ), titleVisibility: .visible, presenting: confirmation) { selection in
            Button("Restore Selected", role: .destructive) { reconcile(selection, restoring: true) }
            Button("Cancel", role: .cancel) {}
        } message: { selection in
            Text("Only this Mac changes. Quit the app first if it is running.\n\n" +
                 selection.properties.map {
                     "\($0.displayName(settings: application?.exportableSettings ?? [])): \($0.displayValue) → \($0.savedDisplayValue ?? "")"
                 }.joined(separator: "\n"))
        }
    }

    private func controls(_ application: AppStateSettingsApplication) -> some View {
        let access = AppSettingsReadAccess(application: application, approved: store.approvedSettingsAppIDs.contains(appID))
        return HStack(spacing: 18) {
            Picker("Application", selection: $appID) {
                ForEach(applications) { app in
                    let count = summary.differences(for: app.id)
                    Text(count > 0 ? "\(app.name) (\(count) different)" : app.name).tag(app.id)
                }
            }.fixedSize()
            Picker("Save to", selection: $scope) {
                Text("This Mac").tag(AppSettingsScope.machine)
                Text("All machines").tag(AppSettingsScope.shared)
                if catalog?.activeProfiles.isEmpty == false { Text("Profile").tag(AppSettingsScope.profile) }
            }.fixedSize()
            if scope == .profile {
                Picker("Profile", selection: $profile) {
                    Text("Choose a profile").tag("")
                    ForEach(catalog?.activeProfiles ?? [], id: \.self) { Text($0).tag($0) }
                }.fixedSize()
            }
            Spacer()
            Button(access.requiresApproval ? access.previewLabel : "Check Settings",
                   systemImage: access.requiresApproval ? access.previewSymbol : "arrow.clockwise") {
                notice = nil
                operation = "Checking \(application.name)…"
                Task {
                    await read(application, target: target, approve: access.requiresApproval)
                    operation = nil
                }
            }.buttonStyle(OxideButtonStyle(variant: .secondary))
                .disabled(scope == .profile && profile.isEmpty)
        }.disabled(busy)
    }

    private func actionBar(_ review: AppSettingsCaptureResponse) -> some View {
        let restore = SettingsDriftSelection(review: review, target: target, paths: selected, restoring: true)
        let save = SettingsDriftSelection(review: review, target: target, paths: selected, restoring: false)
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(selected.count) SELECTED").oxideLabel(color: OxidePalette.green)
                Text(target.destination).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Restore Selected…", role: .destructive) { confirmation = restore }
                .buttonStyle(OxideButtonStyle(variant: .destructive)).disabled(busy || restore == nil)
            Button("Save Selected") { if let save { reconcile(save, restoring: false) } }
                .buttonStyle(OxideButtonStyle(variant: .primary)).disabled(busy || save == nil)
        }.padding(16).background(OxidePalette.panelRaised)
    }

    private func resetReview() {
        review = nil
        selected = []
        error = nil
        notice = nil
        checkedSnapshot = nil
    }

    @MainActor
    private func read(_ application: AppStateSettingsApplication, target: AppSettingsTarget, approve: Bool) async {
        review = nil
        selected = []
        error = nil
        do {
            let response = try await store.reviewSettingsDrift(application: application, target: target, approve: approve)
            if appID == application.id && self.target == target {
                checkedSnapshot = store.snapshot?.generatedAt
                review = response
            }
        } catch {
            if appID == application.id && self.target == target { showError(error) }
        }
    }

    private func reconcile(_ selection: SettingsDriftSelection, restoring: Bool) {
        guard !busy, displayedReview?.reviewToken == selection.token, let application else { return }
        operation = restoring ? "Restoring selected settings…" : "Saving selected settings…"
        notice = nil
        Task {
            defer { operation = nil }
            do {
                notice = try await store.reconcileSettingsDrift(selection, restoring: restoring)
                await read(application, target: selection.target, approve: false)
            } catch {
                review = nil
                selected = []
                showError(error)
            }
        }
    }

    private func showError(_ failure: Error) {
        if let apiError = failure as? ManagementAPIError, case let .commandFailed(_, message) = apiError {
            error = message
        } else {
            error = failure.localizedDescription
        }
    }
}
