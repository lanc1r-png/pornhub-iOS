import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Cancels a single consumer, including delivery already queued on the main thread.
final class RequestHandle {
    private let lock = NSLock()
    private var cancelled = false
    private var actions: [() -> Void] = []

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    func onCancel(_ action: @escaping () -> Void) {
        lock.lock()
        if cancelled { lock.unlock(); action(); return }
        actions.append(action)
        lock.unlock()
    }

    func include(_ child: RequestHandle) {
        onCancel { child.cancel() }
    }

    func cancel() {
        lock.lock()
        guard !cancelled else { lock.unlock(); return }
        cancelled = true
        let pending = actions
        actions.removeAll()
        lock.unlock()
        pending.forEach { $0() }
    }
}

enum NetworkFailure: LocalizedError {
    case invalidURL
    case emptyResponse
    case status(Int)
    case rateLimited(until: Date)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return NSLocalizedString("Invalid request", comment: "")
        case .emptyResponse: return NSLocalizedString("No data found", comment: "")
        case .status(let status): return "HTTP \(status)"
        case .rateLimited(let until):
            let seconds = max(1, Int(ceil(until.timeIntervalSinceNow)))
            return String(format: NSLocalizedString("Too many requests. Retry in %d s.", comment: ""), seconds)
        }
    }

    /// Cache fallback is only for connectivity / temporary server failure.
    static func allowsCachedResponse(_ error: Error) -> Bool {
        if case .some(.status(let status)) = error as? NetworkFailure { return (500...599).contains(status) }
        guard let error = error as? URLError else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
                .cannotConnectToHost, .dnsLookupFailed, .internationalRoamingOff,
                .dataNotAllowed].contains(error.code)
    }
}

/// All bookkeeping is serialized. Identical GETs share a task; POSTs never do.
/// The consumer completion runs off the main queue.
final class NetworkClient {
    static let shared = NetworkClient()
    private let state = DispatchQueue(label: "ico.network.state")
    private let delivery = DispatchQueue(label: "ico.network.delivery", qos: .userInitiated, attributes: .concurrent)
    private let session: URLSession
    private var pending: [Key: Flight] = [:]
    private var blockedUntil: [String: Date] = [:]

    private struct Key: Hashable {
        let url: URL?
        let method: String
        let headers: [String]
        let cookieHandling: Bool
        let unique: UUID?
        init(request: URLRequest) {
            url = request.url
            method = request.httpMethod ?? "GET"
            headers = (request.allHTTPHeaderFields ?? [:]).map { $0.key.lowercased() + ":" + $0.value }.sorted()
            cookieHandling = request.httpShouldHandleCookies
            unique = method == "GET" && request.httpBody == nil && request.httpBodyStream == nil ? nil : UUID()
        }
    }

    private typealias Completion = (Result<Data, Error>) -> Void
    private struct Consumer {
        let handle: RequestHandle
        let completion: Completion
    }
    private final class Flight {
        let request: URLRequest
        var priority: Float
        var consumers: [UUID: Consumer] = [:]
        var task: URLSessionDataTask?
        var retries = 0

        init(_ request: URLRequest, priority: Float) {
            self.request = request
            self.priority = priority
        }
    }

    init(configuration: URLSessionConfiguration? = nil) {
        let config = configuration ?? .ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 35
        config.httpMaximumConnectionsPerHost = 4
        session = URLSession(configuration: config)
    }

    deinit { session.invalidateAndCancel() }

