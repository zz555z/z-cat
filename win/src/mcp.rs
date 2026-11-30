// MCP (Model Context Protocol) server for the AI coding companion. Exposes one tool,
// `set_agent_status`, so a coding agent — Claude Code, Codex, Cursor, Cline … — can tell the cat
// what it is doing; the status is forwarded to every page as `cat.agentEvent(status, text)` (see
// web/behavior.js `setAgentStatus`). Two transports, as MCP clients expect:
//
//   • stdio — the client launches `ZCat.exe --mcp` and speaks newline-delimited JSON-RPC; each
//     call is forwarded over HTTP to the running ZCat so the visible cat reacts;
//   • HTTP  — while ZCat runs, `POST http://127.0.0.1:27420/mcp` (Streamable HTTP, JSON responses).
//
// Only the slice of MCP that matters here is implemented (initialize / tools/list / tools/call /
// ping). No third-party HTTP or JSON-RPC crate: a tiny hand-rolled HTTP/1.1 reader is enough for a
// handful of local calls a second, and the JSON parsing uses serde_json which the app already has.

use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::thread;

use serde_json::{json, Value};
use tauri::AppHandle;

pub const PORT: u16 = 27420;

const STATUSES: [&str; 7] = ["thinking", "coding", "running", "waiting", "error", "done", "idle"];

fn tool_schema() -> Value {
    json!({
        "name": "set_agent_status",
        "description": "让桌面猫对 AI 编程代理的状态做出反应：thinking 歪头好奇，coding 自己敲键盘，running 敲回车，waiting 冒出问题气泡，error 炸毛捶桌，done 庆祝，idle 恢复。忙碌时请每隔几秒重发一次以保持状态。",
        "inputSchema": {
            "type": "object",
            "properties": {
                "status": { "type": "string", "enum": STATUSES, "description": "代理当前状态" },
                "text": { "type": "string", "description": "可选气泡文字，如文件名或“测试失败”" },
                "ttlMs": { "type": "integer", "description": "one-shot 状态（done/error）保留时长，毫秒，默认 8000" }
            },
            "required": ["status"]
        }
    })
}

/// Handles one JSON-RPC message, returning the response (None for notifications).
fn handle(msg: &Value) -> Option<Value> {
    let id = msg.get("id").cloned();
    let method = msg.get("method").and_then(Value::as_str).unwrap_or("");
    let result = |v: Value| -> Option<Value> {
        let mut out = json!({ "jsonrpc": "2.0", "result": v });
        if let Some(id) = id.clone() {
            out["id"] = id;
        }
        Some(out)
    };
    let error = |code: i64, message: &str| -> Option<Value> {
        let mut out = json!({ "jsonrpc": "2.0", "error": { "code": code, "message": message } });
        if let Some(id) = id.clone() {
            out["id"] = id;
        }
        Some(out)
    };
    match method {
        "initialize" => result(json!({
            "protocolVersion": "2024-11-05",
            "capabilities": { "tools": {} },
            "serverInfo": { "name": "zcat", "version": "1" }
        })),
        "notifications/initialized" | "initialized" => None,
        "ping" => result(json!({})),
        "tools/list" => result(json!({ "tools": [tool_schema()] })),
        "tools/call" => {
            let params = msg.get("params").cloned().unwrap_or(Value::Null);
            let name = params.get("name").and_then(Value::as_str).unwrap_or("");
            if name != "set_agent_status" {
                return error(-32602, &format!("unknown tool: {name}"));
            }
            let args = params.get("arguments").cloned().unwrap_or(json!({}));
            let status = args.get("status").and_then(Value::as_str).unwrap_or("idle");
            let text = args.get("text").and_then(Value::as_str);
            let ttl = args.get("ttlMs").and_then(Value::as_i64).unwrap_or(8000);
            // The caller (the app or the stdio forwarder) is responsible for injection; here we only
            // echo the status back so `run_http`'s caller can act on it. See `dispatch`.
            result(json!({
                "content": [{ "type": "text", "text": format!("已告诉 ZCat：{status}") }],
                "isError": false
            }))
            .map(|mut v| {
                // Stash what to inject so `run_http` can perform it after building the response.
                v["_inject"] = json!({ "status": status, "text": text, "ttlMs": ttl });
                v
            })
        }
        _ => {
            if id.is_none() {
                None
            } else {
                error(-32601, &format!("method not found: {method}"))
            }
        }
    }
}

