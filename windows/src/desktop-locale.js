import {language,t as shared,localize as sharedLocalize} from '../../android/src/main/assets/locale.js';

const phrases={
 '上架日期':['上架日期','Release date','発売日','발매일'],
 '已保存到 %@':['已儲存至 %@','Saved to %@','%@ に保存しました','%@에 저장했습니다'],
 '已请求下载，请查看浏览器下载记录。':['已要求下載，請查看瀏覽器下載記錄。','Download requested. Check your browser downloads.','ダウンロードをリクエストしました。ブラウザーの履歴を確認してください。','다운로드를 요청했습니다. 브라우저의 다운로드 목록을 확인하세요.'],
 '导出失败，请检查目标文件夹的权限和剩余空间。':['匯出失敗，請檢查目標資料夾的權限和剩餘空間。','Export failed. Check the destination folder permissions and free space.','書き出しに失敗しました。保存先の権限と空き容量を確認してください。','내보내지 못했습니다. 대상 폴더의 권한과 여유 공간을 확인하세요.'],
 '内置音效':['內建音效','Built-in','標準の効果音','기본 효과음'],
 '入手价未记录':['入手價未記錄','No purchase price','購入価格未記録','구매가 미기록'],
 '目标价未记录':['目標價未記錄','No target price','目標価格未記録','목표가 미기록'],
 '尚未发布 Windows 正式安装包':['尚未發佈 Windows 正式安裝檔','No public Windows release yet','Windows 正式版はまだ公開されていません','공개된 Windows 정식 버전이 없습니다'],
 '正在下载并验证安装包…':['正在下載並驗證安裝檔…','Downloading and verifying…','ダウンロードして検証中…','다운로드 및 검증 중…'],
 '正在启动安装程序…':['正在啟動安裝程式…','Starting installer…','インストーラーを起動中…','설치 프로그램 시작 중…'],
 '在全部游戏中搜索':['在全部遊戲中搜尋','Search all games','すべてのゲームから検索','전체 게임에서 검색'],
 '缩小':['縮小','Zoom out','縮小','축소'],
 '放大':['放大','Zoom in','拡大','확대'],
 '平移':['平移','Pan','移動','이동'],
 '缩放':['縮放','Zoom','ズーム','확대/축소'],
 '选择':['選擇','Choose','選択','선택'],
 '无法使用这个音频文件。':['無法使用這個音訊檔。','This audio file could not be opened.','この音声ファイルを読み込めません。','이 음원 파일을 열 수 없습니다.'],
 '排序':['排序','Sort','並べ替え','정렬'],
 '实体版本':['實體版本','Physical edition','パッケージ版の種類','패키지 에디션'],
 '无法读取这份收藏备份。':['無法讀取這份收藏備份。','This backup could not be read.','このバックアップを読み込めません。','이 백업을 읽을 수 없습니다.'],
 '备份中的记录已全部在收藏或心愿单中。':['備份中的紀錄均已存在。','All records have already been imported.','すべての記録はすでに登録済みです。','모든 기록이 이미 등록되어 있습니다.']
};
const position=['zh-Hant','en','ja','ko'].indexOf(language);
export function t(key){const text=shared(key);return text!==key?text:phrases[key]?.[position]??key}
export function localize(){
  sharedLocalize();
  if(position<0)return;
  for(const node of document.querySelectorAll('[aria-label],[placeholder]')){
    for(const name of ['aria-label','placeholder'])if(node.hasAttribute(name))node.setAttribute(name,t(node.getAttribute(name)));
  }
  const walk=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT);
  while(walk.nextNode()){
    const node=walk.currentNode,key=node.data.trim();if(phrases[key])node.data=node.data.replace(key,t(key));
  }
}
