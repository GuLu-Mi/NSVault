import {t} from './desktop-locale.js';
export function setupUpdates() {
  const get = id => document.getElementById(id);
  const checkButton = get('checkUpdate'), note = get('updateNote'), prompt = get('updatePrompt');
  const invoke = window.__TAURI_INTERNALS__?.invoke.bind(window.__TAURI_INTERNALS__);
  let available, busy = false, pendingPrompt = false;

  function showPrompt() {
    if (pendingPrompt && !document.querySelector('dialog[open]')) {
      pendingPrompt = false;
      get('newVersion').textContent = t('发现新版本')+' '+available;
      prompt.showModal();
    }
  }
  document.addEventListener('close', showPrompt, true);
  function display(result) {
    available = result.state === 'available' ? result.version : null;
    checkButton.textContent = available ? t('更新至 %@').replace('%@',available) : t('检测更新');
    note.textContent = available ? t('发现新版本')+' '+available :
      result.state === 'current' ? t('已是最新版本') : t('尚未发布 Windows 正式安装包');
  }

  async function check(cold) {
    if (busy) return;
    busy = checkButton.disabled = true;
    if (!cold) note.textContent = t('正在检测更新…');
    try {
      const result = await invoke('check_update');
      sessionStorage.setItem('vault-update-result', JSON.stringify(result));
      display(result);
      pendingPrompt = cold && !!available;
      showPrompt();
    } catch {
      note.textContent = t('暂时无法检测更新，请重试。');
    } finally { busy = checkButton.disabled = false; }
  }

  async function install() {
    if (busy || !available) return;
    busy = checkButton.disabled = true;
    pendingPrompt = false;
    if (prompt.open) prompt.close();
    if (!get('settings').open) get('settings').showModal();
    note.textContent = t('正在下载并验证安装包…');
    try {
      await invoke('install_update', {version: available});
      note.textContent = t('正在启动安装程序…');
    } catch {
      note.textContent = t('下载或验证失败，请重试。');
      busy = checkButton.disabled = false;
    }
  }
  checkButton.onclick = () => available ? install() : check(false);
  prompt.querySelector('.dismiss-update').onclick = () => prompt.close();
  get('installUpdate').onclick = install;
  // Switching between collection and wishlist loads a new document in the same window.
  const lastCheck = sessionStorage.getItem('vault-update-result');
  if (invoke && lastCheck) display(JSON.parse(lastCheck));
  else if (invoke) check(true);
}
