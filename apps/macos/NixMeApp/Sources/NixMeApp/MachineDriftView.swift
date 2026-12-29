import SwiftUI

struct MachineDriftView: View {
    @ObservedObject var store: DashboardStore
    @State private var selected = Set<String>()
    @State private var proposal: MachineDriftProposal?
    @State private var reviewError: String?
    @State private var isPreparing = false
    @State private var confirmRestore = false
    @State private var destinationChoices: [String: String] = [:]

    private var items: [MachineDriftItem] { store.machineDrift?.items ?? [] }
    private var selection: [MachineDriftItem] { items.filter { selected.contains($0.id) } }
    private var busy: Bool {
        store.isReconciling || store.isScanningDrift || store.isLoading || store.isApplying || store.isUpdating || isPreparing
    }
    private var destinations: [MachineDriftDestination] {
        guard let plan = store.machineDrift else { return [] }
        return plan.destinations ?? [MachineDriftDestination(id: "machine:\(plan.host)", scope: "machine", name: plan.host,
            source: "nix/hosts/machines/\(plan.host)/default.nix", path: plan.destination, hosts: [plan.host])]
    }
    private var assignments: [String: String] {
        MachineDriftSelection.destinationsByItem(selection, choices: destinationChoices, host: store.machineDrift?.host ?? "")
    }
    private func destination(for item: MachineDriftItem) -> MachineDriftDestination? {
        let id = MachineDriftSelection.destinationsByItem([item], choices: destinationChoices, host: store.machineDrift?.host ?? "")[item.id]
        return destinations.first { $0.id == id }
    }
    private var canPrepare: Bool {
        MachineDriftSelection.canPrepare(selection) && selection.allSatisfy { destination(for: $0)?.accepts([$0]) == true }
    }
    private var request: MachineDriftRequest? {
        guard let plan = store.machineDrift else { return nil }
        return MachineDriftRequest(token: plan.token, ids: selection.map(\.id), proposalToken: proposal?.proposalToken,
                                   destinationsByItem: assignments)
    }
    private var reviewed: Bool { request.map { proposal?.matches($0) == true } ?? false }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Machine Drift").font(.title2.bold())
                            Text("Compare this Mac with the configuration. Only selected items can be saved or restored.").foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Scan Again", systemImage: "arrow.clockwise") { Task { await store.scanMachineDrift() } }
                            .buttonStyle(OxideButtonStyle(variant: .secondary)).disabled(busy)
                    }
                    if store.isReconciling || store.isScanningDrift || isPreparing {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(store.machineDriftProgress ?? (isPreparing ? "Preparing the repository diff…" : "Comparing this Mac with the configuration…"))
                        }
                    }
                    if let error = store.machineDriftError { Text(error).foregroundStyle(OxidePalette.amber).textSelection(.enabled) }
                    if let result = store.machineDriftResult { resultView(result) }
                    if let publication = store.machineDrift?.publication {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(publication.title, systemImage: "arrow.up.doc").font(.headline)
                            Text(publication.detail).font(.callout).foregroundStyle(.secondary)
                            Text(publication.path).font(.caption.monospaced()).textSelection(.enabled)
                            Button("Show Saved Changes") { store.revealConfigurationFile(publication.path) }
                        }.padding(16).background(OxidePalette.panel)
                    }
                    if let plan = store.machineDrift {
                        if let preferences = plan.systemPreferences, !preferences.isEmpty {
                            SystemPreferencePanel(preferences: preferences)
                        }
                        ForEach(plan.directories ?? []) { directory in
                            directoryPanel(directory, token: plan.token)
                        }
                        if let versions = plan.nixVersions, !versions.isEmpty {
                            NixVersionPanel(versions: versions)
                        }
                        if let packages = plan.nixUserPackages, !packages.isEmpty {
                            NixUserProfilePanel(packages: packages)
                        }
                        if let apps = plan.macAppStore, !apps.isEmpty {
                            MacAppStoreInventoryPanel(apps: apps)
                        }
                        if plan.needsSavingSupport == true {
                            Label("This checkout needs saving support. The review includes those setup files; nothing is changed yet.", systemImage: "info.circle")
                                .font(.callout).foregroundStyle(.secondary)
                        } else if plan.canKeepChanges == false {
                            Label("This checkout cannot safely accept these changes yet. Choose an updated checkout; no files have been written.", systemImage: "exclamationmark.triangle")
                                .font(.callout).foregroundStyle(OxidePalette.amber)
                        }
                        if !items.isEmpty {
                            HStack {
                                Text("\(selected.count) selected").font(.headline)
                                Button("Select All") { selected = Set(items.prefix(100).map(\.id)) }
                                Button("Clear") { selected = [] }
                                Spacer()
                            }.disabled(busy)
                            ForEach(["cask", "formula", "file"], id: \.self) { kind in
                                let group = items.filter { $0.kind == kind }
                                if let first = group.first {
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(first.category.uppercased()).oxideLabel(color: OxidePalette.green).padding(16)
                                        ForEach(group) { item in Divider(); driftRow(item) }
                                    }.background(OxidePalette.panel).overlay(Rectangle().stroke(OxidePalette.border))
                                }
                            }
                        } else if plan.differenceCount == 0 {
                            Label(plan.summary, systemImage: plan.warnings.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
                                .font(.headline).padding(.vertical, 24)
                        }
                        if !plan.warnings.isEmpty {
                            DisclosureGroup("Scan notes (\(plan.warnings.count))") {
                                VStack(alignment: .leading, spacing: 8) {
                                    ForEach(Array(plan.warnings.enumerated()), id: \.offset) { _, warning in
                                        Text(warning).font(.callout).foregroundStyle(OxidePalette.amber)
                                    }
                                }.padding(.top, 10)
                            }
                        }
                        Text("Last scan: \(plan.checkedAt)").font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        if let reviewError { Text(reviewError).foregroundStyle(OxidePalette.amber).textSelection(.enabled) }
                        if let proposal, reviewed {
                            Text("Review the configuration changes").font(.title3.bold())
                            Text("Each item goes to its chosen destination. Effects happen on each host's next apply, not now.")
                                .font(.callout).foregroundStyle(.secondary)
                            ForEach(proposal.destinations ?? []) { destination in
                                VStack(alignment: .leading, spacing: 4) {
                                    Label(destination.title, systemImage: destination.symbol).font(.headline)
                                    ForEach(selection.filter { proposal.destinationsByItem?[$0.id] == destination.id }) { item in
                                        Text(item.saveEffect).font(.callout)
                                    }
                                    Text(destination.path).font(.caption.monospaced()).textSelection(.enabled)
                                }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(OxidePalette.panel)
                            }
                            if let impact = proposal.impact, !impact.isEmpty {
                                DisclosureGroup("Effects on \(impact.count) hosts") {
                                    VStack(alignment: .leading, spacing: 12) {
                                        ForEach(impact) { entry in
                                            VStack(alignment: .leading, spacing: 4) {
                                                Label(entry.host, systemImage: "desktopcomputer").font(.headline)
                                                ForEach(entry.effects, id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary) }
                                            }
                                        }
                                    }.padding(.top, 8)
                                }
                            }
                            ForEach(proposal.localFiles) { file in
                                if let difference = file.difference {
                                    Text(file.id.replacingOccurrences(of: "file:", with: "")).font(.headline)
                                    diffView(difference)
                                }
                            }
                            if proposal.needsSavingSupport {
                                Text("Also adds the saving-support module and imports it in this checkout. Nix will validate all changes before accepting the save.")
                                    .font(.callout).foregroundStyle(OxidePalette.amber)
                            }
                            ForEach(proposal.files) { file in
                                if (proposal.destinations?.map(\.path) ?? [proposal.destination]).contains(file.path) {
                                    Text(file.path).font(.caption.monospaced()).textSelection(.enabled)
                                    diffView(file.difference)
                                } else {
                                    DisclosureGroup(file.path) { diffView(file.difference) }
                                }
                            }
                            Text("Review for private data. Saved file contents are plain text in the repository and Nix store.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.id("configuration-review")
                    DisclosureGroup("What is checked?") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("System preferences compare declared values with stored macOS defaults. Nix checks the active system and default user profiles. Homebrew and the Mac App Store check presence only. Available upgrades are listed under Updates. Unmanaged files are not checked.")
                                .font(.callout).foregroundStyle(.secondary)
                            Button("Review App Preferences") { store.selectedSection = .harness }
                        }.padding(.top, 8)
                    }
                }.padding(24)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !selection.isEmpty {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(selection.count) SELECTED · \(Set(assignments.values).count) DESTINATION\(Set(assignments.values).count == 1 ? "" : "S")").oxideLabel(color: OxidePalette.green)
                            Text(selection.contains(where: { $0.kind == "file" }) && !reviewed
                                ? "Review reads the selected files. Nothing is saved yet."
                                : "Save locally, then commit and push with your Git client.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Restore on This Mac…", role: .destructive) { confirmRestore = true }
                            .buttonStyle(OxideButtonStyle(variant: .destructive))
                            .help("Restore the selected items to match the configuration without editing the repository.")
                            .disabled(busy || !selection.allSatisfy(\.canRestore))
                        Button(reviewed ? "Save to Configuration" : "Review Save") {
                            if reviewed { perform("keep") }
                            else { prepare { withAnimation { scroll.scrollTo("configuration-review", anchor: .top) } } }
                        }.buttonStyle(OxideButtonStyle(variant: .primary)).disabled(busy || !canPrepare)
                    }.padding(20).background(OxidePalette.panelRaised)
                        .overlay(alignment: .top) { Rectangle().fill(OxidePalette.border).frame(height: 1) }
                }
            }
        }
        .onChange(of: store.machineDrift?.token) { _, _ in selected = []; proposal = nil; reviewError = nil; destinationChoices = [:] }
        .onChange(of: selected) { _, _ in proposal = nil; reviewError = nil }
        .onChange(of: destinationChoices) { _, _ in proposal = nil; reviewError = nil }
        .confirmationDialog("Restore selected items on this Mac?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Restore Selected Items", role: .destructive) { perform("restore") }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("CONFIGURATION → MAC\n\n" + selection.map(\.restoreEffect).joined(separator: "\n")
                + "\n\nThis changes your Mac, not the repository. Files are backed up; apps may be uninstalled without deleting their user data. Unselected items stay unchanged.")
        }
    }

    private func resultView(_ result: MachineDriftResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(result.message).font(.headline)
            ForEach(result.results) { item in
                Label("\(item.id): \(item.message)", systemImage: item.success ? "checkmark.circle" : "exclamationmark.triangle")
                    .foregroundStyle(item.success ? OxidePalette.green : OxidePalette.amber).textSelection(.enabled)
            }
            if result.success && result.action == "keep" {
                ForEach(result.filesWritten ?? [], id: \.self) { path in
                    Button("Show \(path)") { store.revealConfigurationFile(path) }
                }
                Button("Open Repository Folder") { store.openConfiguration() }
            }
        }.padding(16).background(OxidePalette.panel)
    }

    private func driftRow(_ item: MachineDriftItem) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Toggle(item.name, isOn: Binding(get: { selected.contains(item.id) }, set: { value in
                if value { selected.insert(item.id) } else { selected.remove(item.id) }
            })).labelsHidden().toggleStyle(.checkbox)
                .disabled(busy || (!selected.contains(item.id) && selected.count >= 100))
            Image(systemName: item.symbol).foregroundStyle(OxidePalette.green).frame(width: 24)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.name).font(.headline)
                Text("Mac: \(item.current) · Configuration: \(item.expected)").font(.callout).foregroundStyle(.secondary)
                Text(item.saveEffect).font(.caption).foregroundStyle(OxidePalette.green)
                if item.conflict == true { Text("Both copies changed. Review before saving.").foregroundStyle(OxidePalette.amber) }
                if !item.canKeep && item.kind == "file" { Text("This redirected file cannot be saved automatically.").font(.caption).foregroundStyle(OxidePalette.amber) }
            }
            Spacer()
            if let destination = destination(for: item), item.canKeep {
                VStack(alignment: .leading, spacing: 6) {
                    Picker("Save to", selection: Binding(get: { destination.id }, set: { destinationChoices[item.id] = $0 })) {
                        ForEach(destinations.filter { $0.accepts([item]) }) { option in
                            Text(option.title).tag(option.id)
                        }
                    }.pickerStyle(.menu).accessibilityLabel("Destination for \(item.name)")
                        .disabled(busy || item.kind == "file")
                    Text(item.kind == "file" ? "Dotfiles stay on this machine" : "Applies to \(destination.hosts.count) host\(destination.hosts.count == 1 ? "" : "s")")
                        .font(.caption).foregroundStyle(.secondary)
                    DisclosureGroup("Destination details") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Hosts: \(destination.hosts.joined(separator: ", "))")
                            Text("Source: \(destination.source)").font(.caption.monospaced())
                            Text("Save file: \(destination.path)").font(.caption.monospaced())
                            if destination.scope != "machine" {
                                Text("Future hosts using this layer inherit it too. More specific exceptions are checked in the review.")
                            }
                        }.font(.caption).textSelection(.enabled).padding(.top, 6)
                    }
                }.frame(width: 320, alignment: .leading)
            }
        }.padding(16).accessibilityElement(children: .contain)
    }

    private func directoryPanel(_ directory: ManagedDirectory, token: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("MANAGED DIRECTORY · READ ONLY", systemImage: "folder").oxideLabel(color: OxidePalette.green)
            HStack {
                Text(directory.path).font(.headline)
                Text(directory.recursive ? "Recursive" : "Linked").foregroundStyle(.secondary)
                Spacer()
                Text("\(directory.files.count) changed").foregroundStyle(.secondary)
            }
            ForEach(directory.files) { file in
                DirectoryFileReview(file: file, load: { try await store.directoryDiff(id: file.id, token: token) },
                                    display: diffView).id(token + file.id)
            }
            if !directory.localOnly.isEmpty {
                DisclosureGroup("Local only (\(directory.localOnly.count)) · not managed") {
                    ForEach(directory.localOnly, id: \.self) { Text($0).font(.caption.monospaced()) }
                }
            }
            if directory.unchecked > 0 {
                Label("\(directory.unchecked) unchecked: private, unreadable or unsupported",
                      systemImage: "exclamationmark.shield").foregroundStyle(OxidePalette.amber)
            }
        }.oxidePanel()
    }

    private func diffView(_ text: String) -> some View {
        GeometryReader { geometry in
            ScrollView([.horizontal, .vertical]) {
                Text(highlightedDiff(text)).font(.caption.monospaced()).textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: true)
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height, alignment: .topLeading)
            }
        }.frame(height: 220).padding(12).background(OxidePalette.panel)
    }

    private func highlightedDiff(_ text: String) -> AttributedString {
        var result = AttributedString()
        for line in text.components(separatedBy: "\n") {
            var content = AttributedString(line + "\n")
            if line.hasPrefix("+") { content.foregroundColor = OxidePalette.green }
            else if line.hasPrefix("-") { content.foregroundColor = OxidePalette.amber }
            result.append(content)
        }
        return result
    }

    private func prepare(showReview: @escaping () -> Void) {
        guard let request else { return }
        isPreparing = true
        reviewError = nil
        Task {
            defer { isPreparing = false }
            do {
                let response = try await store.prepareMachineChanges(request)
                if store.machineDrift?.token == request.token && selected == Set(request.ids)
                    && assignments == request.destinationsByItem {
                    guard response.matches(request) else {
                        reviewError = "The management backend did not confirm each destination. Update the configuration checkout and try again. Nothing was saved."
                        showReview()
                        return
                    }
                    proposal = response
                    showReview()
                }
            } catch { reviewError = error.localizedDescription; showReview() }
        }
    }

    private func perform(_ command: String) {
        guard let request else { return }
        Task { await store.reconcileMachine(command, request: request) }
    }
}

