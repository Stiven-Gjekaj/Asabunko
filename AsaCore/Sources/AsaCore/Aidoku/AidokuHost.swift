import CoreGraphics
import CoreText
import Foundation
import SwiftSoup
import WasmKit

/// The settings of one Aidoku source, as the postcard bytes of each value. The values that changed stay in a file.
/// The initial values come from the package each time, so an update of the source can change them.
/// Only a value that has an initial value in the package goes into the file. The others can be a part of a sign-in,
/// also under a key that only the source knows, so they stay in the secrets of the device.
final class AidokuDefaults: @unchecked Sendable {
    private var initial: [String: Data]
    /// The keys whose values can be in the file.
    private var plain: Set<String>
    private var changed: [String: Data]
    private var secret: SecretValues<Data>
    private let file: URL?

    init(file: URL?, secrets: SourceSecrets? = nil, initial: [String: Data]) {
        self.file = file
        self.initial = initial
        let plain = Set(initial.keys)
        self.plain = plain
        let saved = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: Data].self, from: $0) } ?? [:]
        // The file of an older version has the initial values too, and the values of the sign-in.
        changed = saved.filter { plain.contains($0.key) && $0.value != initial[$0.key] }
        let old = saved.filter { !plain.contains($0.key) }
        secret = SecretValues(secrets, old: old)
        if secret.left != old { save() }
    }

    /// The source reads the values on its queue, and the settings screen reads them on the main thread.
    private let lock = NSLock()

    subscript(key: String) -> Data? {
        get { lock.withLock { secret[key] ?? changed[key] ?? initial[key] } }
        set {
            lock.withLock {
                let value = newValue == initial[key] ? nil : newValue
                let isPlain = plain.contains(key)
                changed[key] = isPlain ? value : nil
                // The key can be plain only since an update of the source.
                if !isPlain || secret[key] != nil { secret[key] = isPlain ? nil : value }
                save()
            }
        }
    }

    /// Adds the initial value of a setting that the package does not give one for.
    func addInitial(_ value: Data, for key: String) {
        lock.withLock {
            guard initial[key] == nil else { return }
            initial[key] = value
            if secret[key] == value {
                secret[key] = nil
                save()
            }
        }
    }

    /// Keeps the value of a key out of the file, also when the package gives an initial value for it.
    func keepSecret(_ key: String) {
        lock.withLock {
            guard plain.remove(key) != nil, let value = changed.removeValue(forKey: key) else { return }
            secret.move(value, for: key)
            save()
        }
    }

    /// Writes the changed values, and the secret values that the device refused.
    private func save() {
        guard let file, let data = try? JSONEncoder().encode(changed.merging(secret.left) { value, _ in value }) else { return }
        try? data.write(to: file, options: .atomic)
    }
}

/// One Aidoku source in WasmKit, with the imports of aidoku-rs: env, std, net, html, defaults, canvas, and js.
/// canvas draws with CoreGraphics, and js runs in JavaScriptCore or in a web view.
/// All calls go through one queue, because the imports block while they wait for the network.
final class AidokuHost: @unchecked Sendable {
    enum Item {
        case bytes(Data)
        case request(Request)
        case document(Document)
        case element(Element)
        case elements(Elements)
        case node(Node)
        case nodes([Node])
        case canvas(AidokuCanvas)
        case image(AidokuPicture)
        case font(CTFont)
        case script(AidokuScript)
        case webView(AidokuWebView)
    }

    final class Request {
        var method = "GET"
        var url: URL?
        var headers: [String: String] = [:]
        var body: Data?
        var timeout: Double = 30
        var response: (status: Int, url: URL?, headers: [String: String], body: Data)?

        /// The request for the network or for a web view. Nil when the source gave no URL.
        var urlRequest: URLRequest? {
            guard let url else { return nil }
            var result = URLRequest(url: url, timeoutInterval: timeout)
            result.httpMethod = method
            result.httpBody = body
            for (key, value) in headers { result.setValue(value, forHTTPHeaderField: key) }
            return result
        }
    }

    enum Failure: Error, LocalizedError, Equatable {
        case trap(String)
        case code(Int32)
        case message(String)
        case missing(String)

        var errorDescription: String? {
            switch self {
            case let .trap(text): "The source stopped: \(text)"
            case let .code(code): "The source failed with the code \(code)."
            case let .message(text): text
            case let .missing(name): "The source has no \(name)."
            }
        }
    }

