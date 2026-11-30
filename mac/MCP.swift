import Foundation
import Network

/// A tiny MCP (Model Context Protocol) server so an AI coding agent — Claude Code, Codex, Cursor,
/// Cline … — can make the cat react to what it is doing. It exposes one tool, `set_agent_status`,
/// which forwards a status string to the page as `cat.agentEvent(status, text)` (see web/behavior.js
/// `setAgentStatus`). Two transports, as MCP clients expect:
///
///   • stdio  — the client launches `ZCat --mcp` and speaks JSON-RPC over stdin/stdout;
///   • HTTP   — while ZCat runs, `POST http://127.0.0.1:27420/mcp` (Streamable HTTP, JSON responses).
///
/// It speaks only the slice of MCP that matters here (initialize / tools/list / tools/call /
/// ping) and returns JSON (never SSE), which every current client accepts. No third-party deps.
enum AgentStatus: String, CaseIterable {
    case thinking, coding, running, waiting, error, done, idle
}

final class MCPServer {
    static let port: UInt16 = 27420
    /// Called on the main thread with (status, text?, ttlMs?). The app injects it into every cat.
    private let deliver: @MainActor (String, String?, Int?) -> Void
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "zcat.mcp")

    init(deliver: @escaping @MainActor (String, String?, Int?) -> Void) {
        self.deliver = deliver
    }

    // MARK: Status → page

    /// Turns a tool call into a page event. Runs on the main thread via `deliver`.
    private func apply(status rawStatus: String, text: String?, ttlMs: Int?) {
        let s = AgentStatus(rawValue: rawStatus.lowercased()) ?? .idle
        let ttl = ttlMs ?? 8000
        DispatchQueue.main.async { [deliver] in deliver(s.rawValue, text, ttl) }
    }

    // MARK: MCP protocol

    /// Handles one JSON-RPC message object, returning the response object (nil for notifications).
    private func handle(_ msg: [String: Any]) -> [String: Any]? {
        let id = msg["id"]
        let method = msg["method"] as? String ?? ""
        // Notifications (no id) get no response.
        func result(_ value: Any) -> [String: Any] {
            var out: [String: Any] = ["jsonrpc": "2.0", "result": value]
            if let id { out["id"] = id }
            return out
        }
        func error(_ code: Int, _ message: String) -> [String: Any] {
            var out: [String: Any] = ["jsonrpc": "2.0", "error": ["code": code, "message": message]]
            if let id { out["id"] = id }
            return out
        }
        switch method {
        case "initialize":
            return result([
                "protocolVersion": "2024-11-05",
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "zcat", "version": "1"],
            ])
        case "notifications/initialized", "initialized":
            return nil
        case "ping":
            return result([String: Any]())
        case "tools/list":
            return result(["tools": [Self.toolSchema]])
        case "tools/call":
            let params = msg["params"] as? [String: Any] ?? [:]
            let name = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            guard name == "set_agent_status" else {
                return error(-32602, "unknown tool: \(name)")
            }
            let status = (args["status"] as? String) ?? "idle"
            let text = args["text"] as? String
            let ttl = args["ttlMs"] as? Int
            apply(status: status, text: text, ttlMs: ttl)
            let body = "已告诉 ZCat：\(status)"
            return result(["content": [["type": "text", "text": body]], "isError": false])
        default:
            if id == nil { return nil }
            return error(-32601, "method not found: \(method)")
        }
    }

    static let toolSchema: [String: Any] = [
        "name": "set_agent_status",
        "description": "让桌面猫对 AI 编程代理的状态做出反应：thinking 歪头好奇，coding 自己敲键盘，running 敲回车，waiting 冒出问题气泡，error 炸毛捶桌，done 庆祝，idle 恢复。忙碌时请每隔几秒重发一次以保持状态。",
        "inputSchema": [
            "type": "object",
            "properties": [
                "status": [
                    "type": "string",
                    "enum": AgentStatus.allCases.map { $0.rawValue },
                    "description": "代理当前状态",
                ],
                "text": ["type": "string", "description": "可选气泡文字，如文件名或“测试失败”"],
                "ttlMs": ["type": "integer", "description": "one-shot 状态（done/error）保留时长，毫秒，默认 8000"],
            ],
            "required": ["status"],
        ],
    ]

    // MARK: HTTP (Streamable HTTP, JSON responses)

    /// Starts the loopback HTTP transport. Safe to call once at launch.
    func startHTTP() {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        params.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: params, on: NWEndpoint.Port(rawValue: Self.port)!) else {
            NSLog("ZCat MCP: cannot listen on 127.0.0.1:\(Self.port)")
            return
        }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] conn in
            self?.accept(conn)
        }
        listener.start(queue: queue)
        NSLog("ZCat MCP listening on 127.0.0.1:\(Self.port)/mcp")
    }

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if let headerEnd = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buf[..<headerEnd.lowerBound], as: UTF8.self)
                let body = buf[headerEnd.upperBound...]
                let contentLength = head
                    .split(separator: "\r\n")
                    .first { $0.lowercased().hasPrefix("content-length:") }
                    .flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) } ?? 0
                if body.count >= contentLength {
                    self.respond(conn, head: head, body: Data(body.prefix(contentLength)))
                    return
                }
            }
            if error != nil || isComplete { conn.cancel(); return }
            self.receive(conn, buffer: buf)
        }
    }

    private func respond(_ conn: NWConnection, head: String, body: Data) {
        let requestLine = head.split(separator: "\r\n").first.map(String.init) ?? ""
        func send(_ status: Int, _ reason: String, _ json: Any?) {
            var out = "HTTP/1.1 \(status) \(reason)\r\n"
            out += "Access-Control-Allow-Origin: *\r\n"
            out += "Access-Control-Allow-Methods: POST, GET, OPTIONS\r\n"
            out += "Access-Control-Allow-Headers: Content-Type, Accept, Mcp-Session-Id\r\n"
            if let json {
                let payload = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
                out += "Content-Type: application/json\r\n"
                out += "Content-Length: \(payload.count)\r\n\r\n"
                var resp = Data(out.utf8)
                resp.append(payload)
                conn.send(content: resp, completion: .contentProcessed { _ in conn.cancel() })
            } else {
                out += "Content-Length: 0\r\n\r\n"
                conn.send(content: Data(out.utf8), completion: .contentProcessed { _ in conn.cancel() })
            }
        }
        if requestLine.hasPrefix("OPTIONS ") { send(204, "No Content", nil); return }
        if requestLine.hasPrefix("GET ") { send(405, "Method Not Allowed", ["error": "POST JSON-RPC to /mcp"]); return }
        guard let msg = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else {
            send(400, "Bad Request", ["error": "invalid JSON"]); return
        }
        // Batch requests are arrays; handle each and return an array. Single objects return one.
        if let resp = handle(msg) {
            send(200, "OK", resp)
        } else {
            send(202, "Accepted", nil)
        }
    }

    // MARK: stdio

    /// Runs a blocking line loop over stdin/stdout until EOF. Call from a background thread.
    func runStdio() {
        let stdin = FileHandle.standardInput
        var pending = Data()
        while true {
            let chunk = stdin.availableData
            if chunk.isEmpty { break }  // EOF
            pending.append(chunk)
            // MCP stdio uses newline-delimited JSON (one object per line).
            while let nl = pending.firstIndex(of: 0x0A) {
                let line = pending[..<nl]
                pending = pending[(nl + 1)...]
                guard !line.isEmpty,
                      let msg = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                      let resp = handle(msg),
                      let out = try? JSONSerialization.data(withJSONObject: resp) else { continue }
                FileHandle.standardOutput.write(out + Data("\n".utf8))
            }
        }
    }
}
