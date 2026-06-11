import 'dotenv/config';
import express from 'express';
import cors from 'cors';
import { AccessToken } from 'livekit-server-sdk';

const { LIVEKIT_API_KEY, LIVEKIT_API_SECRET, LIVEKIT_URL, PORT = 3000 } = process.env;

if (!LIVEKIT_API_KEY || !LIVEKIT_API_SECRET || !LIVEKIT_URL) {
  console.error('Missing LIVEKIT_API_KEY / LIVEKIT_API_SECRET / LIVEKIT_URL in .env');
  process.exit(1);
}

const app = express();
app.use(cors());

// GET /token?room=<room>&identity=<id>&name=<displayName>
// Returns { token, url } for a client to join the LiveKit room.
app.get('/token', async (req, res) => {
  const room = (req.query.room || '').toString().trim();
  const identity = (req.query.identity || '').toString().trim();
  const name = (req.query.name || identity).toString().trim();

  if (!room || !identity) {
    return res.status(400).json({ error: 'room and identity are required' });
  }

  const at = new AccessToken(LIVEKIT_API_KEY, LIVEKIT_API_SECRET, { identity, name });
  at.addGrant({
    room,
    roomJoin: true,
    canPublish: true,
    canSubscribe: true,
    canPublishData: true,
  });

  const token = await at.toJwt();
  res.json({ token, url: LIVEKIT_URL });
});

app.get('/health', (_req, res) => res.json({ ok: true }));

app.listen(PORT, () => {
  console.log(`Token server listening on http://localhost:${PORT}`);
  console.log(`LiveKit URL: ${LIVEKIT_URL}`);
});