private struct DirectoryFileReview<Content: View>: View {
    let file: ManagedDirectory.File
    let load: () async throws -> String
    let display: (String) -> Content
    @State private var expanded = false
    @State private var difference: String?
    @State private var error: String?

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            if let difference { display(difference) }
            else if let error { Text(error).foregroundStyle(OxidePalette.amber) }
            else { ProgressView("Checking file…").controlSize(.small) }
        } label: {
            HStack {
                Text(file.path).font(.callout.monospaced())
                Spacer()
                Text(file.change == "missing" ? "Missing" : "Modified").foregroundStyle(OxidePalette.amber)
            }
        }.task(id: expanded) {
            difference = nil
            error = nil
            guard expanded else { return }
            do {
                let text = try await load()
                if !Task.isCancelled { difference = text }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}

private struct SystemPreferencePanel: View {
    let preferences: [SystemPreferenceComparison]
    @State private var showMatching = false

    var body: some View {
        let matching = preferences.filter { $0.status == .matching }
        let other = preferences.filter { $0.status != .matching }
        return VStack(alignment: .leading, spacing: 12) {
            Label("SYSTEM PREFERENCES · READ ONLY", systemImage: "slider.horizontal.3")
                .oxideLabel(color: OxidePalette.green)
            Text("Declared macOS settings compared with stored values. Pending changes and unreadable keys do not count as drift.")
                .font(.callout).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
                GridRow {
                    Text("Preference")
                    Text("Configured")
                    Text("This Mac")
                    Text("Status")
                }.font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(other) { row($0) }
                if showMatching {
                    ForEach(matching) { row($0) }
                }
            }
            if !matching.isEmpty {
                Button("\(showMatching ? "Hide" : "Show") \(matching.count) matching \(matching.count == 1 ? "preference" : "preferences")",
                       systemImage: showMatching ? "chevron.down" : "chevron.right") {
                    showMatching.toggle()
                }.buttonStyle(.borderless)
            }
        }.oxidePanel()
    }

    private func row(_ preference: SystemPreferenceComparison) -> some View {
        GridRow {
            VStack(alignment: .leading, spacing: 3) {
                Text(preference.key)
                Text("\(preference.scope.capitalized) · \(preference.domainLabel)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(preference.configured).monospaced()
            Text(preference.actual ?? (preference.status == .unavailable ? "Unknown" : "Not set")).monospaced()
            Text(preference.status.label)
                .foregroundStyle(preference.status.isDifference ? OxidePalette.amber : OxidePalette.secondary)
        }.font(.callout).textSelection(.enabled)
    }
}

private struct MacAppStoreInventoryPanel: View {
    let apps: [MacAppStoreInventoryEntry]
    @State private var showInstalled = false

    var body: some View {
        let installed = apps.filter { $0.status == .installed }
        let other = apps.filter { $0.status != .installed }
        return VStack(alignment: .leading, spacing: 12) {
            Label("MAC APP STORE · READ ONLY", systemImage: "apple.logo")
                .oxideLabel(color: OxidePalette.green)
            Text("Matched by App Store ID. Only missing and installed-only apps count as drift. New versions appear under Updates.")
                .font(.callout).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
                GridRow {
                    Text("Configuration")
                    Text("This Mac")
                    Text("Version")
                    Text("Status")
                }.font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(other) { row($0) }
                if showInstalled {
                    ForEach(installed) { row($0) }
                }
            }
            if !installed.isEmpty {
                Button("\(showInstalled ? "Hide" : "Show") \(installed.count) matching \(installed.count == 1 ? "app" : "apps")",
                       systemImage: showInstalled ? "chevron.down" : "chevron.right") {
                    showInstalled.toggle()
                }.buttonStyle(.borderless)
            }
        }.oxidePanel()
    }

    private func row(_ app: MacAppStoreInventoryEntry) -> some View {
        GridRow {
            Text(app.configuredName ?? "Not configured")
            Text(app.installedName ?? "Not installed")
            Text(app.installedVersion ?? "—").monospacedDigit()
            Text(app.status.label)
                .foregroundStyle(app.status.isDifference ? OxidePalette.amber : OxidePalette.secondary)
        }.font(.callout).textSelection(.enabled).help("App Store ID: \(app.storeId)")
    }
}

private struct NixUserProfilePanel: View {
    let packages: [NixUserPackage]
    @State private var showOther = false

    var body: some View {
        let differences = packages.filter { $0.status == .different }
        let other = packages.filter { $0.status != .different }
        return VStack(alignment: .leading, spacing: 12) {
            Label("NIX USER PROFILE · READ ONLY", systemImage: "person.crop.circle")
                .oxideLabel(color: OxidePalette.green)
            Text("Installed for your account, separate from system packages. Only versions that differ from a system pin count as drift.")
                .font(.callout).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
                GridRow {
                    Text("Package")
                    Text("User version")
                    Text("System pin")
                    Text("Status")
                }.font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(differences) { row($0) }
                if showOther {
                    ForEach(other) { row($0) }
                }
            }
            if !other.isEmpty {
                Button("\(showOther ? "Hide" : "Show") \(other.count) \(differences.isEmpty ? "user" : "other") \(other.count == 1 ? "package" : "packages")",
                       systemImage: showOther ? "chevron.down" : "chevron.right") {
                    showOther.toggle()
                }.buttonStyle(.borderless)
            }
        }.oxidePanel()
    }

    private func row(_ package: NixUserPackage) -> some View {
        GridRow {
            Text(package.name)
            Text(package.installed.isEmpty ? "Unknown" : package.installed)
            Text(package.expected ?? "None")
            Text(package.status.label)
                .foregroundStyle(package.status == .different ? OxidePalette.amber : OxidePalette.secondary)
        }.font(.callout.monospaced()).textSelection(.enabled)
    }
}

