'use strict';
const os = require('os');
const express = require('express');
const { MongoClient } = require('mongodb');

const PORT = Number(process.env.PORT || 3000);
const MONGO_URL = process.env.MONGO_URL;
const DB_NAME = process.env.MONGO_DB || 'fruitstore';
const RETRY_MS = 2000;
const MAX_APPLE_ICONS = 50;

if (!MONGO_URL) {
  console.error('MONGO_URL is not set');
  process.exit(1);
}

const client = new MongoClient(MONGO_URL, { serverSelectionTimeoutMS: 3000 });
let fruits; // collection handle, set once connected

async function connectWithRetry() {
  for (;;) {
    try {
      await client.connect();
      fruits = client.db(DB_NAME).collection('fruits');
      console.log(`connected to MongoDB database "${DB_NAME}"`);
      return;
    } catch (err) {
      console.error(`MongoDB not ready (${err.message}), retrying in ${RETRY_MS} ms`);
      await new Promise((r) => setTimeout(r, RETRY_MS));
    }
  }
}

const escapeHtml = (s) => String(s).replace(/[&<>"']/g, (c) => (
  { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

const app = express();
app.disable('x-powered-by');

// Liveness + readiness: only healthy when the DB answers.
app.get('/health', async (_req, res) => {
  try {
    await client.db(DB_NAME).command({ ping: 1 });
    res.json({ status: 'ok', host: os.hostname() });
  } catch (err) {
    res.status(503).json({ status: 'db-unavailable', error: err.message });
  }
});

app.get('/api/apples', async (_req, res) => {
  try {
    const doc = await fruits.findOne({ name: 'apples' }, { projection: { _id: 0, name: 1, qty: 1 } });
    res.json({ ...(doc || { name: 'apples', qty: 0 }), servedBy: os.hostname() });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

app.get('/', async (_req, res) => {
  try {
    const all = await fruits.find({}).sort({ _id: 1 }).toArray();
    const apples = all.find((f) => f.name === 'apples');
    const qty = apples ? apples.qty : 0;
    const rows = all.map((f) => `<tr><td>${escapeHtml(f.name)}</td><td>${escapeHtml(f.qty)}</td><td>${escapeHtml(f.rating)}</td></tr>`).join('');
    res.type('html').send(`<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Hello World - Apples</title>
<style>body{font-family:system-ui,sans-serif;max-width:640px;margin:48px auto;padding:0 16px;color:#222}
h1{font-size:2rem}.big{font-size:4rem;margin:8px 0}.apples{font-size:2rem;letter-spacing:4px;margin:0}table{border-collapse:collapse;margin-top:16px}
td,th{border:1px solid #ccc;padding:6px 12px;text-align:left}small{color:#777}</style></head>
<body>
<h1>Hello World &#127822;</h1>
<p>Number of apples in the database:</p>
<p class="big" id="apples-count">${escapeHtml(qty)}</p>
<p class="apples" aria-hidden="true">${'&#127822;'.repeat(Math.min(Number(qty) || 0, MAX_APPLE_ICONS))}</p>
<p>We have ${escapeHtml(qty)} apples :)</p>
<table><tr><th>Fruit</th><th>Qty</th><th>Rating</th></tr>${rows}</table>
<p><small>Served by container <code>${escapeHtml(os.hostname())}</code> via the load balancer</small></p>
</body></html>`);
  } catch (err) {
    res.status(500).send(`Database error: ${escapeHtml(err.message)}`);
  }
});

connectWithRetry().then(() => {
  const server = app.listen(PORT, () => console.log(`listening on :${PORT} as ${os.hostname()}`));
  const shutdown = () => server.close(() => client.close().finally(() => process.exit(0)));
  process.on('SIGTERM', shutdown);
  process.on('SIGINT', shutdown);
});
