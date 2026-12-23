import Foundation

/// A club as the server describes it.
struct Club: Codable, Hashable {
    let id: String
    let name: String
    /// The edition everyone in the club is reading: `plugin:path`, the
    /// same ref stamped into the EPUBs this pipeline builds. It is what
    /// makes a comment on a passage mean the same thing to two people.
    let sourceRef: String
}

struct ClubMember: Codable, Hashable, Identifiable {
    /// The server's own id for this membership, which is what removing
    /// somebody is addressed to.
    ///
    /// Optional because a club host running an older build does not
    /// send one. The roster still reads correctly without it; what is
    /// missing is the ability to remove anyone, and the screen offers
    /// that only when there is an id to offer it for. Decoding the
    /// whole roster would otherwise fail against a friend's server
    /// that is a version behind, which is a worse outcome than a
    /// missing button.
    let memberID: String?
    let displayName: String
    let role: String
    let joinedAt: Double
    /// Whether this row is the person asking. Two members may well
    /// pick the same display name, so this is not a comparison the app
    /// can make for itself.
    let isYou: Bool
    /// Their colour, an index into `Identity.all`. Nil from a server
    /// without colours, or for someone who never picked one.
    var color: Int?
    /// Their photo's id on the group's server.
    var photo: String?

    var id: String { memberID ?? "\(displayName)-\(joinedAt)" }
    var isOwner: Bool { role == "owner" }

    private enum CodingKeys: String, CodingKey {
        case memberID = "id"
        case displayName, role, joinedAt, isYou, color, photo
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        memberID = try container.decodeIfPresent(String.self, forKey: .memberID)
        displayName = try container.decode(String.self, forKey: .displayName)
        role = try container.decode(String.self, forKey: .role)
        joinedAt = try container.decode(Double.self, forKey: .joinedAt)
        isYou = try container.decodeIfPresent(Bool.self, forKey: .isYou) ?? false
        color = try container.decodeIfPresent(Int.self, forKey: .color)
        photo = try container.decodeIfPresent(String.self, forKey: .photo)
    }
}

struct ClubRoster: Codable {
    let club: Club
    let members: [ClubMember]
}

private struct JoinResponse: Codable {
    let token: String
    let club: Club
}

private struct ServerError: Codable {
    let error: String
}

enum ClubError: LocalizedError {
    case badURL
    case server(String)
    case offline(String)
    /// The server no longer knows this member's token: the group was
    /// disbanded, the host removed them, or they left on another device.
    case gone

    var errorDescription: String? {
        switch self {
        case .badURL: "Check the server address and try again."
        case let .server(message): message
        case let .offline(message): message
        case .gone: "You’re no longer in this group. The host may have removed you or closed it."
        }
    }
}

/// Talks to one club host.
///
/// Every club lives on somebody's own server — there is no service in
/// the middle — so this is pointed at a host and a token rather than at
/// an account. A member who is in two clubs on two different machines
/// has two of these and nothing links them.
struct ClubClient {
    let host: URL