    let queue: DispatchQueue
    private let fetcher: Fetcher
    let defaults: AidokuDefaults
    private var items: [Int32: Item] = [:]
    private var next: Int32 = 1
    private var instance: Instance!
    private(set) var exports: Set<String> = []
    private var printed: [String] = []
    /// The call that runs now. Only the queue uses it.
    private var current = AidokuCall()

    init(name: String, wasm: Data, defaults: AidokuDefaults, fetcher: @escaping Fetcher) throws {
        self.queue = DispatchQueue(label: "io.github.stivengjekaj.asabunko.aidoku.\(name)")
        self.fetcher = fetcher
        self.defaults = defaults
        let bytes = [UInt8](wasm)
        let module = try parseWasm(bytes: bytes)
        let store = Store(engine: Engine())
        var imports = Imports()
        var defined = Set<String>()
        func define(_ module: String, _ name: String, _ parameters: [ValueType], _ results: [ValueType], _ body: @escaping ([Value]) throws -> [Value]) {
            imports.define(module: module, name: name, Function(store: store, parameters: parameters, results: results) { _, args in try body(args) })
            defined.insert("\(module).\(name)")
        }
        let declared = WasmImports.functions(in: bytes)
        installImports(declared: declared, define: define)
        // An import of the module that the host does not have gets a stub that gives an error.
        for function in declared where !defined.contains("\(function.module).\(function.name)") {
            let results = function.results
            imports.define(module: function.module, name: function.name, Function(store: store, parameters: function.parameters, results: results) { _, _ in
                results.map { type -> Value in
                    switch type {
                    case .i64: .i64(UInt64(bitPattern: -1))
                    case .f32: .f32(Float(-1).bitPattern)
                    case .f64: .f64(Double(-1).bitPattern)
                    default: .i32(UInt32(bitPattern: -1))
                    }
                }
            })
        }
        instance = try module.instantiate(store: store, imports: imports)
        exports = Set(module.exports.map(\.name))
        try queue.sync { _ = try invoke("start", []) }
    }

    // MARK: Values and memory

    static func i32(_ value: Value) -> Int32 {
        if case let .i32(bits) = value { return Int32(bitPattern: bits) }
        return 0
    }

    static func f64(_ value: Value) -> Double {
        if case let .f64(bits) = value { return Double(bitPattern: bits) }
        return 0
    }

    static func f32(_ value: Value) -> Float {
        if case let .f32(bits) = value { return Float(bitPattern: bits) }
        return 0
    }

    static func result(_ value: Int32) -> [Value] { [.i32(UInt32(bitPattern: value))] }

    /// Nil when the module has no memory, and while the module starts.
    private var memory: Memory? { instance?.exports[memory: "memory"] }

    func read(_ pointer: Int32, _ count: Int32) -> Data {
        guard let memory, count > 0, pointer >= 0, Int(pointer) + Int(count) <= memory.byteCount else { return Data() }
        return memory.withUnsafeMutableBufferPointer(offset: UInt(pointer), count: Int(count)) { Data($0) }
    }

    func string(_ pointer: Int32, _ count: Int32) -> String {
        String(decoding: read(pointer, count), as: UTF8.self)
    }

    @discardableResult
    func write(_ data: Data, at pointer: Int32) -> Bool {
        guard let memory, pointer >= 0, Int(pointer) + data.count <= memory.byteCount else { return false }
        memory.withUnsafeMutableBufferPointer(offset: UInt(pointer), count: data.count) { buffer in
            data.copyBytes(to: buffer)
        }
        return true
    }

    func int32(at pointer: Int32) -> Int32 {
        let data = read(pointer, 4)
        guard data.count == 4 else { return 0 }
        return data.withUnsafeBytes { Int32(littleEndian: $0.loadUnaligned(as: Int32.self)) }
    }

    /// The payload of a buffer of the source: [length][capacity][postcard], where the length counts the 8 bytes of the head.
    func encodedBuffer(at pointer: Int32) -> Data {
        let total = int32(at: pointer)
        guard total >= 8 else { return Data() }
        return read(pointer + 8, total - 8)
    }

    // MARK: Store of the host

    func add(_ item: Item) -> Int32 {
        let rid = next
        next += 1
        items[rid] = item
        return rid
    }

    func item(_ rid: Int32) -> Item? { items[rid] }

    func destroy(_ rid: Int32) { items[rid] = nil }

    func addString(_ text: String) -> Int32 { add(.bytes(Data(text.utf8))) }

    // MARK: Calls of exports

