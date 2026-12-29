import SwiftUI

struct OverviewConfigurationStatus {
    struct State: Equatable {
        let title: String
        let detail: String
        var needsAttention = false
    }

    static func local(plan: MachineDriftPlan?, isScanning: Bool, error: String?) -> State {
        if isScanning {
            return State(title: "Scanning this Mac", detail: "Checking installed software and managed files.")
        }
        if let error {
            return State(title: "Scan could not finish", detail: error, needsAttention: true)
        }
        guard let plan else {
            return State(title: "Not checked yet", detail: "Scan this Mac for changes you can keep or restore.")
        }
        return State(
            title: plan.summary,
            detail: plan.preferenceDifferenceCount > 0
                ? "System preferences differ. Compare configured and actual values in Changes."
                : plan.directoryDifferenceCount > 0
                ? "Managed directory files differ. Open Changes to see read-only diffs."
                : plan.userVersionDifferenceCount > 0
                ? "User profile versions differ from system pins. Review them in Changes."
                : plan.storeDifferenceCount > 0
                ? "Mac App Store inventory differs from the configuration. Review it in Changes."
                : plan.differenceCount > plan.items.count
                ? "Pinned Nix outputs differ. Review expected and installed versions in Changes."
                : plan.warnings.isEmpty
                ? "Keep selected changes in the configuration, or restore them on this Mac."
                : "Some areas were not checked. Open the review for coverage details.",
            needsAttention: plan.differenceCount > 0 || !plan.warnings.isEmpty
        )
    }

    static func apply(state: String, isApplying: Bool) -> State {
        if isApplying {
            return State(title: "Applying configuration", detail: "Follow the build and activation in Changes.")
        }
        switch state {
        case "current":
            return State(title: "Checkout matches the applied configuration", detail: "Nothing pending in this checkout. Local drift is checked separately.")
        case "pending":
            return State(title: "Configuration waiting to apply", detail: "Review what will change on this Mac. Applying does not push to Git.", needsAttention: true)
        default:
            return State(title: "Applied configuration unknown", detail: "Review Changes to establish a baseline before relying on this comparison.", needsAttention: true)
        }
    }

    static func publish(git: GitState?, saved: MachineDriftPublication?) -> State {
        if saved?.state == "localChanges" {
            return State(title: "Saved changes to commit", detail: "Review the saved files in your Git client. They have not been committed or pushed by Nix Me.", needsAttention: true)
        }
        guard let git, git.repository else {
            return State(title: "Git status unavailable", detail: "Open the checkout to review publication in your Git client.")
        }
        if git.dirty {
            return State(title: "Uncommitted checkout changes", detail: "Review the local files, then commit and push with your Git client.", needsAttention: true)
        }
        guard git.upstream != nil else {
            return State(title: "No upstream configured", detail: "Set an upstream in your Git client to compare publication status.")
        }
        let comparison = "Based on the last known upstream; no network check was made."
        if git.ahead > 0 && git.behind > 0 {
            return State(title: "Local and upstream branches differ", detail: "Review both sides in Git before pushing. " + comparison, needsAttention: true)
        }
        if git.ahead > 0 {
            return State(title: git.ahead == 1 ? "1 commit to push" : "\(git.ahead) commits to push", detail: comparison, needsAttention: true)
        }
        if git.behind > 0 {
            return State(title: "Upstream changes to review", detail: comparison, needsAttention: true)
        }
        if let saved, saved.state == "differentFromUpstream" || saved.state == "unavailable" {
            return State(title: "Verify saved changes in Git", detail: saved.detail, needsAttention: true)
        }
        return State(title: "Matches last known upstream", detail: comparison)
    }
}

struct OverviewConfigurationStatusView: View {
    let local: OverviewConfigurationStatus.State
    let apply: OverviewConfigurationStatus.State
    let publish: OverviewConfigurationStatus.State
    let reviewLocal: () -> Void
    let reviewApply: () -> Void
    let openRepository: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("CONFIGURATION STATUS")
                .oxideLabel(color: OxidePalette.green)
                .padding(.bottom, 8)
            row("This Mac", symbol: "desktopcomputer", state: local, button: "Review Mac Changes", action: reviewLocal)
            Divider()
            row("Apply to This Mac", symbol: "arrow.down.doc", state: apply, button: "Review Configuration", action: reviewApply)
            Divider()
            row("Publish to Git", symbol: "arrow.up.doc", state: publish, button: "Open Repository", action: openRepository)
        }
        .oxidePanel()
    }

    private func row(_ label: String, symbol: String, state: OverviewConfigurationStatus.State,
                     button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(state.needsAttention ? OxidePalette.amber : OxidePalette.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(label).oxideLabel()
                Text(state.title).font(.headline)
                Text(state.detail).font(.callout).foregroundStyle(OxidePalette.secondary)
                    .lineLimit(2)
                    .help(state.detail)
            }
            Spacer(minLength: 6)
            Button(button, action: action)
                .buttonStyle(OxideButtonStyle(variant: .secondary))
                .fixedSize()
        }
        .padding(.vertical, 12)
    }
}
