let nextID = 0;

export async function request(op, payload = {}) {
  const id = String(++nextID);
  const handler = window.webkit?.messageHandlers?.vault;
  if (!handler) throw Object.assign(new Error('Native bridge unavailable'), {code: 'unavailable'});
  const reply = await handler.postMessage({v: 1, id, op, payload});
  if (reply?.id !== id || typeof reply.ok !== 'boolean') throw new Error('Invalid native reply');
  if (!reply.ok) throw Object.assign(new Error(reply.code || 'Native operation failed'), {code: reply.code});
  return reply.result;
}

export async function createPlatform() {
  const initial = await request('bootstrap');
  if (!Array.isArray(initial?.records) || !Number.isSafeInteger(initial.revision)) {
    throw new Error('Invalid native library');
  }
  let revision = initial.revision;
  const preferences = {...initial.preferences};
  let sounds = {...initial.sounds};
  let write = Promise.resolve();
  return {
    native: true,
    initial,
    get revision() { return revision; },
    request,
    getPreference: key => preferences[key] == null ? null : String(preferences[key]),
    async setPreference(key, value) {
      await request('preferences.set', {key, value: String(value)});
      preferences[key] = String(value);
    },
    refresh: async () => {
      const current = await request('bootstrap');
      if (!Array.isArray(current?.records) || !Number.isSafeInteger(current.revision)) throw new Error('Invalid native library');
      revision = current.revision;
      return current.records;
    },
    replace(records) {
      const task = write.then(async () => {
        const committed = await request('library.replace', {baseRevision: revision, records});
        if (!Number.isSafeInteger(committed?.revision)) throw new Error('Invalid library revision');
        revision = committed.revision;
        return true;
      });
      write = task.catch(() => {});
      return task;
    },
    soundURL: name => sounds[name],
    async chooseSound(name) {
      const result = await request('documents.pickSound', {name});
      sounds[name] = result.url;
    },
    async resetSounds() {
      await request('documents.resetSounds');
      sounds = {};
    },
    async entryReady() {
      const pending = await request('links.ready');
      if (typeof pending === 'string' && pending) window.receiveEntryLink(pending);
    },
  };
}