/// Escapes a string into a JS double-quoted literal.
fn js_string(s: &str) -> String {
    serde_json::to_string(s).unwrap_or_else(|_| "\"\"".into())
}

/// Injects `cat.agentEvent(...)` into every live cat window.
fn inject(app: &AppHandle, status: &str, text: Option<&str>, ttl_ms: i64) {
    let script = format!(
        "cat.agentEvent({}, {}, {}); 1",
        js_string(status),
        js_string(text.unwrap_or("")),
        ttl_ms
    );
    for (_label, window) in crate::panels(app) {
        let _ = window.eval(&script);
    }
}

/// Picks the injection bits out of a `handle` response, injects them, and strips them so the
/// client never sees `_inject`. Returns the cleaned response.
fn dispatch(app: &AppHandle, mut resp: Value) -> Value {
    if let Some(inject_info) = resp.get("_inject").cloned() {
        if let Some(obj) = resp.as_object_mut() {
            obj.remove("_inject");
        }
        let status = inject_info.get("status").and_then(Value::as_str).unwrap_or("idle");
        let text = inject_info.get("text").and_then(Value::as_str);
        let ttl = inject_info.get("ttlMs").and_then(Value::as_i64).unwrap_or(8000);
        inject(app, status, text, ttl);
    }
    resp
}

/// Starts the loopback HTTP transport on a background thread. Call once at launch.
pub fn start_http(app: AppHandle) {
    thread::spawn(move || {
        let listener = match TcpListener::bind(("127.0.0.1", PORT)) {
            Ok(l) => l,
            Err(e) => {
                crate::log(&format!("MCP: cannot listen on 127.0.0.1:{PORT}: {e}"));
                return;
            }
        };
        crate::log(&format!("MCP listening on 127.0.0.1:{PORT}/mcp"));
        for stream in listener.incoming().flatten() {
            let app = app.clone();
            thread::spawn(move || serve_http(app, stream));
        }
    });
}