    /// Does the work of a call. The caller is on the queue. A call that the user left gives no result.
    func perform<T>(_ call: AidokuCall, _ body: () throws -> T) throws -> T {
        guard !call.isCancelled else { throw CancellationError() }
        current = call
        defer { current = AidokuCall() }
        let result = Result { try body() }
        guard !call.isCancelled else { throw CancellationError() }
        return try result.get()
    }

    /// Calls an export with the arguments. The caller is on the queue.
    func invoke(_ name: String, _ arguments: [Value]) throws -> [Value] {
        guard let function = instance.exports[function: name] else { throw Failure.missing(name) }
        printed = []
        do {
            return try function(arguments)
        } catch {
            throw Failure.trap(printed.last ?? String(describing: error))
        }
    }

    /// The values of the arguments of a call. Data goes in as a resource, which `made` keeps until the call ends.
    private func values(_ arguments: [Any], made: inout [Int32]) -> [Value] {
        arguments.map { argument in
            switch argument {
            case let data as Data:
                let rid = add(.bytes(data))
                made.append(rid)
                return .i32(UInt32(bitPattern: rid))
            case let number as Int32: return .i32(UInt32(bitPattern: number))
            case let number as Int: return .i32(UInt32(bitPattern: Int32(truncatingIfNeeded: number)))
            case let flag as Bool: return .i32(flag ? 1 : 0)
            default: return .i32(UInt32(bitPattern: -1))
            }
        }
    }

    /// Calls a function that gives no result, such as `handle_notification`.
    func callWithNoResult(_ name: String, _ arguments: [Any]) throws {
        var made: [Int32] = []
        defer { for rid in made { destroy(rid) } }
        _ = try invoke(name, values(arguments, made: &made))
    }

    /// Calls an export that gives a result buffer, and gives the postcard payload.
    /// Each argument that is Data goes into the store of the host for the call, and is destroyed after it.
    func call(_ name: String, _ arguments: [Any]) throws -> Data {
        guard !current.isCancelled else { throw CancellationError() }
        var made: [Int32] = []
        defer { for rid in made { destroy(rid) } }
        let values = values(arguments, made: &made)
        let pointer = Self.i32(try invoke(name, values).first ?? .i32(0))
        if pointer < 0 { throw Failure.code(pointer) }
        // The head of a result has 8 bytes. An address at the end of the 32 bits has no room for it.
        guard pointer <= Int32.max - 12 else { return Data() }
        let mark = int32(at: pointer)
        defer { _ = try? invoke("free_result", [.i32(UInt32(bitPattern: pointer))]) }
        if mark == -1 {
            let total = int32(at: pointer + 8)
            throw Failure.message(string(pointer + 12, max(total, 12) - 12))
        }
        return read(pointer + 8, max(mark, 8) - 8)
    }

    // MARK: The network, which blocks the queue of the source

    func send(_ request: Request) -> Int32 { send([request])[0] }

    /// Sends the requests at the same time, and gives a code for each of them.
    func send(_ requests: [Request]) -> [Int32] {
        // The answer of an earlier send is not the answer of this one.
        for request in requests { request.response = nil }
        guard !current.isCancelled else { return requests.map { _ in -10 } }
        let semaphore = DispatchSemaphore(value: 0)
        let box = ResultBox()
        let fetcher = fetcher, urlRequests = requests.map(\.urlRequest)
        let task = Task.detached {
            box.value = await withTaskGroup(of: (Int, (Data, HTTPURLResponse)?).self) { group in
                for (index, request) in urlRequests.enumerated() {
                    guard let request else { continue }
                    group.addTask { (index, try? await fetcher(request)) }
                }
                return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
            }
            semaphore.signal()
        }
        current.wait(for: semaphore, stop: { task.cancel() })
        // The task can still write its result when the user left the call.
        guard !current.isCancelled else { return requests.map { _ in -10 } }
        return requests.enumerated().map { index, request in
            guard let urlRequest = urlRequests[index] else { return -4 }
            guard let (data, response) = box.value[index] else { return -10 }
            var headers: [String: String] = [:]
            for (key, value) in response.allHeaderFields { headers["\(key)"] = "\(value)" }
            request.response = (response.statusCode, response.url ?? urlRequest.url, headers, data)
            return 0
        }
    }

    private final class ResultBox: @unchecked Sendable {
        var value: [Int: (Data, HTTPURLResponse)] = [:]
    }

    // MARK: Imports