    static func makeRequest(_ address: String, query: [String: String] = [:],
                            method: String = "GET", headers: [String: String] = [:]) -> URLRequest? {
        guard var components = URLComponents(string: address),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              components.host != nil else { return nil }
        if !query.isEmpty {
            components.queryItems = (components.queryItems ?? []) + query.sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
            components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        return request
    }

    @discardableResult
    func request(_ request: URLRequest, priority: Float = URLSessionTask.defaultPriority,
                 completion: @escaping (Result<Data, Error>) -> Void) -> RequestHandle {
        let handle = RequestHandle()
        let key = Key(request: request)
        let id = UUID()
        handle.onCancel { [weak self] in
            self?.state.async { [weak self] in self?.removeConsumer(key, id: id) }
        }
        state.async {
            guard !handle.isCancelled else { return }
            if let flight = self.pending[key] {
                flight.consumers[id] = Consumer(handle: handle, completion: completion)
                flight.priority = max(flight.priority, priority)
                flight.task?.priority = flight.priority
                return
            }
            let flight = Flight(request, priority: priority)
            flight.consumers[id] = Consumer(handle: handle, completion: completion)
            self.pending[key] = flight
            self.start(key, flight: flight)
        }
        return handle
    }

    private func removeConsumer(_ key: Key, id: UUID) {
        guard let flight = pending[key] else { return }
        flight.consumers.removeValue(forKey: id)
        if flight.consumers.isEmpty {
            pending.removeValue(forKey: key)
            flight.task?.cancel()
        }
    }

    private func start(_ key: Key, flight: Flight) {
        guard pending[key] === flight else { return }
        let now = Date()
        blockedUntil = blockedUntil.filter { $0.value > now }
        if let host = flight.request.url?.host?.lowercased(), let until = blockedUntil[host] {
            finish(key, flight: flight, result: .failure(NetworkFailure.rateLimited(until: until)))
            return
        }

        let task = session.dataTask(with: flight.request) { [weak self, weak flight] data, response, error in
            guard let self = self, let flight = flight else { return }
            self.state.async { [self, flight] in
                guard self.pending[key] === flight else { return }
                flight.task = nil
                let http = response as? HTTPURLResponse
                if let http = http, http.statusCode == 429 {
                    let until = Self.retryDate(http.value(forHTTPHeaderField: "Retry-After"), now: Date())
                    if let host = flight.request.url?.host?.lowercased() { self.blockedUntil[host] = until }
                    self.finish(key, flight: flight, result: .failure(NetworkFailure.rateLimited(until: until)))
                    return
                }
                let retryableTransport = (error as? URLError).map {
                    [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains($0.code)
                } ?? false
                let retryableStatus = http.map { [500, 502, 503, 504].contains($0.statusCode) } ?? false
                // Respect server-provided Retry-After by reporting availability rather than retrying early.
                if let http = http, http.statusCode == 503, let header = http.value(forHTTPHeaderField: "Retry-After") {
                    let until = Self.retryDate(header, now: Date())
                    if let host = flight.request.url?.host?.lowercased() { self.blockedUntil[host] = until }
                    self.finish(key, flight: flight, result: .failure(NetworkFailure.status(503)))
                    return
                }
                if key.method == "GET", flight.retries < 1, retryableTransport || retryableStatus {
                    flight.retries += 1
                    self.state.asyncAfter(deadline: .now() + 0.6) { [weak self, weak flight] in
                        guard let self = self, let flight = flight else { return }
                        self.start(key, flight: flight)
                    }
                    return
                }
                if let error = error {
                    self.finish(key, flight: flight, result: .failure(error))
                } else if let http = http, !(200..<300).contains(http.statusCode) {
                    self.finish(key, flight: flight, result: .failure(NetworkFailure.status(http.statusCode)))
                } else if http != nil, let data = data, !data.isEmpty {
                    self.finish(key, flight: flight, result: .success(data))
                } else {
                    self.finish(key, flight: flight, result: .failure(NetworkFailure.emptyResponse))
                }
            }
        }
        flight.task = task
        task.priority = flight.priority
        task.resume()
    }

    private func finish(_ key: Key, flight: Flight, result: Result<Data, Error>) {
        guard pending[key] === flight else { return }
        pending.removeValue(forKey: key)
        for consumer in flight.consumers.values {
            delivery.async {
                guard !consumer.handle.isCancelled else { return }
                consumer.completion(result)
            }
        }
    }

    static func retryDate(_ header: String?, now: Date) -> Date {
        if let header = header, let seconds = Double(header), seconds.isFinite, seconds >= 0 {
            return now.addingTimeInterval(max(1, min(seconds, 86400)))
        }
        if let header = header {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
            if let date = formatter.date(from: header) {
                return min(max(date, now.addingTimeInterval(1)), now.addingTimeInterval(86400))
            }
        }
        return now.addingTimeInterval(15)
    }
}
