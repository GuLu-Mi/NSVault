import assert from 'node:assert/strict';
import {test} from 'node:test';

const calls = [];
const initial = {records: [], revision: 7, preferences: {'vault-language': 'ja'}, version: '0.4.0', build: '1'};
globalThis.window = {
  webkit: {messageHandlers: {vault: {async postMessage(message) {
    calls.push(message);
    const result = {
      bootstrap: initial,
      'library.replace': {revision: message.payload.baseRevision + 1},
      'preferences.set': null,
    };
    if (message.op === 'documents.importBackup') return {id: message.id, ok: false, code: 'cancelled'};
    return {id: message.id, ok: true, result: result[message.op]};
  }}}},
};

test('the iOS adapter bootstraps, serializes revision changes, and surfaces cancellation', async () => {
  const {createPlatform} = await import('../Web/ios-platform.js');
  const first = await createPlatform();
  assert.equal(first.getPreference('vault-language'), 'ja');
  const rows = [{id: 'distinct-record'}];
  await first.replace(rows);
  await first.replace([]);
  assert.deepEqual(calls.filter(call => call.op === 'library.replace').map(call => call.payload), [
    {baseRevision: 7, records: rows},
    {baseRevision: 8, records: []},
  ]);
  await first.setPreference('vault-theme', 'dark');
  assert.equal(first.getPreference('vault-theme'), 'dark');
  await assert.rejects(first.request('documents.importBackup'), {code: 'cancelled'});
  assert.ok(calls.every(call => call.v === 1 && typeof call.id === 'string'));
});