private struct NixVersionPanel: View {
    let versions: [NixVersionComparison]
    @State private var showMatching = false
    private var matching: [NixVersionComparison] { versions.filter { $0.status == .matching } }
    private var other: [NixVersionComparison] { versions.filter { $0.status != .matching } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("NIX SYSTEM PACKAGES · READ ONLY", systemImage: "shippingbox")
                .oxideLabel(color: OxidePalette.green)
            Text("Compared with the active system profile. Different builds can share a version. Homebrew upgrades are under Updates.")
                .font(.callout).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
                GridRow {
                    Text("Package")
                    Text("Expected")
                    Text("Installed")
                    Text("Status")
                }.font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(other) { version in row(version) }
                if showMatching {
                    ForEach(matching) { version in row(version) }
                }
            }
            if !matching.isEmpty {
                Button("\(showMatching ? "Hide" : "Show") \(matching.count) matching Nix \(matching.count == 1 ? "package" : "packages")",
                       systemImage: showMatching ? "chevron.down" : "chevron.right") {
                    showMatching.toggle()
                }.buttonStyle(.borderless)
            }
        }.oxidePanel()
    }

    private func row(_ version: NixVersionComparison) -> some View {
        GridRow {
            Text(version.name)
            Text(version.expected.isEmpty ? "Unavailable" : version.expected.joined(separator: ", "))
            Text(version.installed.isEmpty ? "Unverified" : version.installed.joined(separator: ", "))
            Text(version.status.label)
                .foregroundStyle(version.status == .different ? OxidePalette.amber : OxidePalette.secondary)
        }.font(.callout.monospaced()).textSelection(.enabled)
    }
}
