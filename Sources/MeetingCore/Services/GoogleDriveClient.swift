import Foundation

public actor GoogleDriveClient {
    private static let authEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    private static let tokenEndpoint = URL(string: "https://oauth2.googleapis.com/token")!
    private static let userInfoEndpoint = URL(string: "https://www.googleapis.com/oauth2/v2/userinfo")!
    private static let driveFilesBase = "https://www.googleapis.com/drive/v3/files"
    private static let driveUploadBase = "https://www.googleapis.com/upload/drive/v3/files"

    private let tokenStore: GoogleDriveTokenStoring
    private let session: URLSession
    private var dayFolderCache: [String: String] = [:]

    public init(
        tokenStore: GoogleDriveTokenStoring = GoogleDriveFileTokenStore(),
        session: URLSession = .shared
    ) {
        self.tokenStore = tokenStore
        self.session = session
    }

    public func currentTokens() -> GoogleDriveTokens? {
        tokenStore.load()
    }

    public func disconnect() throws {
        dayFolderCache.removeAll()
        try tokenStore.delete()
    }

    public func signIn(
        clientID: String,
        clientSecret: String,
        useFullScope: Bool,
        openURL: @Sendable @MainActor (URL) -> Bool
    ) async throws -> GoogleDriveTokens {
        let trimmedID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSecret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            throw GoogleDriveError.missingClientCredentials
        }

        let server = GoogleOAuthLoopbackServer()
        _ = try await server.start()

        do {
            let pkce = PKCEPair.generate()
            let state = PKCEPair.randomState()
            let scope = useFullScope
                ? "https://www.googleapis.com/auth/drive https://www.googleapis.com/auth/userinfo.email"
                : "https://www.googleapis.com/auth/drive.file https://www.googleapis.com/auth/userinfo.email"

            var components = URLComponents(string: Self.authEndpoint)!
            components.queryItems = [
                URLQueryItem(name: "client_id", value: trimmedID),
                URLQueryItem(name: "redirect_uri", value: server.redirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: scope),
                URLQueryItem(name: "access_type", value: "offline"),
                URLQueryItem(name: "prompt", value: "consent"),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "code_challenge", value: pkce.codeChallenge),
                URLQueryItem(name: "code_challenge_method", value: "S256")
            ]

            guard let authURL = components.url else {
                server.stop()
                throw GoogleDriveError.invalidResponse
            }

            let launched = await openURL(authURL)
            guard launched else {
                server.stop()
                throw GoogleDriveError.browserLaunchFailed
            }

            let callback = try await server.waitForCallback(timeoutSeconds: 180)
            if let error = callback.error {
                throw GoogleDriveError.authorizationDenied(callback.errorDescription ?? error)
            }
            guard callback.state == state else {
                throw GoogleDriveError.stateMismatch
            }
            guard let code = callback.code, !code.isEmpty else {
                throw GoogleDriveError.invalidResponse
            }

            var tokens = try await exchangeAuthorizationCode(
                code: code,
                redirectURI: server.redirectURI,
                clientID: trimmedID,
                clientSecret: trimmedSecret,
                codeVerifier: pkce.codeVerifier,
                requestedScope: scope
            )
            tokens.connectedEmail = try? await fetchConnectedEmail(accessToken: tokens.accessToken)
            try tokenStore.save(tokens)
            dayFolderCache.removeAll()
            return tokens
        } catch {
            server.stop()
            throw error
        }
    }

    public func validAccessToken(clientID: String, clientSecret: String) async throws -> String {
        guard var tokens = tokenStore.load() else {
            throw GoogleDriveError.notConnected
        }
        if !tokens.isExpiredOrExpiringSoon {
            return tokens.accessToken
        }

        let trimmedID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSecret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            throw GoogleDriveError.missingClientCredentials
        }
        guard !tokens.refreshToken.isEmpty else {
            throw GoogleDriveError.missingRefreshToken
        }

        tokens = try await refreshAccessToken(
            existing: tokens,
            clientID: trimmedID,
            clientSecret: trimmedSecret
        )
        try tokenStore.save(tokens)
        return tokens.accessToken
    }

    public func syncFiles(
        clientID: String,
        clientSecret: String,
        rootFolderName: String,
        rootFolderIDInput: String,
        meetingDate: Date,
        files: [GoogleDriveSyncFilePayload]
    ) async throws -> GoogleDriveSyncResult {
        let accessToken = try await validAccessToken(clientID: clientID, clientSecret: clientSecret)
        let cleanRootName = rootFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Summary"
            : rootFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let explicitRootID = GoogleDriveFileNaming.extractFolderID(from: rootFolderIDInput)
        let dayName = GoogleDriveFileNaming.dailyFolderName(for: meetingDate)

        let dayFolderID = try await ensureDailyFolder(
            rootFolderName: cleanRootName,
            explicitRootFolderID: explicitRootID,
            dayFolderName: dayName,
            accessToken: accessToken
        )

        var uploadedNames: [String] = []
        uploadedNames.reserveCapacity(files.count)

        do {
            for file in files {
                try await upsertFile(
                    payload: file,
                    folderID: dayFolderID,
                    accessToken: accessToken
                )
                uploadedNames.append(file.fileName)
            }
        } catch let GoogleDriveError.apiError(statusCode, _) where statusCode == 404 {
            // Folder cache may be stale if deleted in Drive UI; invalidate and retry once
            let cacheKey = "\(explicitRootID ?? cleanRootName)::\(dayName)"
            dayFolderCache.removeValue(forKey: cacheKey)
            let freshDayFolderID = try await ensureDailyFolder(
                rootFolderName: cleanRootName,
                explicitRootFolderID: explicitRootID,
                dayFolderName: dayName,
                accessToken: accessToken
            )
            uploadedNames.removeAll()
            for file in files {
                try await upsertFile(
                    payload: file,
                    folderID: freshDayFolderID,
                    accessToken: accessToken
                )
                uploadedNames.append(file.fileName)
            }
            let url = URL(string: "https://drive.google.com/drive/folders/\(freshDayFolderID)")!
            return GoogleDriveSyncResult(
                dayFolderID: freshDayFolderID,
                dayFolderName: dayName,
                rootFolderName: cleanRootName,
                dayFolderURL: url,
                uploadedFileNames: uploadedNames
            )
        }

        let url = URL(string: "https://drive.google.com/drive/folders/\(dayFolderID)")!
        return GoogleDriveSyncResult(
            dayFolderID: dayFolderID,
            dayFolderName: dayName,
            rootFolderName: cleanRootName,
            dayFolderURL: url,
            uploadedFileNames: uploadedNames
        )
    }

    // MARK: - Private OAuth & Drive API Helpers

    private struct TokenEndpointResponse: Decodable {
        let access_token: String
        let expires_in: Double?
        let refresh_token: String?
        let scope: String?
    }

    private struct UserInfoResponse: Decodable {
        let email: String?
    }

    private struct DriveFileListResponse: Decodable {
        struct Item: Decodable {
            let id: String
            let name: String
        }
        let files: [Item]
    }

    private struct DriveFileIDResponse: Decodable {
        let id: String
    }

    private func exchangeAuthorizationCode(
        code: String,
        redirectURI: String,
        clientID: String,
        clientSecret: String,
        codeVerifier: String,
        requestedScope: String
    ) async throws -> GoogleDriveTokens {
        var params: [(String, String)] = [
            ("code", code),
            ("client_id", clientID),
            ("redirect_uri", redirectURI),
            ("grant_type", "authorization_code"),
            ("code_verifier", codeVerifier)
        ]
        if !clientSecret.isEmpty {
            params.append(("client_secret", clientSecret))
        }

        let decoded: TokenEndpointResponse = try await postForm(url: Self.tokenEndpoint, params: params)
        return GoogleDriveTokens(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token ?? "",
            expiresAt: Date().addingTimeInterval(decoded.expires_in ?? 3600),
            connectedEmail: nil,
            grantedScope: decoded.scope ?? requestedScope
        )
    }

    private func refreshAccessToken(
        existing: GoogleDriveTokens,
        clientID: String,
        clientSecret: String
    ) async throws -> GoogleDriveTokens {
        var params: [(String, String)] = [
            ("client_id", clientID),
            ("refresh_token", existing.refreshToken),
            ("grant_type", "refresh_token")
        ]
        if !clientSecret.isEmpty {
            params.append(("client_secret", clientSecret))
        }

        let decoded: TokenEndpointResponse = try await postForm(url: Self.tokenEndpoint, params: params)
        return GoogleDriveTokens(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token ?? existing.refreshToken,
            expiresAt: Date().addingTimeInterval(decoded.expires_in ?? 3600),
            connectedEmail: existing.connectedEmail,
            grantedScope: decoded.scope ?? existing.grantedScope
        )
    }

    private func fetchConnectedEmail(accessToken: String) async throws -> String? {
        var request = URLRequest(url: Self.userInfoEndpoint)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        return try JSONDecoder().decode(UserInfoResponse.self, from: data).email
    }

    private func ensureDailyFolder(
        rootFolderName: String,
        explicitRootFolderID: String?,
        dayFolderName: String,
        accessToken: String
    ) async throws -> String {
        let cacheKey = "\(explicitRootFolderID ?? rootFolderName)::\(dayFolderName)"
        if let cached = dayFolderCache[cacheKey] {
            return cached
        }

        let rootFolderID: String
        if let explicitRootFolderID {
            rootFolderID = explicitRootFolderID
        } else {
            rootFolderID = try await findOrCreateFolder(
                name: rootFolderName,
                parentID: "root",
                accessToken: accessToken
            )
        }

        let dayFolderID = try await findOrCreateFolder(
            name: dayFolderName,
            parentID: rootFolderID,
            accessToken: accessToken
        )
        dayFolderCache[cacheKey] = dayFolderID
        return dayFolderID
    }

    private func findOrCreateFolder(
        name: String,
        parentID: String,
        accessToken: String
    ) async throws -> String {
        if let existingID = try await findItemID(
            name: name,
            parentID: parentID,
            mimeType: "application/vnd.google-apps.folder",
            accessToken: accessToken
        ) {
            return existingID
        }

        let payload: [String: Any] = [
            "name": name,
            "mimeType": "application/vnd.google-apps.folder",
            "parents": [parentID]
        ]
        var request = URLRequest(url: URL(string: "\(Self.driveFilesBase)?fields=id")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data = try await executeAPIRequest(request)
        return try JSONDecoder().decode(DriveFileIDResponse.self, from: data).id
    }

    private func findItemID(
        name: String,
        parentID: String,
        mimeType: String?,
        accessToken: String
    ) async throws -> String? {
        let escapedName = GoogleDriveFileNaming.escapeDriveQueryLiteral(name)
        let escapedParent = GoogleDriveFileNaming.escapeDriveQueryLiteral(parentID)
        var query = "name = '\(escapedName)' and '\(escapedParent)' in parents and trashed = false"
        if let mimeType {
            query += " and mimeType = '\(mimeType)'"
        } else {
            query += " and mimeType != 'application/vnd.google-apps.folder'"
        }

        var components = URLComponents(string: Self.driveFilesBase)!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "fields", value: "files(id,name)"),
            URLQueryItem(name: "pageSize", value: "1"),
            URLQueryItem(name: "spaces", value: "drive")
        ]

        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let data = try await executeAPIRequest(request)
        let list = try JSONDecoder().decode(DriveFileListResponse.self, from: data)
        return list.files.first?.id
    }

    private func upsertFile(
        payload: GoogleDriveSyncFilePayload,
        folderID: String,
        accessToken: String
    ) async throws {
        if let existingID = try await findItemID(
            name: payload.fileName,
            parentID: folderID,
            mimeType: nil,
            accessToken: accessToken
        ) {
            var request = URLRequest(url: URL(string: "\(Self.driveUploadBase)/\(existingID)?uploadType=media")!)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue(payload.mimeType, forHTTPHeaderField: "Content-Type")
            request.httpBody = payload.data
            _ = try await executeAPIRequest(request)
            return
        }

        let boundary = "mlt_drive_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        let metadata: [String: Any] = [
            "name": payload.fileName,
            "parents": [folderID]
        ]
        let metadataJSON = try JSONSerialization.data(withJSONObject: metadata)
        let body = GoogleDriveFileNaming.buildMultipartUploadBody(
            metadataJSON: metadataJSON,
            mimeType: payload.mimeType,
            fileData: payload.data,
            boundary: boundary
        )

        var request = URLRequest(url: URL(string: "\(Self.driveUploadBase)?uploadType=multipart&fields=id")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        _ = try await executeAPIRequest(request)
    }

    private func postForm<T: Decodable>(url: URL, params: [(String, String)]) async throws -> T {
        var components = URLComponents()
        components.queryItems = params.map { URLQueryItem(name: $0.0, value: $0.1) }
        let formString = components.percentEncodedQuery ?? ""

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(formString.utf8)

        let data = try await executeAPIRequest(request)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func executeAPIRequest(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GoogleDriveError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            let concise = Self.extractErrorMessage(from: bodyText, statusCode: http.statusCode)
            throw GoogleDriveError.apiError(statusCode: http.statusCode, message: concise)
        }
        return data
    }

    private static func extractErrorMessage(from rawBody: String, statusCode: Int) -> String {
        if let data = rawBody.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errorDesc = obj["error_description"] as? String, !errorDesc.isEmpty {
                return errorDesc
            }
            if let errDict = obj["error"] as? [String: Any],
               let msg = errDict["message"] as? String, !msg.isEmpty {
                return msg
            }
            if let errStr = obj["error"] as? String, !errStr.isEmpty {
                return errStr
            }
        }
        let trimmed = rawBody.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "HTTP \(statusCode)" : String(trimmed.prefix(220))
    }
}
