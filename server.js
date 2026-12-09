const http = require('http');
const { execSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const PORT = 3000;

const server = http.createServer(async (req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  if (req.method === 'OPTIONS') {
    res.writeHead(204);
    res.end();
    return;
  }

  if (req.method === 'GET' && (req.url === '/' || req.url.startsWith('/?'))) {
    const html = fs.readFileSync(path.join(__dirname, 'index.html'), 'utf8');
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
    res.end(html);
    return;
  }

  if (req.method === 'POST' && req.url === '/api/ai') {
    let body = '';
    req.on('data', chunk => { body += chunk; });
    req.on('end', () => {
      try {
        const { system, prompt } = JSON.parse(body);
        const fullPrompt = `${system}\n\n---\n\n${prompt}`;
        const result = execSync(
          `echo ${JSON.stringify(fullPrompt)} | claude --print --model claude-sonnet-4-20250514`,
          { encoding: 'utf8', timeout: 30000, maxBuffer: 1024 * 1024 }
        );
        res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ text: result.trim() }));
      } catch (e) {
        res.writeHead(500, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ error: e.message }));
      }
    });
    return;
  }

  res.writeHead(404);
  res.end('Not found');
});

server.listen(PORT, () => {
  console.log(`\n  청구보감 AI 프록시 서버 실행 중`);
  console.log(`  http://localhost:${PORT}\n`);
  console.log(`  Claude CLI를 AI 백엔드로 사용합니다.`);
  console.log(`  Pro 구독 토큰 사용 — API 크레딧 불필요\n`);
});
