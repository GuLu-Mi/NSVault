// Injected only in the main document, before the mobile library starts.
(() => {
  function send(op, value = '') {
    window.webkit.messageHandlers.vault.postMessage({op, value});
  }
  function query(op, value = '') {
    return window.prompt('NSVault.' + op, value);
  }
  window.VaultLibrary = {
    read: () => query('read'),
    write: text => query('write', text) === 'ok',
    bundledAsset: path => window.webkit.messageHandlers.vaultAsset.postMessage(path),
    version: () => query('version'),
    soundURL: cue => query('sound', cue),
    chooseSound: cue => send('chooseSound', cue),
    resetSounds: () => send('resetSounds'),
    openSource: url => send('openSource', url),
    exportFile: text => send('export', text),
    exportDiagnostics: text => send('exportDiagnostics', text),
    importFile: () => send('import'),
    pickMedia: request => send('pickMedia', JSON.stringify(request)),
    albumURL: item => '/album-media/' + item.Game + '/' + item.Hash,
    setAppearance: dark => send('appearance', dark ? 'dark' : 'light'),
    entryReady: () => {
      document.documentElement.dataset.vaultReady = 'true';
      send('ready');
    },
  };
  window.VaultSync = {request: payload => send('sync', payload)};
  document.addEventListener('DOMContentLoaded', () => {
    document.documentElement.dataset.vaultPlatform = 'ios';
    document.querySelector('header')?.style.setProperty('touch-action', 'manipulation');
    let enabled;
    const update = () => {
      const next = !!document.querySelector('dialog[open], #detail:not([hidden]), #nav[hidden], #nav [aria-current="page"]:not([data-tab="shelf"])');
      if (enabled === next) return;
      enabled = next;
      send('backAvailable', String(next));
    };
    new MutationObserver(update).observe(document.body, {
      subtree: true, attributes: true, attributeFilter: ['open', 'hidden', 'aria-current']
    });
    update();
  });
})();
