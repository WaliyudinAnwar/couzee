// Couzee Worker (Cloudflare Workers, paket gratis).
//   POST /ring  -> kirim pesan FCM "ring" ke tablet sepupu
//   POST /turn  -> buat kredensial TURN sementara dari Cloudflare Realtime
// Setiap permintaan wajib membawa token Firebase (Authorization: Bearer ...)
// dari salah satu dari dua akun yang terdaftar di pasangan tersebut.
//
// Variabel (wrangler.toml / dasbor):  FIREBASE_PROJECT_ID, TURN_KEY_ID
// Rahasia (wrangler secret put):      TURN_KEY_API_TOKEN, FCM_SERVICE_ACCOUNT

const JWKS_URL =
  'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method !== 'POST') return json({ error: 'method' }, 405);
    try {
      const idToken = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
      const uid = await verifyFirebaseToken(idToken, env.FIREBASE_PROJECT_ID);
      const body = await request.json();
      const pairCode = String(body.pair || '');
      if (!/^[A-Z0-9]{6,12}$/.test(pairCode)) return json({ error: 'pair' }, 400);

      // Baca dokumen pasangan memakai token si pemanggil, jadi aturan
      // Firestore yang menentukan siapa yang boleh.
      const pair = await readPair(env.FIREBASE_PROJECT_ID, pairCode, idToken);
      const uids = pair.uids || {};
      if (uids.anak !== uid && uids.sepupu !== uid) return json({ error: 'not member' }, 403);

      if (url.pathname === '/turn') return json({ iceServers: await turnServers(env) });

      if (url.pathname === '/ring') {
        const to = body.to === 'anak' ? 'anak' : 'sepupu';
        const from = to === 'anak' ? 'sepupu' : 'anak';
        if (uids[from] !== uid) return json({ error: 'role' }, 403);
        const token = (pair.tokens || {})[to];
        if (!token) return json({ sent: false, reason: 'no token' });
        const fromName = ((pair.profiles || {})[from] || {}).name || 'Sepupu';
        await sendFcm(env, token, { type: 'ring', from: String(fromName).slice(0, 24) });
        return json({ sent: true });
      }
      return json({ error: 'not found' }, 404);
    } catch (e) {
      return json({ error: String(e.message || e) }, e.status || 500);
    }
  },
};

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'content-type': 'application/json' },
  });
}

function fail(message, status) {
  const e = new Error(message);
  e.status = status;
  return e;
}

// ---------- Token Firebase ----------

function b64urlToBytes(s) {
  s = s.replace(/-/g, '+').replace(/_/g, '/');
  while (s.length % 4) s += '=';
  return Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
}

function b64urlJson(s) {
  return JSON.parse(new TextDecoder().decode(b64urlToBytes(s)));
}

let jwksCache = { keys: null, until: 0 };

async function getJwks() {
  if (jwksCache.keys && Date.now() < jwksCache.until) return jwksCache.keys;
  const res = await fetch(JWKS_URL);
  const data = await res.json();
  jwksCache = { keys: data.keys, until: Date.now() + 3600 * 1000 };
  return data.keys;
}

async function verifyFirebaseToken(token, projectId) {
  const parts = token.split('.');
  if (parts.length !== 3) throw fail('no token', 401);
  const header = b64urlJson(parts[0]);
  const payload = b64urlJson(parts[1]);
  const now = Math.floor(Date.now() / 1000);
  if (header.alg !== 'RS256') throw fail('alg', 401);
  if (payload.aud !== projectId) throw fail('aud', 401);
  if (payload.iss !== `https://securetoken.google.com/${projectId}`) throw fail('iss', 401);
  if (!(payload.exp > now) || !(payload.iat <= now + 300)) throw fail('expired', 401);
  if (!payload.sub) throw fail('sub', 401);
  const jwk = (await getJwks()).find((k) => k.kid === header.kid);
  if (!jwk) throw fail('kid', 401);
  const key = await crypto.subtle.importKey(
    'jwk', jwk, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['verify']);
  const ok = await crypto.subtle.verify(
    'RSASSA-PKCS1-v1_5', key, b64urlToBytes(parts[2]),
    new TextEncoder().encode(`${parts[0]}.${parts[1]}`));
  if (!ok) throw fail('signature', 401);
  return payload.sub;
}

