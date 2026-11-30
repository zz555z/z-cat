// MCP (Model Context Protocol) server for the AI coding companion. Exposes one tool,
// `set_agent_status`, so a coding agent — Claude Code, Codex, Cursor, Cline … — can tell the cat
// what it is doing; the status is forwarded to every page as `cat.agentEvent(status, text)` (see
// web/behavior.js `setAgentStatus`). Two transports, as MCP clients expect:
//
//   • stdio — the client launches `zcat --mcp` and speaks newline-delimited JSON-RPC; each call is
//     forwarded over HTTP to the running ZCat so the visible cat reacts;
//   • HTTP  — while ZCat runs, `POST http://127.0.0.1:27420/mcp` (Streamable HTTP, JSON responses).
//
// Only the slice of MCP that matters is implemented (initialize / tools/list / tools/call / ping).
'use strict';

const http = require('http');

const PORT = 27420;
const STATUSES = ['thinking', 'coding', 'running', 'waiting', 'error', 'done', 'idle'];

const TOOL_SCHEMA = {
  name: 'set_agent_status',
  description:
    '让桌面猫对 AI 编程代理的状态做出反应：thinking 歪头好奇，coding 自己敲键盘，running 敲回车，' +
    'waiting 冒出问题气泡，error 炸毛捶桌，done 庆祝，idle 恢复。忙碌时请每隔几秒重发一次以保持状态。',
  inputSchema: {
    type: 'object',
    properties: {
      status: { type: 'string', enum: STATUSES, description: '代理当前状态' },
      text: { type: 'string', description: '可选气泡文字，如文件名或“测试失败”' },
      ttlMs: { type: 'integer', description: 'one-shot 状态（done/error）保留时长，毫秒，默认 8000' },
    },
    required: ['status'],
  },
};

/** A JS literal (JSON string) for arbitrary text. */
const jsString = s => JSON.stringify(String(s));

/**
 * Handles one JSON-RPC message. Returns `{ response, inject }` where `response` is the JSON-RPC
 * reply (null for notifications) and `inject` is `{ status, text, ttlMs }` when the call asks the
 * cat to do something. Pure: no side effects, so both transports share it.
 */
function handle(msg) {
  const id = msg && msg.id;
  const method = (msg && msg.method) || '';
  const ok = result => (id === undefined ? { jsonrpc: '2.0', result } : { jsonrpc: '2.0', id, result });
  const fail = (code, message) =>
    id === undefined ? { jsonrpc: '2.0', error: { code, message } } : { jsonrpc: '2.0', id, error: { code, message } };

  switch (method) {
    case 'initialize':
      return { response: ok({ protocolVersion: '2024-11-05', capabilities: { tools: {} }, serverInfo: { name: 'zcat', version: '1' } }) };
    case 'notifications/initialized':
    case 'initialized':
      return { response: null };
    case 'ping':
      return { response: ok({}) };
    case 'tools/list':
      return { response: ok({ tools: [TOOL_SCHEMA] }) };
    case 'tools/call': {
      const params = (msg.params) || {};
      if (params.name !== 'set_agent_status') {
        return { response: fail(-32602, `unknown tool: ${params.name}`) };
      }
      const args = params.arguments || {};
      const status = String(args.status || 'idle');
      const text = typeof args.text === 'string' ? args.text : undefined;
      const ttlMs = Number.isFinite(args.ttlMs) ? args.ttlMs : 8000;
      return {
        response: ok({ content: [{ type: 'text', text: `已告诉 ZCat：${status}` }], isError: false }),
        inject: { status, text, ttlMs },
      };
    }
    default:
      return { response: id === undefined ? null : fail(-32601, `method not found: ${method}`) };
  }
}

/**
 * Starts the loopback HTTP transport. `inject(info)` performs the injection.
 * Call once at launch; returns the server so the caller can close it on quit.
 */
function startHttp(inject) {
  const server = http.createServer((req, res) => {
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Methods', 'POST, GET, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Accept, Mcp-Session-Id');
    if (req.method === 'OPTIONS') { res.writeHead(204); res.end(); return; }
    if (req.method === 'GET') {
      res.writeHead(405, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ error: 'POST JSON-RPC to /mcp' }));
      return;
    }
    let body = '';
    req.setEncoding('utf8');
    req.on('data', chunk => { body += chunk; if (body.length > (1 << 20)) req.destroy(); });
    req.on('end', () => {
      let msg;
      try { msg = JSON.parse(body); } catch { res.writeHead(400, { 'Content-Type': 'application/json' }); res.end('{"error":"invalid JSON"}'); return; }
      const { response, inject: info } = handle(msg);
      if (info) inject(info);
      if (response) {
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify(response));
      } else {
        res.writeHead(202); res.end();
      }
    });
  });
  server.on('error', err => console.error(`ZCat MCP: cannot listen on 127.0.0.1:${PORT}: ${err.message}`));
  server.listen(PORT, '127.0.0.1', () => console.log(`ZCat MCP listening on 127.0.0.1:${PORT}/mcp`));
  return server;
}

/** Forwards one status to the running ZCat's HTTP endpoint (used by the stdio helper). */
function forward(info) {
  const args = { status: info.status };
  if (info.text !== undefined) args.text = info.text;
  if (info.ttlMs !== undefined) args.ttlMs = info.ttlMs;
  const payload = JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: 'set_agent_status', arguments: args } });
  const req = http.request(
    { host: '127.0.0.1', port: PORT, path: '/mcp', method: 'POST', headers: { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(payload) } },
    res => res.resume(),
  );
  req.on('error', () => {}); // ZCat not running: quietly ignore.
  req.end(payload);
}

/** Stdio transport: newline-delimited JSON-RPC on stdin/stdout, forwarding to the running ZCat. */
function runStdio() {
  const readline = require('readline');
  const rl = readline.createInterface({ input: process.stdin });
  rl.on('line', line => {
    const trimmed = line.trim();
    if (!trimmed) return;
    let msg;
    try { msg = JSON.parse(trimmed); } catch { return; }
    const { response, inject: info } = handle(msg);
    if (info) forward(info);
    if (response) process.stdout.write(JSON.stringify(response) + '\n');
  });
  rl.on('close', () => process.exit(0));
}

module.exports = { PORT, startHttp, runStdio, handle };