    private func installImports(declared: [WasmImports.Function], define: (String, String, [ValueType], [ValueType], @escaping ([Value]) throws -> [Value]) -> Void) {
        let i32 = Self.i32
        let result = Self.result

        // env
        define("env", "abort", [], []) { [unowned self] _ in printed.append("abort"); return [] }
        define("env", "print", [.i32, .i32], []) { [unowned self] a in
            let text = string(i32(a[0]), i32(a[1]))
            printed.append(text)
            #if DEBUG
            print("[aidoku] \(text.prefix(400))")
            #endif
            return []
        }
        define("env", "sleep", [.i32], []) { [unowned self] a in
            current.wait(for: DispatchSemaphore(value: 0), until: .now() + Double(min(max(i32(a[0]), 0), 10)))
            return []
        }
        define("env", "send_partial_result", [.i32], []) { _ in [] }

        // std
        define("std", "destroy", [.i32], []) { [unowned self] a in destroy(i32(a[0])); return [] }
        define("std", "buffer_len", [.i32], [.i32]) { [unowned self] a in
            guard case let .bytes(data)? = item(i32(a[0])) else { return result(-1) }
            return result(Int32(data.count))
        }
        define("std", "read_buffer", [.i32, .i32, .i32], [.i32]) { [unowned self] a in
            guard case let .bytes(data)? = item(i32(a[0])) else { return result(-1) }
            let count = Int(i32(a[2]))
            guard count >= 0, count <= data.count, write(data.prefix(count), at: i32(a[1])) else { return result(-3) }
            return result(0)
        }
        define("std", "current_date", [], [.f64]) { _ in [.f64(Date().timeIntervalSince1970.rounded(.down).bitPattern)] }
        define("std", "utc_offset", [], [.i64]) { _ in [.i64(UInt64(bitPattern: Int64(-TimeZone.current.secondsFromGMT())))] }
        define("std", "parse_date", [.i32, .i32, .i32, .i32, .i32, .i32, .i32, .i32], [.f64]) { [unowned self] a in
            let text = string(i32(a[0]), i32(a[1]))
            let format = string(i32(a[2]), i32(a[3]))
            let locale = i32(a[5]) > 0 ? string(i32(a[4]), i32(a[5])) : ""
            let zone = i32(a[7]) > 0 ? string(i32(a[6]), i32(a[7])) : "UTC"
            let formatter = DateFormatter()
            formatter.dateFormat = format
            formatter.locale = Locale(identifier: locale.isEmpty ? "en_US_POSIX" : locale)
            formatter.timeZone = zone == "current" ? .current : (TimeZone(identifier: zone) ?? TimeZone(identifier: "UTC"))
            guard let date = formatter.date(from: text) else { return [.f64(Double(-5).bitPattern)] }
            return [.f64(date.timeIntervalSince1970.bitPattern)]
        }

        // defaults
        define("defaults", "get", [.i32, .i32], [.i32]) { [unowned self] a in
            guard let value = defaults[string(i32(a[0]), i32(a[1]))] else { return result(-2) }
            return result(add(.bytes(value)))
        }
        define("defaults", "set", [.i32, .i32, .i32, .i32], [.i32]) { [unowned self] a in
            let key = string(i32(a[0]), i32(a[1]))
            if i32(a[2]) == 6 {
                defaults[key] = nil
            } else {
                defaults[key] = encodedBuffer(at: i32(a[3]))
            }
            return result(0)
        }

        installNet(define: define)
        installHTML(define: define)
        installCanvas(define: define)
        installScript(define: define)
    }

    private func request(_ rid: Int32) -> Request? {
        if case let .request(request)? = item(rid) { return request }
        return nil
    }