    func request(
        _ method: String,
        _ path: String,
        token: String? = nil,
        basic: (user: String, password: String)? = nil,
        authorization: String? = nil,
        body: [String: Any]? = nil
    ) async throws -> Data {
        guard let url = URL(string: path, relativeTo: host) else { throw ClubError.badURL }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "content-type")

        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
        } else if let basic {
            let raw = "\(basic.user):\(basic.password)"
            let encoded = Data(raw.utf8).base64EncodedString()
            request.setValue("Basic \(encoded)", forHTTPHeaderField: "authorization")
        } else if let authorization {
            request.setValue(authorization, forHTTPHeaderField: "authorization")
        }
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.app.data(for: request)
        } catch {
            // A club host is a machine in someone's house. It being off
            // is ordinary, and should read as such rather than as a
            // failure of the app.
            throw ClubError.offline("Can’t reach this group right now. The host’s server may be off. Try again later.")
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            if status == 401, token != nil { throw ClubError.gone }
            let message = (try? JSONDecoder().decode(ServerError.self, from: data))?.error
            throw ClubError.server(message ?? "That didn’t work. Try again in a minute. (Error \(status))")
        }
        return data
    }

    /// A code in the form its server issued it. The boxes keep letters
    /// and numbers only, which suits a six-letter code. Twelve letters
    /// are a code from a server older than six-letter ones: it issued
    /// them as XXXX-XXXX-XXXX and knows them only that way, so without
    /// the dashes its own code is "no such invite". A newer server takes
    /// either form.
    static func issued(_ code: String) -> String {
        let bare = code.uppercased().filter { $0.isLetter || $0.isNumber }
        guard bare.count == 12 else { return bare }
        let letters = Array(bare)
        return [letters[0..<4], letters[4..<8], letters[8..<12]].map { String($0) }.joined(separator: "-")
    }

    /// Joins with an invite code, under a name and colour chosen for
    /// this club. A server from before colours ignores the colour.
    func join(code: String, displayName: String, color: Int? = nil) async throws -> (token: String, club: Club) {
        var body: [String: Any] = ["code": Self.issued(code), "displayName": displayName]
        if let color { body["color"] = color }
        let data = try await request("POST", "club/join", body: body)
        let decoded = try JSONDecoder().decode(JoinResponse.self, from: data)
        return (decoded.token, decoded.club)
    }

    /// Leaves for real: the server drops the membership and the token
    /// stops working. Removing it only on the Mac left the member on
    /// the roster, and rejoining added a second row beside the first.
    func leave(clubID: String, token: String) async throws {
        _ = try await request("DELETE", "club/clubs/\(clubID)/membership", token: token)
    }

    func roster(clubID: String, token: String) async throws -> ClubRoster {
        let data = try await request("GET", "club/clubs/\(clubID)", token: token)
        return try JSONDecoder().decode(ClubRoster.self, from: data)
    }

    /// Removes somebody from the club. Owners only.
    ///
    /// Not the same call as leaving, and deliberately so: leaving is a
    /// member acting on themselves, and this is the owner acting on
    /// someone else. The membership and its token go. A server with
    /// `leaversForgotten` takes their comments, likes and uploads too,
    /// and one with `removalRetiresInvites` retires every invite code,
    /// so the one they joined with cannot bring them back; an older
    /// server keeps both.
    func removeMember(clubID: String, memberID: String, token: String) async throws {
        _ = try await request(
            "DELETE", "club/clubs/\(clubID)/members/\(memberID)",
            token: token
        )
    }

    // MARK: Passages

    /// Every thread in the book, in one request.
    ///
    /// Deliberately not per chapter. Asking each time a chapter opens
    /// would tell the host which chapter you are on and when, which is
    /// a reading diary kept on someone else's machine; asking once on
    /// open tells them only that you opened the book.
    func threads(clubID: String, token: String, bookID: String? = nil) async throws -> [ClubThread] {
        struct Response: Codable { let threads: [ClubThread] }
        let query = bookID.map { "?book=\($0)" } ?? ""
        let data = try await request("GET", "club/clubs/\(clubID)/threads\(query)", token: token)
        return try JSONDecoder().decode(Response.self, from: data).threads
    }

    func createThread(
        clubID: String,
        token: String,
        anchor: PassageAnchor,
        body: String,
        attachments: [CommentAttachment] = [],
        bookID: String? = nil
    ) async throws -> ClubThread {
        struct Response: Codable { let thread: ClubThread }
        let anchorJSON = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(anchor)
        )
        var payload: [String: Any] = ["anchor": anchorJSON, "body": body]
        if !attachments.isEmpty { payload["attachments"] = attachments.map(\.payload) }
        if let bookID { payload["bookId"] = bookID }
        let data = try await request(
            "POST", "club/clubs/\(clubID)/threads",
            token: token,
            body: payload
        )
        return try JSONDecoder().decode(Response.self, from: data).thread
    }

    /// Adds a comment to a passage's thread: to the passage itself, or,
    /// with `replyTo`, in answer to one comment on it. A server without
    /// replies ignores `replyTo` and keeps it as a comment on the passage.
    func reply(
        threadID: String,
        token: String,
        body: String,
        attachments: [CommentAttachment] = [],
        replyTo: String? = nil
    ) async throws -> ClubThread {
        struct Response: Codable { let thread: ClubThread }
        var payload: [String: Any] = ["body": body]
        if !attachments.isEmpty { payload["attachments"] = attachments.map(\.payload) }
        if let replyTo { payload["replyTo"] = replyTo }
        let data = try await request(
            "POST", "club/threads/\(threadID)/comments",
            token: token,
            body: payload
        )
        return try JSONDecoder().decode(Response.self, from: data).thread
    }

    /// Likes a comment, or takes the like back, and returns the count
    /// as the server now has it.
    func like(commentID: String, token: String, on: Bool) async throws -> (likes: Int, liked: Bool) {
        struct Response: Codable { let likes: Int; let liked: Bool }
        let data = try await request(on ? "PUT" : "DELETE", "club/comments/\(commentID)/like", token: token)
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        return (decoded.likes, decoded.liked)
    }

    /// Sends a photo or a video on its own, before the comment it goes
    /// on, and returns it ready to attach.
    ///
    /// The body is the file itself, not JSON: the server works out what
    /// it is from its first bytes. The size is sent so a comment can
    /// hold its shape before the picture arrives.
    func upload(
        _ file: Data,
        clubID: String,
        token: String,
        width: Int?,
        height: Int?,
        duration: Double?
    ) async throws -> CommentAttachment {
        struct Response: Codable { let media: CommentAttachment }
        var components = URLComponents()
        components.path = "club/clubs/\(clubID)/media"
        var items: [URLQueryItem] = []
        if let width { items.append(URLQueryItem(name: "width", value: String(width))) }
        if let height { items.append(URLQueryItem(name: "height", value: String(height))) }
        if let duration { items.append(URLQueryItem(name: "duration", value: String(format: "%.2f", duration))) }
        components.queryItems = items.isEmpty ? nil : items
        guard let path = components.string, let url = URL(string: path, relativeTo: host) else { throw ClubError.badURL }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
        request.setValue("application/octet-stream", forHTTPHeaderField: "content-type")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.app.upload(for: request, from: file)
        } catch {
            throw ClubError.offline("Can’t reach this group right now. The host’s server may be off. Try again later.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            if status == 401 { throw ClubError.gone }
            let message = (try? JSONDecoder().decode(ServerError.self, from: data))?.error
            throw ClubError.server(message ?? "That didn’t work. Try again in a minute. (Error \(status))")
        }
        return try JSONDecoder().decode(Response.self, from: data).media
    }

    /// One GIF from a search: its id, and its shape for laying out the
    /// grid before the pictures arrive.
    struct GIF: Codable, Hashable, Identifiable {
        let id: String
        let title: String
        let width: Int
        let height: Int

        var attachment: CommentAttachment {
            CommentAttachment(kind: "gif", id: id, width: width, height: height, url: "gifs/\(id)")
        }
    }

    /// GIFs for a search, or trending ones for an empty one, through the
    /// group's server. Nil when the server has GIFs turned off (no
    /// Giphy key) or is too old to have them; the app then leaves the
    /// GIF button out.
    func gifs(clubID: String, token: String, query: String, offset: Int = 0) async throws -> (gifs: [GIF], next: Int?)? {
        struct Response: Codable { let gifs: [GIF]; let next: Int? }
        var components = URLComponents()
        components.path = "club/clubs/\(clubID)/gifs"
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        guard let path = components.string else { throw ClubError.badURL }
        do {
            let data = try await request("GET", path, token: token)
            let decoded = try JSONDecoder().decode(Response.self, from: data)
            return (decoded.gifs, decoded.next)
        } catch let ClubError.server(message) where message == "no such endpoint" || message.hasPrefix("GIFs are off") {
            return nil
        }
    }

    /// Where an attachment's file is, on this server.
    func url(for attachment: CommentAttachment) -> URL? {
        let path = attachment.url ?? (attachment.isGIF ? "gifs/\(attachment.id)" : "media/\(attachment.id)")
        return URL(string: "club/\(path)", relativeTo: host)
    }

    /// Rewrites one of your own comments, and hands back the thread as
    /// it now stands.
    func editComment(commentID: String, token: String, body: String) async throws -> ClubThread {
        struct Response: Codable { let thread: ClubThread }
        let data = try await request(
            "PATCH", "club/comments/\(commentID)",
            token: token,
            body: ["body": body]
        )
        return try JSONDecoder().decode(Response.self, from: data).thread
    }

    /// Deletes one of your own comments.
    ///
    /// Returns nothing, because the thread may not have survived it: a
    /// thread is a passage plus what was said about it, so deleting the
    /// last comment takes the thread with it. The caller reloads rather
    /// than patching a thread that might be gone.
    func deleteComment(commentID: String, token: String) async throws {
        _ = try await request("DELETE", "club/comments/\(commentID)", token: token)
    }

    /// Creates a club. Only the person who runs the host can do this,
    /// with the same credential that fronts their catalog.
    func createClub(
        name: String,
        sourceRef: String?,
        displayName: String,
        color: Int? = nil,
        memberColor: Int? = nil,
        book: (title: String, author: String?)? = nil,
        authorization: String?
    ) async throws -> (token: String, club: Club) {
        var body: [String: Any] = ["name": name, "displayName": displayName]
        if let sourceRef { body["sourceRef"] = sourceRef }
        // The group's colour, and the host's own in it.
        if let color { body["color"] = color }
        if let memberColor { body["memberColor"] = memberColor }
        if let book {
            body["title"] = book.title
            body["author"] = book.author ?? ""
        }
        let data = try await request(
            "POST", "club/clubs",
            authorization: authorization,
            body: body
        )
        let decoded = try JSONDecoder().decode(JoinResponse.self, from: data)
        return (decoded.token, decoded.club)
    }

    /// Mints an invite. Owners only. Good for a week and for as many
    /// people as the server allows (fifty): the Final's invite screen
    /// says "Send this code to the people you want in", with no count.
    /// `replace` retires every earlier code, which is the settings
    /// screen's "New code": a code that went somewhere it should not
    /// can be taken back.
    func invite(clubID: String, token: String, uses: Int = 50, replace: Bool = false) async throws -> GroupInvite {
        let data = try await request(
            "POST", "club/clubs/\(clubID)/invites",
            token: token,
            body: ["uses": uses, "replace": replace]
        )
        return try JSONDecoder().decode(GroupInvite.self, from: data)
    }

    /// The group a code is for, without using it: its name, colour,
    /// host and size, for the join screen. Nil from a server that
    /// cannot say, which the join screen then does without.
    func preview(code: String) async throws -> InvitePreview? {
        do {
            let data = try await request("POST", "club/join/preview", body: ["code": Self.issued(code)])
            return try JSONDecoder().decode(InvitePreview.self, from: data)
        } catch let ClubError.server(message) where message == "no such endpoint" {
            return nil
        }
    }

    /// Whether this server keeps photos, asked before there is a group
    /// on it to say. A server older than photos says no more than "ok".
    func keepsPhotos() async -> Bool {
        struct Health: Decodable { var photos: Bool? }
        guard let data = try? await request("GET", "club/healthz") else { return false }
        return (try? JSONDecoder().decode(Health.self, from: data))?.photos == true
    }

    // MARK: Activity

    /// What happened in a group that is about you, newest first: replies
    /// to your comments, comments in your books up to where you are,
    /// people joining and books suggested. Only what came after `since`
    /// (milliseconds), when given. Nil from a server too old to say,
    /// which the Activity screen then names rather than calling quiet.
    func activity(clubID: String, token: String, since: Double? = nil) async throws -> [ActivityEvent]? {
        struct Response: Decodable { let events: [ActivityEvent] }
        var path = "club/clubs/\(clubID)/activity"
        if let since { path += "?since=\(Int(since))" }
        do {
            let data = try await request("GET", path, token: token)
            return try JSONDecoder().decode(Response.self, from: data).events
        } catch let ClubError.server(message) where message == "no such endpoint" {
            return nil
        }
    }

    // MARK: Telling the host

    /// Tells the host about a member, and why. Nothing else happens:
    /// the host reads it under Members and decides.
    func report(clubID: String, token: String, memberID: String, commentID: String? = nil, note: String) async throws {
        var body: [String: Any] = ["memberId": memberID, "note": note]
        if let commentID { body["commentId"] = commentID }
        _ = try await request("POST", "club/clubs/\(clubID)/reports", token: token, body: body)
    }

    /// Host only: what members have reported, newest first.
    func reports(clubID: String, token: String) async throws -> [GroupReport] {
        struct Response: Codable { let reports: [GroupReport] }
        let data = try await request("GET", "club/clubs/\(clubID)/reports", token: token)
        return try JSONDecoder().decode(Response.self, from: data).reports
    }

    /// Host only: done with a report.
    func dismissReport(_ reportID: String, token: String) async throws {
        _ = try await request("DELETE", "club/reports/\(reportID)", token: token)
    }

    // MARK: Reviews

    /// Your review of a group book: the stars, which the group always
    /// sees, and words, which it sees only when `shareWords` is on.
    /// When everyone reading the book has reviewed it, it moves to
    /// Finished together.
    @discardableResult
    func review(bookID: String, token: String, rating: Double, text: String, shareWords: Bool) async throws -> GroupBook {
        struct Response: Codable { let book: GroupBook }
        let data = try await request(
            "PUT", "club/books/\(bookID)/review",
            token: token,
            body: ["rating": rating, "text": text, "shareWords": shareWords]
        )
        return try JSONDecoder().decode(Response.self, from: data).book
    }

    /// Takes your review back. The book stays where it is.
    func deleteReview(bookID: String, token: String) async throws {
        _ = try await request("DELETE", "club/books/\(bookID)/review", token: token)
    }

    // MARK: Groups with many books

    /// Everything the group screen draws. An older server answers with
    /// only the club and its members, which decodes with no books.
    func group(clubID: String, token: String) async throws -> GroupState {
        let data = try await request("GET", "club/clubs/\(clubID)", token: token)
        return try JSONDecoder().decode(GroupState.self, from: data)
    }

    /// Host only. Any field left nil is left alone.
    func updateGroup(
        clubID: String, token: String,
        name: String? = nil, booksAtOnce: Int? = nil, suggestDays: Int? = nil,
        showSuggester: Bool? = nil, color: Int? = nil
    ) async throws -> GroupState {
        var body: [String: Any] = [:]
        if let name { body["name"] = name }
        if let booksAtOnce { body["booksAtOnce"] = booksAtOnce }
        if let suggestDays { body["suggestDays"] = suggestDays }
        if let showSuggester { body["showSuggester"] = showSuggester }
        if let color { body["color"] = color }
        let data = try await request("PATCH", "club/clubs/\(clubID)", token: token, body: body)
        return try JSONDecoder().decode(GroupState.self, from: data)
    }

    func disband(clubID: String, token: String) async throws {
        _ = try await request("DELETE", "club/clubs/\(clubID)", token: token)
    }

    /// Your own name or read-along setting in this group.
    /// `color` is your colour in this group, an index into
    /// `Identity.all`. A server from before colours ignores it.
    func updateMe(clubID: String, token: String, displayName: String? = nil, autoJoin: Bool? = nil, color: Int? = nil) async throws -> GroupState {
        var body: [String: Any] = [:]
        if let displayName { body["displayName"] = displayName }
        if let autoJoin { body["autoJoin"] = autoJoin }
        if let color { body["color"] = color }
        let data = try await request("PATCH", "club/clubs/\(clubID)/membership", token: token, body: body)
        return try JSONDecoder().decode(GroupState.self, from: data)
    }

    /// Your photo in this group: an upload's id, or nil to take it off.
    func setYourPhoto(_ id: String?, clubID: String, token: String) async throws -> GroupState {
        let data = try await request("PATCH", "club/clubs/\(clubID)/membership", token: token, body: ["photo": id ?? NSNull()])
        return try JSONDecoder().decode(GroupState.self, from: data)
    }

    /// The group's photo. Host only.
    func setGroupPhoto(_ id: String?, clubID: String, token: String) async throws -> GroupState {
        let data = try await request("PATCH", "club/clubs/\(clubID)", token: token, body: ["photo": id ?? NSNull()])
        return try JSONDecoder().decode(GroupState.self, from: data)
    }

    func suggest(clubID: String, token: String, work: Work) async throws -> GroupBook {
        struct Response: Codable { let book: GroupBook }
        guard let ref = work.sourceRef else { throw ClubError.server("This book can’t be shared with a group.") }
        var body: [String: Any] = ["sourceRef": ref, "title": work.seriesTitle ?? work.title, "author": work.author ?? ""]
        if let cover = work.coverURL, !cover.isFileURL { body["coverURL"] = cover.absoluteString }
        let data = try await request("POST", "club/clubs/\(clubID)/books", token: token, body: body)
        return try JSONDecoder().decode(Response.self, from: data).book
    }

    func joinBook(_ bookID: String, token: String) async throws {
        _ = try await request("POST", "club/books/\(bookID)/readers", token: token)
    }

    func leaveBook(_ bookID: String, token: String) async throws {
        _ = try await request("DELETE", "club/books/\(bookID)/readers", token: token)
    }

    /// You have read this book's comments up to `upTo`, the newest one
    /// you were shown (milliseconds, as the server sent it). Hands back
    /// how many are still unread: any that arrived since.
    @discardableResult
    func markSeen(bookID: String, upTo: Double, token: String) async throws -> Int {
        struct Response: Codable { let unread: Int }
        let data = try await request("PUT", "club/books/\(bookID)/seen", token: token, body: ["upTo": upTo])
        return try JSONDecoder().decode(Response.self, from: data).unread
    }

    /// How far through you are; for a manga, also the chapter you are on
    /// and how far into it. A server older than that ignores the chapter
    /// and keeps every manga comment out of Activity until you finish.
    func setProgress(_ progress: Double, chapter: (chapter: Double, progress: Double)? = nil, bookID: String, token: String) async throws {
        var body: [String: Any] = ["progress": progress]
        if let chapter {
            body["chapter"] = chapter.chapter
            body["chapterProgress"] = chapter.progress
        }
        _ = try await request("PUT", "club/books/\(bookID)/progress", token: token, body: body)
    }

    /// Your stars, for the rest of the group. Nil takes them back.
    func setRating(_ rating: Double?, bookID: String, token: String) async throws {
        _ = try await request("PUT", "club/books/\(bookID)/rating", token: token, body: ["rating": rating ?? NSNull()])
    }

    /// Host only: finished moves it to Finished together; false puts it back.
    func setFinished(_ finished: Bool, bookID: String, token: String) async throws {
        _ = try await request("PATCH", "club/books/\(bookID)", token: token, body: ["status": finished ? "finished" : "open"])
    }

    func removeBook(_ bookID: String, token: String) async throws {
        _ = try await request("DELETE", "club/books/\(bookID)", token: token)
    }
}

