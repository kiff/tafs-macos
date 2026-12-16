import Foundation

/// Carries a request to one of our hosts over HTTPS: KIFF's (`api.kiff.dev`, the default), tafs cloud's API or
/// planque's, as `base` says. Nothing of a request or an answer is logged. A redirect is never followed, so a request
/// and its headers (its token, its trace) never reach a host other than `base`'s.
struct NetworkTransport: Transport {
    var base = URL(string: "https://api.kiff.dev")!
    var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        let (status, body, _) = try await perform(try urlRequest(request, ignoringCache: false))
        return (status, body)
    }

    /// A read asked again with `If-None-Match`, as the iPad's `representation`: the answer's
    /// `ETag` with it, and never a cached copy, since the app asks itself whether anything
    /// changed. Every other request keeps the session's own cache policy, as on the iPad.
    func exchange(_ request: HTTPRequest) async throws -> (status: Int, body: Data, etag: String?) {
        try await perform(try urlRequest(request, ignoringCache: true))
    }

    /// A read with the answer's headers named in `named`, never a cached copy.
    func read(_ request: HTTPRequest, headers named: [String]) async throws -> (status: Int, body: Data, headers: [String: String]) {
        let (body, response) = try await session.data(for: try urlRequest(request, ignoringCache: true))
        guard let http = response as? HTTPURLResponse else { throw KIFFError.unreadable }
        var headers: [String: String] = [:]
        for name in named { if let value = http.value(forHTTPHeaderField: name) { headers[name] = value } }
        return (http.statusCode, body, headers)
    }

    /// The request for `request`, to `base`'s own host over HTTPS only.
    func urlRequest(_ request: HTTPRequest, ignoringCache: Bool) throws -> URLRequest {
        guard let url = URL(string: request.path, relativeTo: base), url.host == base.host, url.scheme == "https" else {
            throw KIFFError.unreadable
        }
        var out = ignoringCache ? URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData) : URLRequest(url: url)
        out.httpMethod = request.method
        request.headers.forEach { out.setValue($1, forHTTPHeaderField: $0) }
        // One trace per request, to `base`'s own host only (`Traceparent`).
        out.setValue(Traceparent.make(), forHTTPHeaderField: Traceparent.header)
        if !request.body.isEmpty { out.httpBody = request.body }
        return out
    }

    private func perform(_ out: URLRequest) async throws -> (status: Int, body: Data, etag: String?) {
        let (body, response) = try await session.data(for: out)
        guard let http = response as? HTTPURLResponse else { throw KIFFError.unreadable }
        return (http.statusCode, body, http.value(forHTTPHeaderField: "ETag"))
    }
}