    /// The text of a web page, in the encoding of its header, or else in the encoding that the page names.
    private static func pageText(_ body: Data, headers: [String: String]) -> String {
        let type = headers.first { $0.key.lowercased() == "content-type" }?.value.lowercased() ?? ""
        guard let match = type.firstMatch(of: /charset\s*=\s*["']?([^\s"';]+)/) else { return TextDecoding.decodeMarkup(body) }
        let name = String(match.1)
        guard !name.hasPrefix("utf-"), let encoding = TextDecoding.encoding(named: name) else { return TextDecoding.decode(body) }
        return TextDecoding.decode(body, as: encoding)
    }

    private func installNet(define: (String, String, [ValueType], [ValueType], @escaping ([Value]) throws -> [Value]) -> Void) {
        let i32 = Self.i32
        let result = Self.result
        let methods = ["GET", "POST", "PUT", "HEAD", "DELETE", "PATCH", "OPTIONS", "CONNECT", "TRACE"]
        define("net", "init", [.i32], [.i32]) { [unowned self] a in
            let method = Int(i32(a[0]))
            guard methods.indices.contains(method) else { return result(-3) }
            let request = Request()
            request.method = methods[method]
            return result(add(.request(request)))
        }
        define("net", "set_url", [.i32, .i32, .i32], [.i32]) { [unowned self] a in
            guard let request = request(i32(a[0])) else { return result(-1) }
            guard let url = URL(lenient: string(i32(a[1]), i32(a[2]))) else { return result(-4) }
            request.url = url
            return result(0)
        }
        define("net", "set_header", [.i32, .i32, .i32, .i32, .i32], [.i32]) { [unowned self] a in
            guard let request = request(i32(a[0])) else { return result(-1) }
            request.headers[string(i32(a[1]), i32(a[2]))] = string(i32(a[3]), i32(a[4]))
            return result(0)
        }
        define("net", "set_body", [.i32, .i32, .i32], [.i32]) { [unowned self] a in
            guard let request = request(i32(a[0])) else { return result(-1) }
            request.body = read(i32(a[1]), i32(a[2]))
            return result(0)
        }
        define("net", "set_timeout", [.i32, .f64], [.i32]) { [unowned self] a in
            guard let request = request(i32(a[0])) else { return result(-1) }
            request.timeout = max(1, Self.f64(a[1]))
            return result(0)
        }
        define("net", "send", [.i32], [.i32]) { [unowned self] a in
            guard let request = request(i32(a[0])) else { return result(-1) }
            return result(send(request))
        }
        define("net", "send_all", [.i32, .i32], [.i32]) { [unowned self] a in
            let pointer = i32(a[0]), count = max(i32(a[1]), 0)
            // A list that is not in the memory has no slots.
            guard count <= Int32.max / 4, read(pointer, count * 4).count == Int(count) * 4 else { return result(-11) }
            let slots = (0..<count).map { pointer + $0 * 4 }
            let requests = slots.map { request(int32(at: $0)) }
            var sent = send(requests.compactMap { $0 })[...]
            var failed = false
            for (slot, request) in zip(slots, requests) {
                let code = request == nil ? -1 : sent.removeFirst()
                if code != 0 { failed = true }
                var little = code.littleEndian
                guard write(Data(bytes: &little, count: 4), at: slot) else { return result(-11) }
            }
            return result(failed ? -10 : 0)
        }
        define("net", "data_len", [.i32], [.i32]) { [unowned self] a in
            guard let response = request(i32(a[0]))?.response else { return result(-8) }
            return result(Int32(response.body.count))
        }
        define("net", "read_data", [.i32, .i32, .i32], [.i32]) { [unowned self] a in
            guard let response = request(i32(a[0]))?.response else { return result(-8) }
            let count = Int(i32(a[2]))
            guard count >= 0, count <= response.body.count, write(response.body.prefix(count), at: i32(a[1])) else { return result(-11) }
            return result(0)
        }
        define("net", "get_status_code", [.i32], [.i32]) { [unowned self] a in
            guard let response = request(i32(a[0]))?.response else { return result(-8) }
            return result(Int32(response.status))
        }
        define("net", "get_url", [.i32], [.i32]) { [unowned self] a in
            guard let response = request(i32(a[0]))?.response else { return result(-8) }
            return result(addString(response.url?.absoluteString ?? ""))
        }
        define("net", "get_header", [.i32, .i32, .i32], [.i32]) { [unowned self] a in
            guard let response = request(i32(a[0]))?.response else { return result(-8) }
            let name = string(i32(a[1]), i32(a[2])).lowercased()
            let values = response.headers.filter { $0.key.lowercased() == name }.map(\.value)
            guard !values.isEmpty else { return result(-7) }
            return result(addString(values.joined(separator: ", ")))
        }
        define("net", "html", [.i32], [.i32]) { [unowned self] a in
            guard let response = request(i32(a[0]))?.response else { return result(-8) }
            guard let document = try? SwiftSoup.parse(Self.pageText(response.body, headers: response.headers), response.url?.absoluteString ?? "") else { return result(-5) }
            return result(add(.document(document)))
        }
        define("net", "get_image", [.i32], [.i32]) { _ in result(-12) }
        define("net", "set_rate_limit", [.i32, .i32, .i32], []) { _ in [] }
    }
}
