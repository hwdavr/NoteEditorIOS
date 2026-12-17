extension SessionCredentialProviding {
    /// One authorized call: a rejected token is renewed and the call replayed at most once. `nil` means rejected.
    /// An answer from a session that ended or changed while the request ran is discarded.
    func authorized<Result>(
        for identity: SessionIdentity,
        _ call: (String) async throws -> Result?
    ) async throws -> Result {
        var grant = try await protectedGrant { try await accessGrant(for: identity) }
        var replayed = false
        while true {
            let answer: Result?
            do {
                answer = try await call(grant.accessToken)
            } catch {
                throw NoteTitleError.unavailable
            }
            if let answer {
                _ = try await protectedGrant { try await accessGrant(for: identity) }
                return answer
            }
            if replayed {
                await invalidate(grant)
                throw NoteTitleError.sessionEnded
            }
            replayed = true
            grant = try await protectedGrant { try await renewAfterRejection(of: grant) }
        }
    }
}
