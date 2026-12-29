import XCTest
@testable import NixMeApp

final class MachineDriftTests: XCTestCase {
    func testDirectoryDriftCountsOnlyManagedChanges() throws {
        let json = #"""
        {"schemaVersion":1,"host":"test","token":"scan","checkedAt":"now","destination":"test.json",
         "items":[],"warnings":[],"directories":[{"path":".config/demo","recursive":true,
         "files":[{"id":"one","path":"nested/theme","change":"modified"},{"id":"two","path":"size","change":"missing"}],
         "localOnly":["local"],"unchecked":1}]}
        """#
        let plan = try JSONDecoder().decode(MachineDriftPlan.self, from: Data(json.utf8))
        XCTAssertEqual(plan.differenceCount, 2)
        XCTAssertTrue(plan.items.isEmpty)
        XCTAssertEqual(plan.directories?.first?.localOnly, ["local"])
        XCTAssertTrue(OverviewConfigurationStatus.local(plan: plan, isScanning: false, error: nil).needsAttention)
    }

    func testSystemPreferencesCountOnlyConfirmedDrift() throws {
        let json = #"""
        {"schemaVersion":1,"host":"test","token":"scan","checkedAt":"now","destination":"test.json",
         "items":[],"warnings":[],"systemPreferences":[
           {"scope":"user","domain":"com.apple.dock","key":"tilesize","configured":"32","actual":"24","status":"different"},
           {"scope":"user","domain":"-g","key":"KeyRepeat","configured":"2","status":"missing"},
           {"scope":"user","domain":"-g","key":"AppleInterfaceStyle","configured":"Dark","actual":"Light","status":"pending"},
           {"scope":"system","domain":"/Library/Preferences/com.apple.alf","key":"globalstate","configured":"1","status":"unavailable"},
           {"scope":"user","domain":"com.apple.finder","key":"ShowPathbar","configured":"true","actual":"true","status":"matching"},
           {"scope":"user","domain":"com.apple.dock","key":"autohide","configured":"true","status":"unknown"}]}
        """#
        let plan = try JSONDecoder().decode(MachineDriftPlan.self, from: Data(json.utf8))
        XCTAssertEqual(plan.differenceCount, 2)
        XCTAssertEqual(plan.systemPreferences?.first?.actual, "24")
        XCTAssertEqual(plan.systemPreferences?[1].domainLabel, "Global preferences")
        XCTAssertTrue(plan.items.isEmpty)
        XCTAssertTrue(OverviewConfigurationStatus.local(plan: plan, isScanning: false, error: nil).detail.contains("System preferences"))
    }

    func testAppStoreCountsOnlyPresenceDriftAndIsReadOnly() throws {
        let json = #"""
        {"schemaVersion":1,"host":"test","token":"scan","checkedAt":"now","destination":"test.json",
         "items":[],"warnings":[],"macAppStore":[
           {"storeId":1,"configuredName":"PDF-Expert","installedName":"PDF Expert","installedVersion":"2.1","status":"installed"},
           {"storeId":2,"configuredName":"Missing","status":"missing"},
           {"storeId":3,"configuredName":"New","status":"pendingAdd"},
           {"storeId":4,"installedName":"Old","status":"pendingRemove"},
           {"storeId":5,"installedName":"Local","status":"extra"},
           {"storeId":6,"installedName":"Unknown","status":"unknown"}]}
        """#
        let plan = try JSONDecoder().decode(MachineDriftPlan.self, from: Data(json.utf8))
        XCTAssertEqual(plan.differenceCount, 2)
        XCTAssertTrue(plan.items.isEmpty)
        XCTAssertEqual(plan.macAppStore?.first?.installedVersion, "2.1")
        XCTAssertTrue(OverviewConfigurationStatus.local(plan: plan, isScanning: false, error: nil).detail.contains("Mac App Store"))
    }

    func testUserProfileCountsOnlyPinnedVersionDifferences() throws {
        let json = #"""
        {"schemaVersion":1,"host":"test","token":"scan","checkedAt":"now","destination":"test.json",
         "items":[],"warnings":[],"nixUserPackages":[
           {"name":"demo","installed":"1","expected":"2","status":"different"},
           {"name":"local","installed":"9","expected":null,"status":"unpinned"},
           {"name":"tool","installed":"2","expected":"2","status":"matching"},
           {"name":"other","installed":"","expected":"2","status":"unknown"}]}
        """#
        let plan = try JSONDecoder().decode(MachineDriftPlan.self, from: Data(json.utf8))
        XCTAssertEqual(plan.differenceCount, 1)
        XCTAssertTrue(plan.items.isEmpty)
        XCTAssertEqual(plan.nixUserPackages?.count, 4)
        XCTAssertTrue(OverviewConfigurationStatus.local(plan: plan, isScanning: false, error: nil).detail.contains("User profile"))
    }

    func testVersionsCountOnlyLiveDifferencesAndAreNotSelectable() throws {
        let json = #"""
        {"schemaVersion":1,"host":"test","token":"scan","checkedAt":"now","destination":"test.json",
         "items":[],"warnings":[],"nixVersions":[
           {"name":"git","expected":["2.50"],"installed":["2.40"],"status":"pending"},
           {"name":"jq","expected":["1.7"],"installed":["1.7"],"status":"matching"},
           {"name":"tree","expected":["2"],"installed":[],"status":"different"},
           {"name":"fd","expected":["10"],"installed":[],"status":"unknown"}]}
        """#
        let plan = try JSONDecoder().decode(MachineDriftPlan.self, from: Data(json.utf8))
        XCTAssertEqual(plan.differenceCount, 1)
        XCTAssertEqual(plan.summary, "1 local difference to review")
        XCTAssertTrue(plan.items.isEmpty)
        XCTAssertEqual(plan.nixVersions?.first?.installed, ["2.40"])
        XCTAssertTrue(OverviewConfigurationStatus.local(plan: plan, isScanning: false, error: nil).needsAttention)
    }

    func testProposalMustMatchBothSelectionAndScan() {
        let proposal = MachineDriftProposal(token: "scan", ids: ["cask:app"], proposalToken: "review", destination: "test.json", needsSavingSupport: false, files: [])
        XCTAssertTrue(proposal.matches(MachineDriftRequest(token: "scan", ids: ["cask:app"])))
        XCTAssertFalse(proposal.matches(MachineDriftRequest(token: "other", ids: ["cask:app"])))
        XCTAssertFalse(proposal.matches(MachineDriftRequest(token: "scan", ids: ["cask:other"])))
    }

    func testSoftwareDoesNotRequireReadingFileContents() throws {
        XCTAssertTrue(MachineDriftSelection.canPrepare([try item("formula:tool", kind: "formula")]))
        XCTAssertFalse(MachineDriftSelection.canPrepare([try item("cask:app", kind: "cask", canKeep: false)]))
        XCTAssertFalse(MachineDriftSelection.canPrepare([]))
    }

    func testChangingDestinationRequiresNewReview() {
        var proposal = MachineDriftProposal(token: "scan", ids: ["cask:app"], proposalToken: "review", destination: "dev.json", needsSavingSupport: false, files: [])
        proposal.destinationID = "profile:dev"
        XCTAssertTrue(proposal.matches(MachineDriftRequest(token: "scan", ids: ["cask:app"], destinationID: "profile:dev")))
        XCTAssertFalse(proposal.matches(MachineDriftRequest(token: "scan", ids: ["cask:app"], destinationID: "shared:all")))
    }

    func testDotfilesRestrictTheDestinationToThisMachine() throws {
        let shared = MachineDriftDestination(id: "shared:all", scope: "shared", name: "all", source: "shared.nix", path: "shared.json", hosts: ["one", "two"])
        XCTAssertTrue(shared.accepts([try item("formula:tool", kind: "formula")]))
        XCTAssertFalse(shared.accepts([try item("file:config", kind: "file")]))
        XCTAssertEqual(shared.title, "Shared defaults")
    }

    func testEachItemKeepsItsOwnDestinationWithMachineDefault() throws {
        let app = try item("cask:app", kind: "cask")
        let tool = try item("formula:tool", kind: "formula")
        let file = try item("file:config", kind: "file")
        let choices = [app.id: "profile:work", file.id: "shared:all", "cask:unselected": "profile:dev"]
        let selected = MachineDriftSelection.destinationsByItem([app, tool, file], choices: choices, host: "test")
        XCTAssertEqual(selected, [app.id: "profile:work", tool.id: "machine:test", file.id: "machine:test"])
        XCTAssertEqual(MachineDriftSelection.destinationsByItem([app], choices: choices, host: "test"), [app.id: "profile:work"])
    }

    func testMixedDestinationReviewIsBoundToEveryItemAssignment() {
        var proposal = MachineDriftProposal(token: "scan", ids: ["cask:app", "formula:tool"], proposalToken: "review", destination: "dev.json", needsSavingSupport: false, files: [])
        let destinations = ["cask:app": "machine:test", "formula:tool": "profile:dev"]
        proposal.destinationsByItem = destinations
        var request = MachineDriftRequest(token: "scan", ids: ["formula:tool", "cask:app"], destinationsByItem: destinations)
        XCTAssertTrue(proposal.matches(request))
        request.destinationsByItem?["cask:app"] = "profile:dev"
        XCTAssertFalse(proposal.matches(request))
        request.destinationsByItem = ["formula:tool": "profile:dev"]
        XCTAssertFalse(proposal.matches(request))
    }

    func testIncompleteScanDoesNotClaimNoDrift() {
        let plan = MachineDriftPlan(schemaVersion: 1, host: "test", token: "token", checkedAt: "now", destination: "test.json", items: [], warnings: ["Homebrew unavailable"])
        XCTAssertEqual(plan.summary, "Some areas could not be checked")
    }

    func testRestoreLabelsWarnOfUninstallation() throws {
        XCTAssertEqual(try item("cask:app", kind: "cask").restoreEffect, "Uninstall app")
        XCTAssertEqual(try item("file:config", kind: "file").restoreEffect, "Back up and restore config")
    }

    func testSavingAnExtraAppChangesConfigurationNotMachine() throws {
        let app = try item("cask:app", kind: "cask")
        XCTAssertEqual(app.saveEffect, "Add app to the configuration")
        XCTAssertEqual(app.restoreEffect, "Uninstall app")
    }

    func testPublicationStatusNeverClaimsAFreshRemoteCheck() {
        let saved = MachineDriftPublication(path: "test.json", state: "localChanges")
        XCTAssertEqual(saved.title, "Configuration changes to commit")
        let clean = MachineDriftPublication(path: "test.json", state: "matchesLastKnownUpstream")
        XCTAssertTrue(clean.detail.contains("Remote status has not been refreshed"))
    }

    private func item(_ id: String, kind: String, canKeep: Bool = true) throws -> MachineDriftItem {
        let name = id.components(separatedBy: ":").last!
        return MachineDriftItem(id: id, kind: kind, name: name, change: "extra", current: "Local", expected: "Absent", canKeep: canKeep, canRestore: true, note: "", conflict: nil)
    }
}
