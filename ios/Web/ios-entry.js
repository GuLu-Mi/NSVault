import {createPlatform} from './ios-platform.js';

async function start() {
  window.vaultPlatform = await createPlatform();
  await import('./app.js');
}

start().catch(error => {
  console.error('NS Vault startup', error?.code || error?.message);
  document.querySelector('#app').hidden = true;
  const errorPanel = document.createElement('main');
  errorPanel.className = 'ios-startup-error';
  errorPanel.setAttribute('role', 'alert');
  const message = document.createElement('p');
  const button = document.createElement('button');
  const locale = navigator.language;
  const language = /^zh/i.test(locale) ? (/TW|HK|MO|Hant/i.test(locale) ? 'zh-Hant' : 'zh-Hans') : locale.split('-')[0];
  [message.textContent, button.textContent] = ({
    'zh-Hans': ['无法读取收藏库。', '重试'], 'zh-Hant': ['無法讀取收藏庫。', '重試'],
    ja: ['コレクションを読み込めません。', '再試行'], ko: ['컬렉션을 읽을 수 없습니다.', '다시 시도'],
  })[language] || ['Could not load the collection.', 'Retry'];
  button.type = 'button';
  button.onclick = () => location.reload();
  errorPanel.append(message, button);
  document.body.append(errorPanel);
  button.focus();
});
