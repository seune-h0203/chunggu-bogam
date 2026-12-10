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
        const tmpFile = path.join(__dirname, '.ai-prompt-tmp.txt');
        fs.writeFileSync(tmpFile, fullPrompt, 'utf8');
        const result = execSync(
          `claude --print --model claude-haiku-5-5 < "${tmpFile}"`,
          { encoding: 'utf8', timeout: 60000, maxBuffer: 1024 * 1024, shell: true }
        );
        try { fs.unlinkSync(tmpFile); } catch (_) {}
        res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ text: result.trim() }));
      } catch (e) {
        const tmpFile = path.join(__dirname, '.ai-prompt-tmp.txt');
        try { fs.unlinkSync(tmpFile); } catch (_) {}
        console.error('AI 호출 실패:', e.message?.substring(0, 200));
        res.writeHead(500, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ error: e.message }));
      }
    });
    return;
  }

  const MIME={'.jpg':'image/jpeg','.jpeg':'image/jpeg','.png':'image/png','.svg':'image/svg+xml','.css':'text/css','.js':'text/javascript','.json':'application/json','.ico':'image/x-icon','.woff2':'font/woff2'};
  const safePath=path.join(__dirname,decodeURIComponent(req.url.split('?')[0]));
  if(safePath.startsWith(__dirname)&&fs.existsSync(safePath)&&fs.statSync(safePath).isFile()){
    const ext=path.extname(safePath).toLowerCase();
    res.writeHead(200,{'Content-Type':MIME[ext]||'application/octet-stream'});
    fs.createReadStream(safePath).pipe(res);return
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
