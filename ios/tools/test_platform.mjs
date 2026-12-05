import assert from 'node:assert/strict';
import {test} from 'node:test';

const calls = [];
const initial = {records: [], revision: 7, preferences: {'vault-language': 'ja'}, sounds: {'open-card': '/old'}, version: '0.4.0', build: '1'};
globalThis.window = {
  webkit: {messageHandlers: {vault: {async postMessage(message) {
    calls.push(message);
    const result = {
      bootstrap: initial,
      'library.replace': {revision: message.payload.baseRevision + 1},
      'preferences.set': null,
      'documents.sounds': {'open-card': '/renewed'},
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
  await Promise.all([first.replace(rows), first.replace([])]);
  assert.deepEqual(calls.filter(call => call.op === 'library.replace').map(call => call.payload), [
    {baseRevision: 7, records: rows},
    {baseRevision: 8, records: []},
  ]);
  await first.setPreference('vault-theme', 'dark');
  assert.equal(first.getPreference('vault-theme'), 'dark');
  await assert.rejects(first.request('documents.importBackup'), {code: 'cancelled'});
  assert.equal(first.soundURL('open-card'), '/old');
  await first.refreshSounds();
  assert.equal(first.soundURL('open-card'), '/renewed');
  assert.ok(calls.every(call => call.v === 1 && typeof call.id === 'string'));
});
