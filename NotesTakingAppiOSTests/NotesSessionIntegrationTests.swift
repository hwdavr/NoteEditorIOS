import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Integration rows TC-US-2-04 to TC-US-2-07. They run the production `NotesService`, `DefaultNoteTitleRepository` and
/// `DefaultSessionRepository` together; only the HTTP answers (`notes-authenticated-titles.json`), the renewal provider
/// (fixture renewal responses) and the hosted browser (fixture grants) are doubles.
struct NotesSessionIntegrationTests {
    @Test func testHomePreviewExtractsReadableBody() async throws {
        let scenario = try SharedScenario.load("home-preview-rich-content.json")
        try scenario.requireScenarioID("home-preview-rich-content")
        let mock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        let responseItems = try #require(mock["response"] as? [[String: Any]])
        let body = try JSONSerialization.data(withJSONObject: responseItems)
        let expectedRoot = try #require(scenario.json["expected"] as? [String: Any])
        let expectedDomain = try #require(expectedRoot["domain"] as? [String: Any])
        let expectedNotes = try #require(expectedDomain["notes"] as? [[String: Any]])
        let expectedIDs = expectedNotes.compactMap { $0["id"] as? String }
        let expectedTitles = expectedNotes.compactMap { $0["title"] as? String }
        let expectedBodies = expectedNotes.map { $0["body"] as? String }
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (sessionRepository, identity) = try await signedIn(account, renewer: nil)
        let (service, script) = try makeNotesService([
            NotesStubScript.Step(authorization: account.credentials.accessToken, status: 200, body: body, hold: false)
        ])

        let home = try await DefaultNoteTitleRepository(service: service, credentials: sessionRepository)
            .loadHome(for: identity)

        #expect(home.titles.map(\.id) == expectedIDs)
        #expect(home.titles.map(\.title) == expectedTitles)
        #expect(home.titles.map(\.body) == expectedBodies)
        #expect(script.requestReceipts == [NotesStubScript.RequestReceipt(
            method: "GET", path: "/v1/items", query: nil, hasBearerAuthorization: true
        )])
        #expect(script.receiptSteps == [0])
        #expect(script.unmatchedCount == 0)
    }

    @Test func loadsMixedItems() async throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let mock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        let responseItems = try #require(mock["response"] as? [[String: Any]])
        let body = try JSONSerialization.data(withJSONObject: responseItems)
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (sessionRepository, identity) = try await signedIn(account, renewer: nil)
        let (service, script) = try makeNotesService([
            NotesStubScript.Step(authorization: account.credentials.accessToken, status: 200, body: body, hold: false)
        ])

        let home = try await DefaultNoteTitleRepository(service: service, credentials: sessionRepository)
            .loadHome(for: identity)

        #expect(script.requestReceipts == [NotesStubScript.RequestReceipt(
            method: "GET", path: "/v1/items", query: nil, hasBearerAuthorization: true
        )])
        #expect(script.receiptSteps == [0])
        #expect(script.unmatchedCount == 0)
        #expect(home.folders.map(\.id) == ["empty", "root", "nested"])
        #expect(home.folders.map(\.noteCount) == [0, 2, 1])
        #expect(home.titles.map(\.id) == ["note-1", "note-2"])
        #expect(home.titles.map(\.title) == ["Direct", "Nested"])
        #expect(home.titles.map(\.body) == ["Direct body", "Nested body"])
    }

    @Test func countsDeepDescendantsOnceAndTerminatesFolderCycles() async throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let mock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        var items = try #require(mock["response"] as? [[String: Any]])
        let folderTemplate = try #require(items.first { $0["type"] as? String == "folder" })
        let noteTemplate = try #require(items.first { $0["type"] as? String == "note" })
        var deep = folderTemplate
        deep["id"] = "deep"
        deep["parentId"] = "nested"
        deep["name"] = "Deep"
        var deepNote = noteTemplate
        deepNote["id"] = "note-deep"
        deepNote["parentId"] = "deep"
        deepNote["name"] = "Deep note"
        var cycleA = folderTemplate
        cycleA["id"] = "cycle-a"
        cycleA["parentId"] = "cycle-b"
        cycleA["name"] = "Cycle A"
        var cycleB = folderTemplate
        cycleB["id"] = "cycle-b"
        cycleB["parentId"] = "cycle-a"
        cycleB["name"] = "Cycle B"
        var cycleNote = noteTemplate
        cycleNote["id"] = "cycle-note"
        cycleNote["parentId"] = "cycle-a"
        cycleNote["name"] = "Cycle note"
        items.append(contentsOf: [deep, deepNote, cycleA, cycleB, cycleNote])
        let body = try JSONSerialization.data(withJSONObject: items)
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (sessionRepository, identity) = try await signedIn(account, renewer: nil)
        let (service, script) = try makeNotesService([
            NotesStubScript.Step(authorization: account.credentials.accessToken, status: 200, body: body, hold: false)
        ])

        let home = try await DefaultNoteTitleRepository(service: service, credentials: sessionRepository)
            .loadHome(for: identity)

        #expect(Dictionary(uniqueKeysWithValues: home.folders.map { ($0.id, $0.noteCount) }) == [
            "root": 3, "nested": 2, "deep": 1, "cycle-a": 1, "cycle-b": 1, "empty": 0
        ])
        #expect(home.titles.map(\.id) == ["note-1", "note-2", "note-deep", "cycle-note"])
        #expect(script.requestReceipts.count == 1)
        #expect(script.requestReceipts.first?.path == "/v1/items")
        #expect(script.unmatchedCount == 0)
    }

    /// fix-home-folder-filter TC-06 (ARCH; home-tab FR-002 / AC-002): each note keeps its folder ancestors, so a folder
    /// filter lists exactly the notes its count reports.
    @Test func testHomePreviewAssignsNotesToTheirFolderAncestors() async throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let mock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        let responseItems = try #require(mock["response"] as? [[String: Any]])
        let body = try JSONSerialization.data(withJSONObject: responseItems)
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (sessionRepository, identity) = try await signedIn(account, renewer: nil)
        let (service, _) = try makeNotesService([
            NotesStubScript.Step(authorization: account.credentials.accessToken, status: 200, body: body, hold: false)
        ])

        let home = try await DefaultNoteTitleRepository(service: service, credentials: sessionRepository)
            .loadHome(for: identity)

        let folderIDs = Dictionary(uniqueKeysWithValues: home.folders.map { ($0.name, $0.id) })
        let projects = try #require(folderIDs["Projects"])
        let plans = try #require(folderIDs["Plans"])
        let membership = Dictionary(uniqueKeysWithValues: home.titles.map { ($0.title ?? "", $0.folderIds) })
        #expect(membership["Direct"] == Set([projects]))
        #expect(membership["Nested"] == Set([plans, projects]))
        #expect(home.folders.first { $0.id == projects }?.noteCount == 2)
    }

    // intent#SC-003
    @Test func testAuthenticationPreserveRenewalCredentials() async throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let entry = try scenario.caseNamed("unauthorizedRecovered")
        let expected = try #require(entry["expected"] as? [String: Any])
        let original = try accountResult(try #require(entry["session"] as? String), in: grants)

        // Rotated credentials are saved before the replayed request is sent.
        let rotated = TokenRenewalDouble(
            outcome: try renewalOutcome(try #require(entry["renewal"] as? String), in: scenario)
        )
        let store = InMemorySessionStore()
        let (repository, identity) = try await signedIn(original, renewer: rotated, store: store)
        let (service, script) = try makeNotesService(try notesSteps(entry))
        let titles = try await DefaultNoteTitleRepository(service: service, credentials: repository)
            .loadTitles(for: identity)

        #expect(titles.map(\.title) == ["Groceries"])
        #expect(rotated.calls == 1)
        #expect(script.receiptSteps == [0, 1])
        #expect(script.unmatchedCount == 0)
        let saved = try #require(store.savedSession)
        #expect(saved.credentials.accessToken == "fixture-access-renewed-account-one")
        #expect(saved.credentials.refreshToken == expected["persistedRefreshTokenAfterRenewal"] as? String)
        #expect(saved.credentials.idToken == expected["persistedIdTokenAfterRenewal"] as? String)

        // An omitted refresh and ID token keep their earlier values.
        let omitted = TokenRenewalDouble(outcome: try renewalOutcome("omittedOptional", in: scenario))
        let keptStore = InMemorySessionStore()
        let (keptRepository, keptIdentity) = try await signedIn(original, renewer: omitted, store: keptStore)
        let grant = try await keptRepository.accessGrant(for: keptIdentity)
        _ = try await keptRepository.renewAfterRejection(of: grant)

        let kept = try #require(keptStore.savedSession)
        #expect(kept.credentials.accessToken == "fixture-access-renewed-account-one")
        #expect(kept.credentials.refreshToken == original.credentials.refreshToken)
        #expect(kept.credentials.idToken == original.credentials.idToken)
    }

    // intent#SC-003
    @Test func testAuthenticationShareRenewalAcrossConcurrentRequests() async throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let entry = try scenario.caseNamed("concurrentUnauthorizedShareRenewal")
        let expected = try #require(entry["expected"] as? [String: Any])
        let notesRequests = try #require(expected["notesRequests"] as? Int)
        let original = try accountResult(try #require(entry["session"] as? String), in: grants)

        let renewer = TokenRenewalDouble(
            outcome: try renewalOutcome(try #require(entry["renewal"] as? String), in: scenario)
        )
        let (repository, identity) = try await signedIn(original, renewer: renewer)
        let (service, script) = try makeNotesService(try notesSteps(entry))
        let loader = DefaultNoteTitleRepository(service: service, credentials: repository)

        async let first = loader.loadTitles(for: identity)
        async let second = loader.loadTitles(for: identity)
        let (firstTitles, secondTitles) = try await (first, second)

        #expect(firstTitles.map(\.title) == ["Groceries"])
        #expect(secondTitles.map(\.title) == ["Groceries"])
        #expect(renewer.calls == 1)
        #expect(script.receiptSteps.count == notesRequests)
        // Each of the two rejected requests is replayed exactly once with the shared renewed token.
        #expect(Set(script.receiptSteps.compactMap { $0 }) == Set(0..<notesRequests))
        #expect(script.unmatchedCount == 0)
    }

    // intent#SC-003
    @Test func testAuthenticationIgnoreStaleSessionResults() async throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let entry = try scenario.caseNamed("staleAccountChangeDiscardsPendingLoad")
        let change = try #require(entry["change"] as? [String: Any])
        let firstAccount = try accountResult(try #require(entry["session"] as? String), in: grants)
        let secondAccount = try accountResult(try #require(change["signInAs"] as? String), in: grants)

        let store = InMemorySessionStore()
        let repository = DefaultSessionRepository(
            gateway: SequencedBrowserGateway(results: [firstAccount, secondAccount]),
            store: store
        )
        let firstIdentity = try #require(try await repository.signIn()).identity
        let (service, script) = try makeNotesService(try notesSteps(entry))
        let loader = DefaultNoteTitleRepository(service: service, credentials: repository)

        // The first account's load is held at the network while the account is signed out and another one signs in.
        let pending = Task { try await loader.loadTitles(for: firstIdentity) }
        await script.waitUntilHeld()
        try await repository.signOut(firstIdentity)
        let secondIdentity = try #require(try await repository.signIn()).identity
        let secondTitles = try await loader.loadTitles(for: secondIdentity)
        #expect(secondTitles.map(\.title) == ["Second account note"])

        // The earlier result is dropped: it neither applies nor retries under the newer account.
        script.releaseWithheld()
        await #expect(throws: NoteTitleError.sessionChanged) {
            _ = try await pending.value
        }
        #expect(script.receiptSteps == [0, 1])
        #expect(script.unmatchedCount == 0)
        #expect(store.savedSession?.identity == secondIdentity)
        #expect(try await repository.accessGrant(for: secondIdentity).accessToken == "fixture-access-account-six")
    }

    // intent#SC-003
    @Test func testAuthenticationPreserveASessionDuringTemporaryFailure() async throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let entry = try scenario.caseNamed("renewalTemporaryFailure")
        let expected = try #require(entry["expected"] as? [String: Any])
        let original = try accountResult(try #require(entry["session"] as? String), in: grants)

        let renewer = TokenRenewalDouble(
            outcome: try renewalOutcome(try #require(entry["renewal"] as? String), in: scenario)
        )
        let store = InMemorySessionStore()
        let (repository, identity) = try await signedIn(original, renewer: renewer, store: store)
        let (service, script) = try makeNotesService(try notesSteps(entry))
        let loader = DefaultNoteTitleRepository(service: service, credentials: repository)

        await #expect(throws: NoteTitleError.unavailable) {
            _ = try await loader.loadTitles(for: identity)
        }

        // No second attempt in the same operation, and the current credentials stay available for recovery.
        #expect(script.receiptSteps == [0])
        #expect(renewer.calls == 1)
        let grant = try await repository.accessGrant(for: identity)
        #expect(grant.accessToken == "fixture-access-account-one")
        #expect(
            store.savedSession?.credentials.refreshToken == expected["persistedRefreshTokenAfterRenewal"] as? String
        )
    }
}

