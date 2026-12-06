import {language, t} from './locale.js';
const version = VaultLibrary.version();
const button = document.getElementById('checkUpdate');
const note = document.getElementById('updateNote');
document.getElementById('appVersion').textContent = 'NS Vault ' + version;
const unpublished = {
  'zh-Hans':'尚未发布 iOS 安装包', 'zh-Hant':'尚未發佈 iOS 安裝檔',
  en:'No public iOS package yet', ja:'iOS 版はまだ公開されていません', ko:'공개된 iOS 설치 파일이 없습니다'
};
let releaseURL;
button.onclick = async () => {
  if (releaseURL) { VaultLibrary.openSource(releaseURL); return; }
  button.disabled = true;
  note.textContent = t('正在检测更新…');
  try {
    const endpoint = 'https://api.github.com/repos/GuLu-Mi/NSVault/releases';
    let newest;
    for (let page = 1; ; page++) {
      const response = await fetch(endpoint + '?per_page=100&page=' + page, {cache:'no-store'});
      if (!response.ok) throw Error('feed');
      const releases = await response.json();
      for (const item of releases) {
        const match = /^v(\d+\.\d+\.\d+)$/.exec(item.tag_name);
        if (!match || item.draft || item.prerelease) continue;
        const asset = 'NSVault-iOS-' + match[1] + '-arm64.ipa';
        if (!item.assets.some(a => a.name === asset && a.state === 'uploaded')) continue;
        if (!newest || match[1].localeCompare(newest, 'en', {numeric:true}) > 0) newest = match[1];
      }
      if (releases.length < 100) break;
    }
    if (!newest) note.textContent = unpublished[language] || unpublished.en;
    else if (newest.localeCompare(version,'en',{numeric:true}) <= 0) note.textContent = t('已是最新版本');
    else {
      releaseURL = 'https://github.com/GuLu-Mi/NSVault/releases/tag/v' + newest;
      note.textContent = t('发现新版本') + ' ' + newest;
      button.textContent = t('项目主页') + ' ↗';
    }
  } catch { note.textContent = t('无法检测更新，请检查网络后重试。'); }
  finally { button.disabled = false; }
};