// ---------- Firestore (REST, dengan token pengguna) ----------

function fromFirestore(value) {
  if (value == null) return null;
  if ('stringValue' in value) return value.stringValue;
  if ('booleanValue' in value) return value.booleanValue;
  if ('integerValue' in value) return Number(value.integerValue);
  if ('doubleValue' in value) return value.doubleValue;
  if ('timestampValue' in value) return value.timestampValue;
  if ('nullValue' in value) return null;
  if ('mapValue' in value) {
    const out = {};
    for (const [k, v] of Object.entries(value.mapValue.fields || {})) out[k] = fromFirestore(v);
    return out;
  }
  if ('arrayValue' in value) return (value.arrayValue.values || []).map(fromFirestore);
  return null;
}

async function readPair(projectId, code, idToken) {
  const res = await fetch(
    `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/pairs/${code}` +
      '?mask.fieldPaths=uids&mask.fieldPaths=tokens&mask.fieldPaths=profiles.anak.name&mask.fieldPaths=profiles.sepupu.name',
    { headers: { authorization: `Bearer ${idToken}` } });
  if (!res.ok) throw fail('pair', res.status === 404 ? 404 : 403);
  const doc = await res.json();
  return fromFirestore({ mapValue: { fields: doc.fields || {} } });
}

// ---------- TURN Cloudflare Realtime ----------

async function turnServers(env) {
  if (!env.TURN_KEY_ID || !env.TURN_KEY_API_TOKEN) return [];
  const res = await fetch(
    `https://rtc.live.cloudflare.com/v1/turn/keys/${env.TURN_KEY_ID}/credentials/generate-ice-servers`,
    {
      method: 'POST',
      headers: {
        authorization: `Bearer ${env.TURN_KEY_API_TOKEN}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify({ ttl: 6 * 3600 }),
    });
  if (!res.ok) return [];
  const data = await res.json();
  const servers = data.iceServers;
  const list = Array.isArray(servers) ? servers : servers ? [servers] : [];
  // Port 53 sering diblokir browser/jaringan; buang agar tidak memperlambat.
  return list.map((s) => ({
    ...s,
    urls: (Array.isArray(s.urls) ? s.urls : [s.urls]).filter((u) => !/:53(\?|$)/.test(u)),
  }));
}

// ---------- FCM HTTP v1 ----------

let fcmAuth = { token: null, until: 0 };

function pemToBytes(pem) {
  const b64 = pem.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  return Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
}

function b64url(bytes) {
  let s = '';
  for (const b of new Uint8Array(bytes)) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function fcmAccessToken(sa) {
  if (fcmAuth.token && Date.now() < fcmAuth.until) return fcmAuth.token;
  const now = Math.floor(Date.now() / 1000);
  const enc = (o) => b64url(new TextEncoder().encode(JSON.stringify(o)));
  const unsigned =
    enc({ alg: 'RS256', typ: 'JWT' }) + '.' +
    enc({
      iss: sa.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: 'https://oauth2.googleapis.com/token',
      iat: now,
      exp: now + 3600,
    });
  const key = await crypto.subtle.importKey(
    'pkcs8', pemToBytes(sa.private_key),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(unsigned));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${unsigned}.${b64url(sig)}`,
    }),
  });
  if (!res.ok) throw fail('fcm auth', 502);
  const data = await res.json();
  fcmAuth = { token: data.access_token, until: Date.now() + (data.expires_in - 120) * 1000 };
  return fcmAuth.token;
}

async function sendFcm(env, deviceToken, data) {
  const sa = JSON.parse(env.FCM_SERVICE_ACCOUNT);
  const access = await fcmAccessToken(sa);
  const res = await fetch(
    `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`,
    {
      method: 'POST',
      headers: { authorization: `Bearer ${access}`, 'content-type': 'application/json' },
      body: JSON.stringify({
        message: {
          token: deviceToken,
          data,
          android: { priority: 'HIGH', ttl: '30s' },
        },
      }),
    });
  if (!res.ok) throw fail('fcm send', 502);
}
