import {diagnostic} from '../../android/src/main/assets/diagnostics.js';
import {t} from './desktop-locale.js';

export function bindJsonExport(button, kind, filename, readJson) {
  const status = button.closest('section').querySelector('[role=status]');
  const event = kind === 'backup' ? 'backup.export' : 'diagnostics.export';
  button.onclick = async () => {
    button.disabled = true;
    status.hidden = true;
    status.textContent = '';
    try {
      const data = readJson();
      if (window.__TAURI_INTERNALS__) {
        const path = await window.__TAURI_INTERNALS__.invoke('save_json_export', {kind, data});
        diagnostic(event, {mode:'settings', result:path ? 'ok' : 'canceled'});
        if (!path) return;
        status.textContent = t('已保存到 %@').replace('%@', () => path);
      } else {
        const link = document.createElement('a');
        const url = URL.createObjectURL(new Blob([data], {type:'application/json'}));
        link.href = url;
        link.download = filename;
        link.click();
        setTimeout(() => URL.revokeObjectURL(url), 30000);
        status.textContent = t('已请求下载，请查看浏览器下载记录。');
      }
    } catch {
      diagnostic(event, {mode:'settings', result:'failed'});
      status.textContent = t('导出失败，请检查目标文件夹的权限和剩余空间。');
    } finally {
      button.disabled = false;
      status.hidden = !status.textContent;
    }
  };
}
