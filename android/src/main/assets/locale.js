import {localJSON} from './local-json.js';

const supported=['zh-Hans','zh-Hant','en','ja','ko'];
const system=navigator.language;
const preferred=/^zh/i.test(system)?(/TW|HK|Hant|MO/i.test(system)?'zh-Hant':'zh-Hans'):system.split('-')[0];
export const language=localStorage.getItem('vault-language')||document.documentElement.dataset.defaultLanguage||(supported.includes(preferred)?preferred:'en');
export const defaultCurrency={'zh-Hans':'CNY','zh-Hant':'HKD',en:'USD',ja:'JPY',ko:'KRW'}[language];
const localeTables=(window.frameElement?.id==='calendar'?window.parent.vaultLocaleTables:null)??
 await localJSON(document.documentElement.dataset.localeFile||'locales.json');
if(window===window.top)window.vaultLocaleTables=localeTables;
const translations=localeTables[language]||{};
const labels={
 '磨损度预览':['磨損度預覽','Wear preview','摩耗プレビュー','마모 미리보기'],
 '磨损度':['磨損度','Wear','摩耗度','마모도'],
 '轻量横向滚动':["輕量橫向捲動", "Lightweight shelf scrolling", "軽量な横スクロール", "가벼운 가로 스크롤"],
 '未选择':["未選擇", "Not selected", "未選択", "선택 안 함"],
 '暂无发行资料':['暫無發行資料','Release details unavailable','発売情報なし','발매 정보 없음'],
 '清除日期':['清除日期','Clear date','日付をクリア','날짜 지우기'],
 '确认':['確認','Confirm','確定','확인'],
 '诊断日志':['診斷記錄','Diagnostics','診断ログ','진단 로그'],
 '导出诊断日志…':['匯出診斷記錄…','Export diagnostics…','診断ログを書き出す…','진단 로그 내보내기…'],
 '已导出诊断日志':['已匯出診斷記錄','Diagnostics exported','診断ログを書き出しました','진단 로그를 내보냈습니다'],
 '无法导出诊断日志':['無法匯出診斷記錄','Could not export diagnostics','診断ログを書き出せませんでした','진단 로그를 내보낼 수 없습니다'],
 '照片图库':['照片圖庫','Photo Library','写真ライブラリ','사진 보관함'],
 '拍照或录像':['拍照或錄影','Take Photo or Video','写真またはビデオを撮影','사진 또는 비디오 촬영'],
 '选取文件':['選取檔案','Choose Files','ファイルを選択','파일 선택'],
 '正在加载素材…':['正在載入素材…','Loading media…','メディアを読み込み中…','미디어 불러오는 중…'],
 '正在载入发售时间线…':['正在載入發售時間線…','Loading release timeline…','発売タイムラインを読み込み中…','발매 타임라인 불러오는 중…'],
 '发售时间线载入失败':['發售時間線載入失敗','Could not load the release timeline','発売タイムラインを読み込めませんでした','발매 타임라인을 불러오지 못했습니다'],
 '重试':['重試','Try again','再試行','다시 시도'],
 '选择日期':['選擇日期','Choose date','日付を選択','날짜 선택'],
 '实体版本':['實體版本','Physical edition','パッケージ版','패키지 에디션'],
 '选填，可自行填写':['選填，可自行填寫','Optional custom edition','任意の版名を入力','에디션 직접 입력 (선택)'],
 '选择已收录的包装版本':['選擇已收錄的實體版本','Choose a known edition','登録済みの版を選ぶ','등록된 에디션 선택'],
 '地区包装':['地區包裝','Regional packaging','地域別パッケージ','지역별 패키지'],
 '在全部游戏中搜索':['在全部遊戲中搜尋','Search all games','すべてのゲームから検索','전체 게임에서 검색'],
 '正在检测更新…':['正在檢查更新…','Checking for updates…','アップデートを確認中…','업데이트 확인 중…'],
 '尚未发布 Android 正式安装包':['尚未發佈 Android 正式安裝檔','No public Android release yet','Android 正式版はまだ公開されていません','공개된 Android 정식 버전이 없습니다'],
 '已是最新版本':['已是最新版本','You’re up to date','最新版です','최신 버전입니다'],
 '无法检测更新，请检查网络后重试。':['無法檢查更新，請檢查網路後重試。','Couldn’t check. Check your connection and try again.','通信状況を確認して再試行してください。','연결을 확인한 뒤 다시 시도해 주세요.'],
 '正在下载安装包…':['正在下載安裝檔…','Downloading update…','ダウンロード中…','다운로드 중…'],
 '正在验证安装包…':['正在驗證安裝檔…','Verifying update…','更新を検証中…','업데이트 검증 중…'],
 '下载或验证失败，请重试。':['下載或驗證失敗，請重試。','Download or verification failed. Try again.','ダウンロードまたは検証に失敗しました。','다운로드 또는 검증에 실패했습니다.'],
 '安装包已就绪':['安裝檔已就緒','Ready to install','インストールの準備ができました','설치 준비 완료'],
 '发现新版本':['發現新版本','Update available','新しいバージョンがあります','새 버전이 있습니다'],
 '稍后':['稍後','Later','後で','나중에'],
 '更新安装':['更新安裝','Install update','アップデートする','업데이트 설치'],
 '偏好设置':['偏好設定','Preferences','環境設定','환경설정'],
 '收藏备份':['收藏備份','Collection backup','コレクションのバックアップ','컬렉션 백업'],
 '跟随系统':['跟隨系統','System default','システム設定','시스템 설정'],'回到今天':['回到今天','Today','今日','오늘'],
 '卡带编号':['卡帶編號','Card number','カード番号','카드 번호'],'卡带类型':['卡帶類型','Card type','カードの種類','카드 종류'],
 '发售日期':['發售日期','Release date','発売日','발매일'],'国行版':['國行版','Mainland China','中国本土版','중국판'],
 '港台版':['港台版','Hong Kong / Taiwan','香港・台湾版','홍콩・대만판'],'世代':['世代','Generation','世代','세대'],
 '购买日期':['購買日期','Purchase date','購入日','구매일'],'购买渠道':['購買通路','Purchased from','購入先','구매처'],
 '请输入有效金额':['請輸入有效金額','Enter a valid amount','正しい金額を入力してください','올바른 금액을 입력하세요'],
 '请选择币种':['請選擇幣別','Select a currency','通貨を選択','통화를 선택하세요'],
 '保存失败，请检查设备剩余空间后重试。':['儲存失敗，請檢查裝置空間。','Save failed. Check available storage.','保存できませんでした。空き容量をご確認ください。','저장하지 못했습니다. 남은 공간을 확인하세요.'],
 '添加卡带':['新增卡帶','Add cartridge','カードを追加','카드 추가'],'发售地区':['發售地區','Release region','発売地域','발매 지역'],
 '选择年份和月份':['選擇年月','Choose year and month','年月を選択','연월 선택'],'上个月':['上個月','Previous month','前月','이전 달'],'下个月':['下個月','Next month','次月','다음 달'],
 '浏览收藏卡带':['瀏覽收藏卡帶','Browse collection','コレクションを閲覧','컬렉션 둘러보기'],'查看卡带详情':['查看卡帶詳情','View details','詳細を表示','상세 보기'],
 '可旋转的卡带模型':['可旋轉的卡帶模型','Rotatable cartridge','回転できるカード','회전 가능한 카드'],

 '返回':['返回','Back','戻る','뒤로'],'保存':['儲存','Save','保存','저장'],'选填':['選填','Optional','任意','선택 사항'],
 '卡带地区':['卡帶地區','Region','地域','지역'],'地区未记录':['地區未記錄','Region unspecified','地域未登録','지역 미지정'],
 '币种':['幣別','Currency','通貨','통화'],'搜索游戏名或简称':['搜尋名稱、別名或卡號','Name, alias or card number','名前・別名・カード番号','이름, 별명 또는 카드 번호'],
 '显示更多':['顯示更多','Show more','さらに表示','더 보기'],'转入收藏':['轉入收藏','Move to collection','コレクションに移動','컬렉션으로 이동'],
 '无匹配结果':['沒有相符結果','No matches','該当なし','검색 결과 없음'],'操作音效':['操作音效','Interface sounds','操作音','효과음'],
 '匹配的卡带':['相符的卡帶','Matching cartridges','検索結果','검색 결과'],'选择年份':['選擇年份','Choose year','年を選択','연도 선택'],
 '选择月份':['選擇月份','Choose month','月を選択','월 선택'],'下一个发售日':['下個發售日','Next release day','次の発売日','다음 발매일'],
 '上一个发售日':['上個發售日','Previous release day','前の発売日','이전 발매일'],'暂无发售记录':['暫無發售紀錄','No releases on this day','この日の発売情報はありません','이 날짜의 발매 정보 없음'],
 '记录收藏':['記錄收藏','Add to collection','コレクションに追加','컬렉션에 추가'],'移除':['移除','Remove','削除','삭제'],
 '单指拖动看背面 · 双击回正':['單指拖動看背面 · 點兩下復位','Drag to rotate · Double tap to reset','ドラッグで回転 · ダブルタップでリセット','드래그하여 회전 · 두 번 탭하여 초기화'],
 '当前设备显示卡带正面':['此裝置顯示卡帶正面','Front view on this device','この端末では正面を表示','이 기기에서는 앞면만 표시'],
 '正在载入模型…':['正在載入模型…','Loading model…','モデルを読み込み中…','모델 불러오는 중…'],
 '点击＋添加卡带':['點選＋加入卡帶','Tap + to add a cartridge','＋でカードを追加','＋로 카드 추가'],
 '数字为发售版本数 · 颜色越深，当日发售越集中':['數字代表發售版本數，顏色越深數量越多','Darker dates have more releases','色が濃い日ほど発売数が多くなります','색이 진할수록 발매 수가 많습니다'],
 '已导出收藏备份':['已匯出收藏備份','Backup exported','エクスポート完了','백업 내보냄'],'读写备份失败':['讀寫備份失敗','Could not read or write backup','バックアップの読み書きに失敗','백업 읽기 또는 쓰기 실패'],
 '新增记录':['新增紀錄','Records to add','追加件数','추가할 기록'],'合并导入':['合併匯入','Merge backup','統合して読み込む','병합하여 가져오기'],
 '记录数':['紀錄數','Records','件数','기록 수'],'版本数':['版本數','Editions','版数','버전 수'],'搜索':['搜尋','Search','検索','검색'],
 '全部世代':['全部世代','All generations','すべての世代','모든 세대'],'未收录':['未收錄','Unknown','未登録','미등록'],
 '搜索游戏、别名或卡号':['搜尋遊戲、別名或卡號','Name, alias or card number','名前・別名・カード番号','이름, 별명 또는 카드 번호']
};
export const t=key=>translations[key]??labels[key]?.[['zh-Hant','en','ja','ko'].indexOf(language)]??key;
export const gameTitle=r=>r.titles?.[language]||(/^zh/.test(language)?r.name:r.english);
export function localize(root=document.body){
 document.documentElement.lang=language;
 const walk=document.createTreeWalker(root,NodeFilter.SHOW_TEXT);
 while(walk.nextNode()){
  const node=walk.currentNode,key=node.data.trim();
  if(key&&t(key)!==key)node.data=node.data.replace(key,t(key));
 }
 for(const elem of root.querySelectorAll('[aria-label],[placeholder]'))for(const attr of ['aria-label','placeholder']){
  if(elem.hasAttribute(attr))elem.setAttribute(attr,t(elem.getAttribute(attr)));
 }
}
