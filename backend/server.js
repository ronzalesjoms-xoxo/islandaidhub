// Backend disabled: placeholder server.js
// This file intentionally logs a message and exits so the backend
// folder remains in the repo without running a server.
// Backend disabled: This file was kept as a placeholder after the local
// development Node/Express backend was intentionally disabled/removed.
// Running this file will simply log a message and exit.
});
// Backend disabled placeholder for Island AidHub
// This file intentionally exits so editors referencing the backend
// folder do not show execution errors. To enable a real backend,
// replace this file with a proper Node/Express server implementation.

console.log('Backend disabled for Island AidHub (placeholder server.js).');
process.exit(0);

app.put('/notifications/:id', (req, res) => {
  const db = readDb();
  const id = req.params.id;
  db.notifications = db.notifications || [];
  const idx = db.notifications.findIndex(x => x.id === id);
  if (idx === -1) return res.status(404).json({ error: 'Not found' });
  db.notifications[idx] = req.body;
  writeDb(db);
  res.json(db.notifications[idx]);
});

app.delete('/notifications/:id', (req, res) => {
  const db = readDb();
  const id = req.params.id;
  db.notifications = db.notifications || [];
  db.notifications = db.notifications.filter(x => x.id !== id);
  writeDb(db);
  res.json({ ok: true });
});

app.listen(PORT, () => {
  console.log(`Island AidHub backend running on http://localhost:${PORT}`);
});