// MARK: - Group state

struct GroupState: Codable {
    struct Settings: Codable, Hashable {
        let id: String
        let name: String
        let sourceRef: String
        var color: Int?
        var photo: String?
        var booksAtOnce: Int?
        var suggestDays: Int?
        var showSuggester: Bool?
    }

    struct You: Codable, Hashable {
        let id: String
        let displayName: String
        let role: String
        let renamesLeft: Int
        let autoJoin: Bool
        /// Your colour here. Nil from a server without colours, or
        /// before you picked one.
        var color: Int?
        /// Your photo here, which no other group is told of.
        var photo: String?
    }

    /// What the group's server can do. Nil from a server older than
    /// every feature named here; the app leaves those out.
    struct Features: Codable, Hashable {
        var colors: Bool?
        var replies: Bool?
        var likes: Bool?
        var media: Bool?
        var gifs: Bool?
        var reviews: Bool?
        var reports: Bool?
        /// Leaving or being removed takes the member's comments with
        /// them. Without it, their comments stay as from someone who
        /// left, and the dialogs say so.
        var leaversForgotten: Bool?
        /// Removing a member retires every invite code the group has.
        /// Without it, the code they joined with still lets them in.
        var removalRetiresInvites: Bool?
        var invitePreview: Bool?
        /// GET /clubs/:id/activity, for the Activity screen.
        var activity: Bool?
        /// A photo for each member and for the group.
        var photos: Bool?
        var maxUploadMB: Double?
        var maxVideoSeconds: Double?
    }

