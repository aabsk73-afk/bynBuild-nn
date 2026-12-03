// خادم بسيط لرفع الملفات وتنزيلها - لا يحتاج أي مكتبات خارجية (Node.js 18+)
const http = require('http');
const fs = require('fs');
const path = require('path');

const PORT = process.env.PORT || 3000;
const UPLOAD_TOKEN = process.env.UPLOAD_TOKEN; // كلمة سر المطور (رفع وتنزيل)
const READ_TOKEN = process.env.READ_TOKEN;     // كلمة سر المستخدم (تنزيل فقط) - اختيارية
const MAX_BYTES = 100 * 1024 * 1024;           // أقصى حجم للملف: 100 ميغابايت
const DIR = path.join(__dirname, 'uploads');

if (!UPLOAD_TOKEN) {
  console.error('يجب تحديد UPLOAD_TOKEN قبل التشغيل');
  process.exit(1);
}
fs.mkdirSync(DIR, { recursive: true });

const READ_TOKENS = [READ_TOKEN, UPLOAD_TOKEN].filter(Boolean);

const isAllowed = (req, tokens) =>
  tokens.some((t) => req.headers.authorization === `Bearer ${t}`);

const send = (res, code, body) => {
  if (res.headersSent) return;
  res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8' });
  res.end(JSON.stringify(body));
};

const cleanName = (name) => {
  const base = path.basename(String(name || ''))
    .replace(/[\\/:*?"<>|\x00-\x1f]/g, '_')
    .trim();
  return base && base !== '.' && base !== '..' ? base : 'file';
};

const server = http.createServer((req, res) => {
  try {
    const url = new URL(req.url, 'http://localhost');

    // رفع ملف (للمطور فقط)
    if (req.method === 'POST' && url.pathname === '/upload') {
      if (!isAllowed(req, [UPLOAD_TOKEN])) return send(res, 401, { error: 'unauthorized' });
      if (Number(req.headers['content-length'] || 0) > MAX_BYTES) {
        return send(res, 413, { error: 'file too large' });
      }

      const name = cleanName(decodeURIComponent(req.headers['x-filename'] || ''));
      let dest = path.join(DIR, name);
      if (fs.existsSync(dest)) dest = path.join(DIR, `${Date.now()}_${name}`);

      const out = fs.createWriteStream(dest);
      const cleanup = () => fs.unlink(dest, () => {});
      let received = 0;
      req.on('data', (chunk) => {
        received += chunk.length;
        if (received > MAX_BYTES) req.destroy();
      });
      req.on('aborted', () => { out.destroy(); cleanup(); });
      out.on('error', () => { cleanup(); send(res, 500, { error: 'write failed' }); });
      out.on('finish', () => send(res, 200, { ok: true, name: path.basename(dest) }));
      return req.pipe(out);
    }

    // قائمة الملفات (للمطور والمستخدم)
    if (req.method === 'GET' && url.pathname === '/list') {
      if (!isAllowed(req, READ_TOKENS)) return send(res, 401, { error: 'unauthorized' });
      const files = fs.readdirSync(DIR, { withFileTypes: true })
        .filter((d) => d.isFile())
        .map((d) => {
          const st = fs.statSync(path.join(DIR, d.name));
          return { name: d.name, size: st.size, modified: st.mtime.toISOString() };
        });
      return send(res, 200, { files });
    }

    // تنزيل ملف (للمطور والمستخدم)
    if (req.method === 'GET' && url.pathname === '/file') {
      if (!isAllowed(req, READ_TOKENS)) return send(res, 401, { error: 'unauthorized' });
      const name = cleanName(url.searchParams.get('name'));
      const file = path.join(DIR, name);
      if (!fs.existsSync(file) || !fs.statSync(file).isFile()) {
        return send(res, 404, { error: 'not found' });
      }
      res.writeHead(200, {
        'Content-Type': 'application/octet-stream',
        'Content-Length': fs.statSync(file).size,
        'Content-Disposition': `attachment; filename*=UTF-8''${encodeURIComponent(name)}`,
      });
      return fs.createReadStream(file).pipe(res);
    }

    send(res, 404, { error: 'not found' });
  } catch (e) {
    console.error(e);
    send(res, 400, { error: 'bad request' });
  }
});

server.listen(PORT, () => console.log(`Server running on port ${PORT}`));