private struct CloneAuditDisposition {
    let id: Int
    let reason: String
}

private func auditTableCells(_ line: String) -> [String] {
    line.split(separator: "|", omittingEmptySubsequences: false)
        .map { $0.trimmingCharacters(in: .whitespaces) }
}

private func baselineAuditRows(_ lines: [String], platform: String) -> [CloneAuditDisposition] {
    lines.compactMap { line in
        let cells = auditTableCells(line)
        guard cells.count >= 5, cells[1].hasPrefix("\(platform) "),
              let id = Int(cells[1].dropFirst(platform.count + 1)) else { return nil }
        return CloneAuditDisposition(id: id, reason: cells[3])
    }
}

private func freshAuditRows(_ lines: [String], heading: String) -> [CloneAuditDisposition] {
    guard let start = lines.firstIndex(where: { $0.hasPrefix(heading) }) else { return [] }
    return lines.dropFirst(start + 1).prefix(while: { !$0.hasPrefix("### ") }).compactMap { line in
        let cells = auditTableCells(line)
        guard cells.count >= 4, let id = Int(cells[1]) else { return nil }
        return CloneAuditDisposition(id: id, reason: cells[3])
    }
}

extension NotesSessionIntegrationTests {
    // intent#SC-001
    // intent#SC-002
    @Test func testBaselineReportInventoryAndFreshReportAreCoveredByDispositions() throws {
        let commonRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let evidence = commonRoot.appending(path: ".scratch/2026-12-12-jscpd-refactor/evidence")
        try #require(FileManager.default.fileExists(atPath: evidence.path))
        let baselineURL = evidence.appending(path: "baseline-jscpd/ios-jscpd-report.json")
        let freshURL = evidence.appending(path: "final-jscpd/ios-jscpd-report.json")
        let baselineJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: baselineURL))
        let freshJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: freshURL))
        let baseline = try #require(baselineJSON as? [String: Any])
        let fresh = try #require(freshJSON as? [String: Any])
        let baselineClones = try #require(baseline["duplicates"] as? [[String: Any]])
        let freshClones = try #require(fresh["duplicates"] as? [[String: Any]])
        let statistics = try #require(fresh["statistics"] as? [String: Any])
        let total = try #require(statistics["total"] as? [String: Any])
        let freshCount = try #require(total["clones"] as? Int)
        let lines = try String(contentsOf: evidence.appending(path: "clone-dispositions.md"), encoding: .utf8)
            .components(separatedBy: .newlines)
        let baselineRows = baselineAuditRows(lines, platform: "ios")
        let freshRows = freshAuditRows(lines, heading: "### Ios — ")

        #expect(baselineClones.count == 39)
        #expect(freshClones.count == freshCount)
        #expect(Set(baselineRows.map(\.id)) == Set(1...baselineClones.count))
        #expect(baselineRows.count == Set(baselineRows.map(\.id)).count)
        #expect(baselineRows.allSatisfy { $0.reason.hasPrefix("Verified — ") })
        #expect(freshRows.count == freshCount)
        for (index, row) in freshRows.enumerated() {
            #expect(row.id == index + 1)
            #expect(!row.reason.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}