    let club: Settings
    let you: You?
    let members: [ClubMember]
    let books: [GroupBook]?
    let finished: [GroupBook]?
    var features: Features?
    /// Reports waiting for the host. Zero for everyone else.
    var reports: Int?

    var isHost: Bool { you?.role == "owner" }
    var forgetsLeavers: Bool { features?.leaversForgotten == true }
    var retiresInvites: Bool { features?.removalRetiresInvites == true }
}

/// One thing that happened in a group, as its Activity lists it.
struct ActivityEvent: Decodable, Hashable, Identifiable {
    enum Kind: String, Decodable {
        /// Someone answered one of your comments.
        case reply
        /// Someone commented in a book you are reading, where you have
        /// already been.
        case comment
        /// Someone joined after you.
        case joined
        /// Someone suggested a book.
        case proposed
        /// Something a newer server lists that this app does not know.
        case other

        init(from decoder: Decoder) throws {
            self = Kind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
        }
    }

    struct Person: Decodable, Hashable {
        let id: String
        let displayName: String
        let color: Int?
        var photo: String?

        var colorIndex: Int { color ?? Identity.fallback(for: displayName) }
    }

    /// Unique within its group, not across groups.
    let id: String
    let kind: Kind
    /// Milliseconds, as everything from the server.
    let at: Double
    /// Nil for a suggestion the group keeps anonymous.
    let member: Person?
    var text: String?
    var hasMedia: Bool?
    var bookId: String?
    var bookTitle: String?
    var sourceRef: String?
    var threadId: String?
    var commentId: String?
    var anchor: PassageAnchor?

