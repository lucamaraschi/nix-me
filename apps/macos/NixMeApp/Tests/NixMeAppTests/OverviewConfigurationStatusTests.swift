import XCTest
@testable import NixMeApp

final class OverviewConfigurationStatusTests: XCTestCase {
    func testSavedDriftAndPendingApplyRemainIndependent() {
        let publication = MachineDriftPublication(path: "config/machine-state", state: "localChanges")
        let plan = MachineDriftPlan(schemaVersion: 1, host: "test", token: "scan", checkedAt: "now",
                                    destination: "test.json", items: [], warnings: [])
        XCTAssertEqual(OverviewConfigurationStatus.local(plan: plan, isScanning: false, error: nil).title,
                       "No drift found in checked areas")
        XCTAssertEqual(OverviewConfigurationStatus.apply(state: "pending", isApplying: false).title,
                       "Configuration waiting to apply")
        XCTAssertEqual(OverviewConfigurationStatus.publish(git: nil, saved: publication).title,
                       "Saved changes to commit")
        XCTAssertTrue(OverviewConfigurationStatus.apply(state: "current", isApplying: false).detail.contains("Local drift"))
    }

    func testFailedOrIncompleteScanDoesNotLookClean() {
        let plan = MachineDriftPlan(schemaVersion: 1, host: "test", token: "scan", checkedAt: "now",
                                    destination: "test.json", items: [], warnings: ["Homebrew unavailable"])
        XCTAssertTrue(OverviewConfigurationStatus.local(plan: plan, isScanning: false, error: nil).needsAttention)
        XCTAssertEqual(OverviewConfigurationStatus.local(plan: plan, isScanning: false, error: "Scan timed out").title,
                       "Scan could not finish")
        XCTAssertEqual(OverviewConfigurationStatus.local(plan: nil, isScanning: false, error: nil).title,
                       "Not checked yet")
    }

    func testGitDistinguishesUncommittedFromUnpushed() {
        XCTAssertEqual(OverviewConfigurationStatus.publish(git: git(dirty: true, ahead: 1), saved: nil).title,
                       "Uncommitted checkout changes")
        XCTAssertEqual(OverviewConfigurationStatus.publish(git: git(ahead: 1), saved: nil).title, "1 commit to push")
        XCTAssertEqual(OverviewConfigurationStatus.publish(git: git(ahead: 1, behind: 1), saved: nil).title,
                       "Local and upstream branches differ")
    }

    func testCleanCheckoutDoesNotClaimAFreshRemoteCheck() {
        let state = OverviewConfigurationStatus.publish(git: git(), saved: nil)
        XCTAssertEqual(state.title, "Matches last known upstream")
        XCTAssertTrue(state.detail.contains("no network check"))
        XCTAssertEqual(OverviewConfigurationStatus.publish(git: git(upstream: nil), saved: nil).title, "No upstream configured")
    }

    private func git(dirty: Bool = false, ahead: Int = 0, behind: Int = 0, upstream: String? = "origin/main") -> GitState {
        GitState(repository: true, branch: "main", revision: "rev", dirty: dirty, upstream: upstream,
                 ahead: ahead, behind: behind, remoteState: "unused")
    }
}