fn serve_http(app: AppHandle, mut stream: TcpStream) {
    let _ = stream.set_read_timeout(Some(std::time::Duration::from_secs(5)));
    // Read headers, then the body by Content-Length.
    let mut buf = Vec::new();
    let mut chunk = [0u8; 4096];
    let header_end;
    loop {
        match stream.read(&mut chunk) {
            Ok(0) => return,
            Ok(n) => buf.extend_from_slice(&chunk[..n]),
            Err(_) => return,
        }
        if let Some(pos) = find(&buf, b"\r\n\r\n") {
            header_end = pos;
            break;
        }
        if buf.len() > 1 << 20 {
            return;
        }
    }
    let head = String::from_utf8_lossy(&buf[..header_end]).to_string();
    let request_line = head.lines().next().unwrap_or("");
    let content_length = head
        .lines()
        .find(|l| l.to_ascii_lowercase().starts_with("content-length:"))
        .and_then(|l| l.split(':').nth(1))
        .and_then(|v| v.trim().parse::<usize>().ok())
        .unwrap_or(0);
    let body_start = header_end + 4;
    while buf.len() < body_start + content_length {
        match stream.read(&mut chunk) {
            Ok(0) => break,
            Ok(n) => buf.extend_from_slice(&chunk[..n]),
            Err(_) => break,
        }
    }
    let body = &buf[body_start..(body_start + content_length).min(buf.len())];

    let respond = |stream: &mut TcpStream, status_line: &str, payload: Option<Vec<u8>>| {
        let mut out = format!(
            "HTTP/1.1 {status_line}\r\nAccess-Control-Allow-Origin: *\r\n\
             Access-Control-Allow-Methods: POST, GET, OPTIONS\r\n\
             Access-Control-Allow-Headers: Content-Type, Accept, Mcp-Session-Id\r\n"
        );
        match payload {
            Some(p) => {
                out.push_str("Content-Type: application/json\r\n");
                out.push_str(&format!("Content-Length: {}\r\n\r\n", p.len()));
                let _ = stream.write_all(out.as_bytes());
                let _ = stream.write_all(&p);
            }
            None => {
                out.push_str("Content-Length: 0\r\n\r\n");
                let _ = stream.write_all(out.as_bytes());
            }
        }
        let _ = stream.flush();
    };

    if request_line.starts_with("OPTIONS ") {
        respond(&mut stream, "204 No Content", None);
        return;
    }
    if request_line.starts_with("GET ") {
        respond(&mut stream, "405 Method Not Allowed", Some(br#"{"error":"POST JSON-RPC to /mcp"}"#.to_vec()));
        return;
    }
    let msg: Value = match serde_json::from_slice(body) {
        Ok(v) => v,
        Err(_) => {
            respond(&mut stream, "400 Bad Request", Some(br#"{"error":"invalid JSON"}"#.to_vec()));
            return;
        }
    };
    match handle(&msg) {
        Some(resp) => {
            let clean = dispatch(&app, resp);
            let payload = serde_json::to_vec(&clean).unwrap_or_default();
            respond(&mut stream, "200 OK", Some(payload));
        }
        None => respond(&mut stream, "202 Accepted", None),
    }
}

fn find(hay: &[u8], needle: &[u8]) -> Option<usize> {
    hay.windows(needle.len()).position(|w| w == needle)
}

/// Stdio transport: reads newline-delimited JSON-RPC from stdin and forwards each `set_agent_status`
/// to the running ZCat's HTTP endpoint so the visible cat reacts. Does not run a UI.
pub fn run_stdio() {
    let stdin = std::io::stdin();
    let mut stdout = std::io::stdout();
    let mut line = String::new();
    loop {
        line.clear();
        match stdin.read_line(&mut line) {
            Ok(0) => break,
            Ok(_) => {}
            Err(_) => break,
        }
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let msg: Value = match serde_json::from_str(trimmed) {
            Ok(v) => v,
            Err(_) => continue,
        };
        if let Some(resp) = handle(&msg) {
            // Forward the actual status to the running app's HTTP endpoint.
            if let Some(info) = resp.get("_inject") {
                forward_http(info);
            }
            let mut clean = resp;
            if let Some(obj) = clean.as_object_mut() {
                obj.remove("_inject");
            }
            if let Ok(text) = serde_json::to_string(&clean) {
                let _ = writeln!(stdout, "{text}");
                let _ = stdout.flush();
            }
        }
    }
}

/// POSTs a `tools/call` to the running ZCat's HTTP MCP endpoint.
fn forward_http(info: &Value) {
    let status = info.get("status").and_then(Value::as_str).unwrap_or("idle");
    let mut args = json!({ "status": status });
    if let Some(text) = info.get("text").and_then(Value::as_str) {
        args["text"] = json!(text);
    }
    if let Some(ttl) = info.get("ttlMs").and_then(Value::as_i64) {
        args["ttlMs"] = json!(ttl);
    }
    let payload = json!({
        "jsonrpc": "2.0", "id": 1, "method": "tools/call",
        "params": { "name": "set_agent_status", "arguments": args }
    });
    let body = serde_json::to_vec(&payload).unwrap_or_default();
    if let Ok(mut stream) = TcpStream::connect(("127.0.0.1", PORT)) {
        let req = format!(
            "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:{PORT}\r\nContent-Type: application/json\r\n\
             Content-Length: {}\r\nConnection: close\r\n\r\n",
            body.len()
        );
        let _ = stream.write_all(req.as_bytes());
        let _ = stream.write_all(&body);
        let _ = stream.flush();
    }
}