    private enum CodingKeys: String, CodingKey {
        case id, kind, at, member, text, hasMedia, bookId, bookTitle, sourceRef, threadId, commentId, anchor
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(Kind.self, forKey: .kind)
        at = try c.decode(Double.self, forKey: .at)
        member = try c.decodeIfPresent(Person.self, forKey: .member)
        text = try c.decodeIfPresent(String.self, forKey: .text)
        hasMedia = try c.decodeIfPresent(Bool.self, forKey: .hasMedia)
        bookId = try c.decodeIfPresent(String.self, forKey: .bookId)
        bookTitle = try c.decodeIfPresent(String.self, forKey: .bookTitle)
        sourceRef = try c.decodeIfPresent(String.self, forKey: .sourceRef)
        threadId = try c.decodeIfPresent(String.self, forKey: .threadId)
        commentId = try c.decodeIfPresent(String.self, forKey: .commentId)
        // An anchor that cannot be read costs the jump to the passage,
        // not the whole list.
        anchor = try? c.decodeIfPresent(PassageAnchor.self, forKey: .anchor)
    }

    var date: Date { Date(timeIntervalSince1970: at / 1000) }
}

/// An invite code as the server hands it out, once.
struct GroupInvite: Codable, Hashable {
    let code: String
    /// Milliseconds, as the server sends them. Nil for a code that
    /// never expires.
    var expiresAt: Double?

    var expiry: Date? { expiresAt.map { Date(timeIntervalSince1970: $0 / 1000) } }
}

/// The group an invite is for, before joining it.
struct InvitePreview: Codable, Hashable {
    struct Club: Codable, Hashable {
        let name: String
        var color: Int?
    }

    let club: Club
    /// The host's name in the group.
    var host: String?
    let members: Int
    /// Whether the server keeps photos. Nil from one older than them.
    var photos: Bool?
}

/// One member telling the host about another.
struct GroupReport: Codable, Hashable, Identifiable {
    struct Person: Codable, Hashable {
        var id: String?
        let displayName: String
        var color: Int?
    }

    struct Comment: Codable, Hashable {
        let id: String
        var body: String?
    }

    let id: String
    let member: Person
    let reportedBy: String
    var comment: Comment?
    let note: String
    let createdAt: Double
}

struct GroupBook: Codable, Hashable, Identifiable {
    struct Reader: Codable, Hashable {
        let memberId: String
        let displayName: String
        let progress: Double
        /// Their stars, 0.5–5, if they rated it and share ratings.
        var rating: Double?
        let isYou: Bool
        /// Their colour in the group; nil from a server without colours.
        var color: Int?
        var photo: String?
        /// Whether they have reviewed it. A review is the stars plus,
        /// if they share them, words; nil from a server without reviews.
        var reviewed: Bool?
        var reviewedAt: Double?
        /// Their words, when they shared them (always your own).
        var review: String?
        var sharesWords: Bool?
    }

    let id: String
    let sourceRef: String
    let title: String
    let author: String
    let coverURL: String?
    let status: String
    let createdAt: Double
    let finishedAt: Double?
    let expiresAt: Double?
    let suggestedBy: String?
    let suggestedByYou: Bool
    let comments: Int
    /// Comments by others since you last opened the book's comments.
    /// Nil from an older server; zero when you are not reading it.
    var unread: Int?
    var readers: [Reader]
    /// How many of its readers have reviewed it; nil from a server
    /// without reviews.
    var reviewed: Int?

    /// Everyone's stars together, nil while nobody has rated it.
    var averageRating: Double? {
        let rated = readers.compactMap(\.rating)
        return rated.isEmpty ? nil : rated.reduce(0, +) / Double(rated.count)
    }

    var youRead: Bool { readers.contains(where: \.isYou) }
    var myProgress: Double? { readers.first(where: \.isYou)?.progress }
    var expiry: Date? { expiresAt.map { Date(timeIntervalSince1970: $0 / 1000) } }
}

extension CommentAttachment {
    /// What a new comment sends for this: a GIF by its Giphy id and
    /// shape, an upload by the id the server gave it.
    var payload: [String: Any] {
        var item: [String: Any] = ["kind": kind, "id": id]
        if isGIF {
            if let width { item["width"] = width }
            if let height { item["height"] = height }
        }
        return item
    }
}
