# 实体卡目录

本次快照日期为 2026-12-01。采用 NSCollectors 的两张多地区发行表，以有发行日期的实体游戏卡及游戏钥匙卡为范围。共导入 11,379 条地区发行记录，整理为 4,500 个游戏条目、4,610 个游戏和世代组合。其中 NS1 有 4,342 个条目，NS2 有 268 个，两代重合 110 个。NS1 表计入 10,376 条地区发行记录，NS2 表计入 416 条 Game Card 和 587 条 Game-Key Card 地区发行记录，排除 41 条 Code in a Box。目录按来源表的主标题合并地区，同一作品在表中单列的合集及特别版可能各占一个条目。

- [Switch 实体发行总表，Physical Release Master](https://docs.google.com/spreadsheets/d/1FNyvbbU64Pb9lheg28gC_5fMalIYJ0aD763T7M1QqF0/edit)
- [Switch 2 实体发行总表，Switch 2 Release Details](https://docs.google.com/spreadsheets/d/1LEIJUOanvkKq9kv1fSOnD40GdE1Jt5LzSYsg8yAPmb8/edit)

收藏地区和卡上印刷的地区码是独立字段。发行表将港台市场合记为 CHT；应用保留用户选的港版或台版，查询这组发行记录。同一市场有多种卡号时可按实卡选择。未知部分用 X 表示。资料按日期截取，可能遗漏散发或新发行的卡。

图像匹配使用游戏名、其他地区发行名和可用的产品编号。美术来自游戏与发行商官网、任天堂商店、实体商品页和游戏资料库。部分特别版沿用同作美术；部分合集用所含作品的画面组合。每个版本的素材来源可查 art-sources.json。原先七款继续使用 assets 中的手调封面和插画。《马力欧卡丁车8 豪华版》《任天堂明星大乱斗 特别版》、《宝可梦 朱》以及二代卡《Pokémon Pokopia》《卡比的驭天飞行者》《宝可梦传说 Z-A》的同人贴纸位于 fan-art，源矢量插画位于 artwork/illustrations。本批追加《超级马力欧兄弟 惊奇》《路易吉洋馆3》《斯普拉遁3》《星之卡比 探索发现》，其中《惊奇》和《探索发现》的二代版也可使用对应插画。本轮另增《丝之歌》《织梦岛》《宝可梦 剑》《空洞骑士》《皮克敏4》《超级马力欧派对》《我的世界》《健身环大冒险》的独立插画，对应目录中的 11 个世代版本。此后追加《星际火狐》《斯普拉遁 涂击队》《耀西与不可思议的图鉴》《马力欧网球 狂热》《密特罗德 究极4》《哈迪斯 II》《最终幻想VII 重制版》《索尼克赛车 交叉世界》《勇者斗恶龙VII Reimagined》《迷失》的二代卡插画。本批新增六款 NS2 同人插画：《潜水员戴夫》《生化危机 村庄》《杀手 暗杀世界》《魔法气泡 俄罗斯方块2S》《如龙0 导演剪辑版》《女神异闻录3 Reload》。该批无字插画存于 artwork/illustrations 下的 SVG，由 render_fan_samples.py 导出贴纸底图，应用根据当前语言绘制双语标题。本批另外新增 《从前从前有个块魂》、《吃豆人世界2》、《超级炸弹人合集》、《拓麻歌子广场》、《凯蒂猫岛屿冒险》、《海绵宝宝 海洋巨头之乱》、《索尼克×夏特 世代重启》、《勇者斗恶龙 I & II》、《夺宝奇兵 古老之圈》、《街头霸王6》、《小小梦魇2》、《双点博物馆》 的 NS2 同人插画。其他游戏在同人模式下使用各自的普通封面。新版普通贴纸从可用原始美术重新采样；老格式资源读取左半张普通贴纸。卡壳与所选版本的编号在桌面端合成。

content-bounds.json 记录已合成普通贴纸中清晰主画面的上下像素坐标，下界不含在内。平铺取清晰主画面等比铺满卡面，超出贴纸的边缘会裁切。蒙层显示完整构图，用模糊背景填边。陈列架、详情和心愿单共用这两种显示规则。原生比例的同人插画直接铺满。

## 多语言游戏名

每个条目以原有游戏 ID 关联收藏和世代版本。games.json 的 titles 使用 en、zh-Hans、zh-Hant、ja 和 ko，searchNames 保存其他写法。缺少目标语言名称时，界面使用目录原名。页面设置中的应用语言同时控制界面文案、游戏名称和搜索排序。英文目录包含部分作品的罗马字原名。

import_game_titles.py 接受四份 [TitleDB 地区标题](https://github.com/blawar/titledb)（US.en、HK.zh、JP.ja、KR.ko）、日本任天堂商品 XML 和 [Wikidata](https://www.wikidata.org/) 的 Switch 平台多语言标签。按唯一名称或已核对的日版卡号关联，存在相互冲突的地区标题时跳过该项。简繁转换用于补齐字形，title-overrides.json 保留地区译名和人工核实的副标题。series-aliases.json 补充系列简称，检索常见译名时仍能保留各个版本的区别。

《时之笛》的地区标题可核对[任天堂香港](https://www.nintendo.com/hk/games/switch2/aa9ja/index.html)、[任天堂日本](https://www.nintendo.com/jp/games/switch2/aa9ja/index.html)和[任天堂韩国](https://www.nintendo.com/kr/news/article/iloZeL436N61v4w8jNfRf)。日版《鬼武者 Way of the Sword》的名称和卡型见[卡普空商品页](https://www.e-capcom.com/shop/g/gC00009648/)。

日、韩名称补录会对照完整地区名称和卡面商品编号。韩国名称另参考[韩国任天堂游戏目录](https://www.nintendo.com/kr/software/switch)和[二代目录](https://www.nintendo.com/kr/games/switch2/index.html)，日本二代名称参考[日本任天堂游戏目录](https://www.nintendo.com/jp/games/switch2/index.html)。少量地区别名来自 [LaunchBox 的 Switch 游戏资料](https://gamesdb.launchbox-app.com/)。同一编号可能随实体合集一起发行，匹配时需保留合集及特殊版的区分。运行导入器时可用 `--fill-missing` 保留现有标题，用 `--ko-products` 传入韩国官网的商品记录。

## 2026-12-02 目录去重

在最初的 4,500 个条目中，按同世代卡号、去掉地区尾码的产品编号、相近编号以及多语言标题查找候选，再核对标题、收录内容和市场。已归并 10 对地区异名或误拼条目，现有 4,490 个目录条目和 4,600 个世代版本。发行资料未列出卡号的地区可能还有重复。卡号也可能随合集中的单张卡一起出现，不能单凭编号合并普通版、合集或增补版。

《斯普拉遁3＋扩充票》的澳版和日版在发行表中分列为 Splatoon 3 + Expansion Pass 和 Splatoon 3 Bundle (Game + Expansion Pass)。两者的卡面产品段都是 AV5JG。日版卡号 LA-H-AV5JG-JPN 和澳版卡号 LA-H-AV5JG-AUS 均来自发行表的对应地区记录。普通版的日版卡面产品段为 AV5JA。[任天堂日本商品信息](https://www.nintendo.com/jp/switch/av5ja/products/soft.html)

另归并 Homicipher、Hello Kitty and Friends: Freeze Tag Party、Bakeru、Illusion of Itehari、Otome Daoshi、Neptunia Game Maker R:Evolution、三国志14 威力加强版、Path of Mystery 和 Touch Detective 3 完整合集的地区条目。games.json 的 legacyIDs 保留每个合并前的 ID。应用加载收藏和导入旧备份时仅转换其目录引用，每张实物的收藏 ID 和购买资料独立保留。

## 2026-12-02 全目录复核（0.46）

复核对象是桌面应用内的 4,490 个目录 ID。打包目录与项目内的 games.json 逐字节一致。按导入时的地区、日期和介质条件重读两张原始发行表，11,379 行全部可追溯到现有条目，每个条目都有来源行。NS1 有 4,332 项，NS2 有 268 项，其中 110 项已共用游戏 ID。搜索框统计两代 ID 的并集，合计 4,332 + 268 − 110 = 4,490。同一条目发行到多个地区时只计一次。

逐项比较各语言标题、来源表的地区名、世代、完整印刷编号及其产品段，并以近似拼写、版本后缀和外部地区别名查找遗漏。将各规则结果取并集得到 615 对候选，其中包括大量编号相近的续作和合集。共有 193 个游戏世代版本在全部已收录地区都缺少印刷编号（NS1 有 123 个，NS2 有 70 个）。下表只列能用发行商资料核实的同作关系，候选总数不能用来推算要删除的条目数。

| 同一作品在目录中的写法 | 为什么重复出现在作品列表 | 核对依据 |
| --- | --- | --- |
| Gradius Origins / Gradius Origin Collection | 美、日各有一个 NS1 条目。两地各收录相同的 7 款街机游戏、18 个版本。 | [科乐美美国](https://www.konami.com/games/gradius/us/en/) · [科乐美日本](https://www.konami.com/games/gradius/jp/ja/) |
| Double Dragon & Kunio-Kun: Retro Brawler Bundle / Kunio-kun: The World Classics Collection | NS1 美版用“双截龙＋热血”命名，日版使用“热血世界经典合集”；两者都是收录 18 款游戏的合集。 | [北美商品页](https://www.nintendo.com/us/store/products/double-dragon-and-kunio-kun-retro-brawler-bundle-switch/) · [日本发行商](https://www.kuniokun.jp/the_world/) |
| Disgaea Mayhem: Deluxe Edition / Makaism: Frenzy of the Netherworld | 欧美版与亚洲版各占一项，两个条目下各有 NS1 和 NS2。美版豪华包装及各地区印刷编号仍有收藏价值。 | [NIS America](https://www.nisamerica.com/disgaea-mayhem/) · [日本一](https://nippon1.jp/consumer/makaism/) |
| Gunvolt Chronicles: Luminous Avenger iX 1+2 Dual Collection | 两个条目现在显示完全相同的英文名。原始二代表把 Luminous 和 Collection 都拼错了，纠正显示名后仍沿用两个 ID。 | [Inti Creates 两代实体版](https://gunvolt.com/XDC/jp/product/) |
| Culdcept Begins | 二代标题中的 Nintendo Switch 2 Edition 后面还带连字符，导入时未能和一代归到一起。 | [游戏官网](https://www.culdcept.com/series/culdcept_begins/) |
| R-Type Tactics I · II Cosmos / R-Type Tactics I & II Cosmos | 一代在两个数字间用间隔号，二代用 &。日版一代是游戏卡，二代是钥匙卡，各有卡号。 | [Granzella 实体商品页](https://rtypetactics.com/ja/products.html) |
| Xenoblade Chronicles X / Xenoblade Chronicles X: Definitive Edition | 两个 Switch 世代都是《异度神剑X 终极版》。一代目录主标题漏了 Definitive Edition。 | [任天堂一代商品页](https://www.nintendo.com/us/store/products/xenoblade-chronicles-x-definitive-edition-121320/) · [二代商品页](https://www.nintendo.com/en-gb/Games/Nintendo-Switch-2-Edition/Xenoblade-Chronicles-X-Definitive-Edition-Nintendo-Switch-2-Edition-3026104.html) |
| Run for Money: Hunters VS Runners! / Run for Money: Hunter VS Runner! | 一代和二代对同一个日文标题用了不同的英文翻译，复数和后半句都有差别。官网在同一页面列出两个世代，注明二代为钥匙卡。 | [D3 Publisher](https://www.d3p.co.jp/tosochu/) |

**卡号和包装也影响判断。** 全库有四个完整印刷编号分别出现在两个游戏 ID 下。其中三组的目录记录分别涉及 Oddworld Anthology、《蜡笔小新》双作套装、The Smurftastic Collection 与其中一款独立发行的游戏。第四组是波洛的 The First Cases 与 The London Case，来源表把 LA-H-BBEHA-EUR 同时列在两款游戏的澳版下，澳版实卡归属待核。另有 40 对条目去掉常见版本后缀后同名，含限定包装、增补内容和不同世代。例如《符文工房5》目录分列普通版、限定版和美版 Earthmate Edition，统计作品时可归在一起，登记实物时仍需区分版本。

**还有把不同作品挂在一起的情况。** Cuddly Forest Friends 的欧美记录对应日本 2020 年发行的《げっし〜ず 森の小さななかまたち》，游戏内容是照顾小动物、培育幸福树，日版产品段为 AXCMA。目录中已有这一日版的单独条目。与此同时，Cuddly Forest Friends 名下的日本发行记录却写着 A724A，对应 2022 年另一款以建设村庄为主题的作品。这里应分别归还两个日版的名称和编号，直接合并两行会掩盖错配。[欧美版介绍](https://www.aksysgames.com/cuddlyforest/) · [日本发行商 AXCMA 商品页](https://columbia.jp/prod-info/HAC-P-AXCMA-JPN/) · [日本发行商 A724A 商品页](https://columbia.jp/prod-info/HAC-P-A724A-JPN/)

**数量级交叉核对。** 任天堂日本的一代旧目录中，2017-03-03 至 2025-04-17 有 1,473 个不同标题标记为 pkg_dl（有包装版及下载版）。另外，任天堂英区商店数据中，同时标为有实体版、平台包含 nintendoswitch_gamecard 的有 1,347 个不同标题。这两个地区有重叠。以上数字用于验证发行规模，不能直接相加或充当全球不同卡带总数。本次为核查记录，0.46 的应用目录和收藏数据均未变更。[任天堂日本目录数据](https://www.nintendo.co.jp/data/software/xml/switch.xml) · [任天堂英区商店数据](https://search.nintendo-europe.com/en/select?q=%2A&fq=type%3AGAME%20AND%20system_type%3Anintendoswitch%2A%20AND%20physical_version_b%3Atrue&fl=title%2Csystem_type&rows=1500&wt=json)

## 0.47 合并结果与四十对版本复核

以 0.46 的 4,490 个目录条目为基准。上表八组共减少八项，本轮四十对中另确认两组；Cuddly Forest Friends 收回日版 AXCMA 并拆出独立的村庄游戏 A724A，一进一出。更新后的目录有 4,480 项，NS1 占 4,328 项，NS2 占 267 项，其中 115 项同时支持两个世代。作品的地区和世代合并展示，独立发行的增补版和限定包装可继续登记。

下列比较沿用上轮的候选顺序。四十对中，四对已归并，其中两对与先前八组重叠。另三十六对保留各自的发行版本。部分作品有三个版本，表中列出两两比较。卡号栏取自上文所列 NSCollectors 来源表，表示目录记录的实体印刷差异。

| 序号 | 版本 A | 版本 B | 处理 | 核对依据 |
| --- | --- | --- | --- | --- |
| 1 | Atari 50: The Anniversary Celebration Expanded Edition | Atari 50: The Anniversary Celebration | 分别保留 | 两张来源记录同为 NS1 USA 发行，分别列作 LA-H-A85DB-USA 和 LA-H-A85DA-USA。 |
| 2 | BlazBlue Cross Tag Battle Special Edition | BlazBlue Cross Tag Battle | 分别保留 | 两张来源记录同为 NS1 JPN 发行，分别列作 LA-H-AK4CJ-JPN 和 LA-H-AK4CA-JPN。 |
| 3 | Bluey's Happy Snaps: Deluxe Edition | Bluey’s Happy Snaps | 合并 | NS1 与 NS2 在美、欧、澳三个市场的来源行均写作 Deluxe Edition；二代主标题省略了后缀。保留每代卡型，日版包装沿用来源标注。[发行商商品说明](https://www.gameloft.com/newsroom/blueys-happy-snaps-release-date-preorders-open) |
| 4 | Bratz: Flaunt Your Fashion | Bratz: Flaunt Your Fashion - Complete Edition | 分别保留 | 两张来源记录同为 NS1 USA 发行，分别列作 LA-H-A8BJA-USA 和 LA-H-A8BJB-USA。 |
| 5 | Cult of the Lamb | Cult of the Lamb - Definitive Edition | 分别保留 | 两张来源记录同为 NS1 USA 发行，分别列作 LA-H-A6YYA-USA 和 LA-H-A6YYX-USA。 |
| 6 | Darius Cozmic Collection: Special Edition | Darius Cozmic Collection | 分别保留 | 两张来源记录同为 NS1 JPN 发行，分别列作 LA-H-ARC4B-JPN 和 LA-H-ARC4A-JPN。 |
| 7 | Dave The Diver Anniversary Edition | Dave the Diver - Complete Edition | 分别保留 | 一代周年版和二代完整版的收录内容不同，后者包括 In the Jungle 等扩展。[发行商版本对照](https://www.arcsystemworks.jp/dtd/) |
| 8 | Dead by Daylight | Dead by Daylight Ultimate Edition | 分别保留 | 两张来源记录同为 NS1 JPN 发行，分别列作 LA-H-ASR5A-JPN 和 LA-H-ASR5N-JPN。 |
| 9 | Dredge - Complete Edition | Dredge | 分别保留 | 两张来源记录同为 NS1 USA 发行，分别列作 LA-H-A7GJM-USA 和 LA-H-A7GJA-USA。 |
| 10 | Farming Simulator: Signature Edition | Farming Simulator - Nintendo Switch Edition | 分别保留 | Signature Edition 以 Farming Simulator 25 为基础，一代的 Nintendo Switch Edition 是更早发售的系列作品。[GIANTS 产品说明](https://giants-software.com/news.php?show=news-88) |
| 11 | Flåklypa Grand Prix Anniversary Edition | Flåklypa Grand Prix | 分别保留 | 两张来源记录同为 NS1 EUR 发行，分别列作 LA-H-BM9BA-EUR 和 LA-H-A5AQA-EUR。 |
| 12 | G.I. Joe: Operation Blackout | G.I. Joe: Operation Blackout Gold Edition | 分别保留 | 两张来源记录同为 NS1 USA 发行，分别列作 LA-H-AWWQA-USA 和 LA-H-AWWQD-USA。 |
| 13 | Gear.Club Unlimited 2 Definitive Edition | Gear.Club Unlimited 2 | 分别保留 | 两张来源记录同为 NS1 USA 发行，分别列作 LA-H-AP6TM-USA 和 LA-H-AP6TA-USA。 |
| 14 | Gear.Club Unlimited 2 Ultimate Edition | Gear.Club Unlimited 2 Definitive Edition | 合并 | 两地完整版均收录保时捷系列、勒芒耐力赛和追加车辆；日版保留 Ultimate Edition 包装名及 AP6TL 卡号，普通版单列。[日本发行商](https://3goo.co.jp/product/gear-club-unlimited2-ultimateedition/) · [欧美版](https://www.nintendo.com/en-gb/Games/Nintendo-Switch-games/Gear-Club-Unlimited-2-Definitive-Edition-2083692.html) |
| 15 | Gear.Club Unlimited 2 Ultimate Edition | Gear.Club Unlimited 2 | 分别保留 | 两张来源记录同为 NS1 JPN 发行，分别列作 LA-H-AP6TL-JPN 和 LA-H-AP6TB-JPN。 |
| 16 | Gunvolt Chronicles: Luminous Avenger iX 1+2 Dual Collection | Gunvolt Chronicles: Luminous Avenger iX 1+2 Dual Collection | 合并 | 已计入先前八组。两代同一合集，来源表二代主标题拼错了两个英文单词。[发行商](https://gunvolt.com/XDC/jp/product/) |
| 17 | Human: Fall Flat | Human: Fall Flat Anniversary Edition | 分别保留 | 两张来源记录同为 NS1 EUR 发行，分别列作 LA-H-AFJWA-EUR 和 LA-H-AFJWA-EUR1。 |
| 18 | My Friend Peppa Pig - Complete Edition | My Friend Peppa Pig | 分别保留 | 两张来源记录同为 NS1 USA 发行，分别列作 LA-H-A3SHC-USA 和 LA-H-A3SHA-USA。 |
| 19 | One Piece: Pirate Warriors 4 Deluxe Edition | One Piece: Pirate Warriors 4 | 分别保留 | 两张来源记录同为 NS1 JPN 发行，分别列作 LA-H-ATLZG-JPN 和 LA-H-ATLZA-JPN。 |
| 20 | Paw Patrol: Grand Prix | Paw Patrol: Grand Prix - Complete Edition | 分别保留 | 两张来源记录同为 NS1 EUR 发行，分别列作 LA-H-A6NBA-EUR 和 LA-H-A6NBE-EUR。 |
| 21 | Potion Permit | Potion Permit Complete Edition | 分别保留 | 两张来源记录同为 NS1 EUR 发行，分别列作 LA-H-A2HEA-EUR 和 LA-H-BGXBA-EUR。 |
| 22 | Power Rangers: Battle for the Grid - Collector's Edition | Power Rangers Battle for the Grid | 分别保留 | 两张来源记录同为 NS1 USA 发行，分别列作 LA-H-AS39D-USA1 和 LA-H-AS39D-USA。 |
| 23 | River City Girls Complete Edition | River City Girls | 分别保留 | 两张来源记录同为 NS1 CHT 发行，分别列作 LA-H-BNQWA-ASI 和 LA-H-ATVQB-CHT。 |
| 24 | Rocket League Collector's Edition | Rocket League Ultimate Edition | 分别保留 | 两张来源记录同为 NS1 USA 发行，分别列作 LA-H-ADMMA-USA 和 LA-H-ADMMC-USA。 |
| 25 | Rune Factory 3 Special: Limited Edition | Rune Factory 3 Special | 分别保留 | 两张来源记录同为 NS1 EUR 发行，分别列作 LA-H-A74QR-EUR 和 LA-H-A74QC-EUR。 |
| 26 | Rune Factory 5: Limited Edition | Rune Factory 5 | 分别保留 | 两张来源记录同为 NS1 EUR 发行，分别列作 LA-H-AYF3J-EUR 和 LA-H-AYF3C-EUR。 |
| 27 | Rune Factory: Guardians of Azuma - Limited Edition | Rune Factory: Guardians of Azuma | 分别保留 | 两张来源记录同为 NS1 EUR 发行，分别列作 LA-H-BEWEE-EUR 和 LA-H-BEWEC-EUR。 |
| 28 | Snoopy & The Great Mystery Club | Snoopy & The Great Mystery Club Deluxe Edition | 分别保留 | 普通版有独立实体发行，豪华版包含本篇以外的装扮等内容。[一代发行公告](https://www.gamespress.com/ja-JP/Snoopy-The-Great-Mystery-Club-Out-Now-on-Video-Game-Consoles-PC) · [任天堂豪华版](https://www.nintendo.com/us/store/products/snoopy-and-the-great-mystery-club-deluxe-edition-switch-2/) |
| 29 | Sonic Frontiers | Sonic Frontiers - Definitive Edition | 分别保留 | 二代 Definitive Edition 收录额外内容，世嘉独立发行了该版本。[世嘉商品说明](https://asia.sega.com/SonicFrontiers/en/switch2/) |
| 30 | Streets of Rage 4 | Streets of Rage 4 - Anniversary Edition | 分别保留 | 两张来源记录同为 NS1 USA 发行，分别列作 LA-H-AWGWA-USA 和 LA-H-AWGWF-USA。 |
| 31 | Teenage Mutant Ninja Turtles: Shredder's Revenge | Teenage Mutant Ninja Turtles: Shredder's Revenge - Ultimate Edition | 分别保留 | 两张来源记录同为 NS1 JPN 发行，分别列作 LA-H-A3UVA-JPN 和 LA-H-A3UVP-JPN。 |
| 32 | Teenage Mutant Ninja Turtles: Shredder's Revenge | Teenage Mutant Ninja Turtles: Shredder's Revenge - Anniversary Edition | 分别保留 | 两张来源记录同为 NS1 JPN 发行，分别列作 LA-H-A3UVA-JPN 和 LA-H-A3UVL-JPN。 |
| 33 | Teenage Mutant Ninja Turtles: Shredder's Revenge - Ultimate Edition | Teenage Mutant Ninja Turtles: Shredder's Revenge - Anniversary Edition | 分别保留 | 两张来源记录同为 NS1 JPN 发行，分别列作 LA-H-A3UVP-JPN 和 LA-H-A3UVL-JPN。 |
| 34 | Teenage Mutant Ninja Turtles: Splintered Fate Legendary Edition | Teenage Mutant Ninja Turtles: Splintered Fate Deluxe Edition | 分别保留 | 发行商将二代实体商品单列为 Legendary Edition，和一代 Deluxe Edition 分开登记。[开发商发行说明](https://superevilmegacorp.com/news/celebrating-the-present-of-tmnt-splintered-fate-and-looking-forward-to-the-future/) |
| 35 | The Witcher 3: Wild Hunt | The Witcher 3: Wild Hunt Complete Edition | 分别保留 | 两张来源记录同为 NS1 EUR 发行，分别列作 LA-H-AY8KA-EUR 和 LA-H-AURVC-EUR。 |
| 36 | Tokimeki Memorial ~Forever with You~ Emotional | Tokimeki Memorial ~Forever with You~ Emotional Deluxe Edition | 分别保留 | 两张来源记录同为 NS1 JPN 发行，分别列作 LA-H-BFPPA-JPN 和 LA-H-BFPPC-JPN。 |
| 37 | Touhou Danmaku Kagura Phantasia Lost | Touhou Danmaku Kagura Phantasia Lost: Limited Edition | 分别保留 | 两张来源记录同为 NS1 JPN 发行，分别列作 LA-H-BHS9A-JPN 和 LA-H-BHS9B-JPN。 |
| 38 | Valkyria Chronicles 4 Complete Edition | Valkyria Chronicles 4 | 分别保留 | 两张来源记录同为 NS1 USA 发行，分别列作 LA-H-APSBF-USA 和 LA-H-APSBB-USA。 |
| 39 | Windstorm: Start of a Great Friendship | Windstorm: Start of a Great Friendship Gold Edition | 分别保留 | 两张来源记录同为 NS1 EUR 发行，分别列作 LA-H-AJUKA-EUR 和 LA-H-AJUKB-EUR。 |
| 40 | Xenoblade Chronicles X | Xenoblade Chronicles X: Definitive Edition | 合并 | 已计入先前八组。Switch 一代商品本身就是 Definitive Edition，目录一代主标题漏写了副标题。[任天堂商品说明](https://www.nintendo.com/us/store/products/xenoblade-chronicles-x-definitive-edition-nintendo-switch-2-edition-switch-2/) |

## 实体发售时间线

截至 2026-12-03，release-dates.json 按目录游戏、世代和发行地区记录 11,326 个日期，覆盖 4,482 款游戏的 4,600 个世代版本。同地区多次发行取最早收录日期。日期来自上列 NSCollectors 一代、二代实体发行表，发行商补充记录带独立来源链接。待定日期和明显的占位值不进入日期轴。Super Puzzle Pack 2 在来源表中名为 Super Puzzle Pack 2 + 1，按欧美实卡编号 BAP3A 对应。

### 实体发行版本

`physical-editions.json` 按游戏 ID 和世代记录可选包装名称、搜索别名及发行商商品页。Switch《蔚蓝》的四个选项分别来自 [Limited Run #23 普通版](https://limitedrungames.com/products/switch-limited-run-23-celeste-preorder)、[Limited Run #23 收藏版](https://limitedrungames.com/products/switch-limited-run-23-celeste-collectors-edition-preorder)、[Fangamer 标准版](https://www.fangamer.com/products/celeste-physical-game)及 [Fangamer 豪华版](https://www.fangamer.com/products/celeste-deluxe-edition-game)。Limited Run 普通版的商品标题为 “Switch Limited Run #23: Celeste”，选项中标作 Standard Edition 以区分收藏版。这里的 #23 为 Limited Run 的发行系列编号。卡面编号仍按已有地区数据或用户录入保存。


截至 2026-12-05，发行商商品页核实了 805 个包装选项，其中 603 个有对应市场的证据。加上原有地区发行记录中的独立包装名称，共覆盖 4,482 款游戏中的 504 款。同一游戏在不同世代分别匹配，商品名无法唯一对应作品、平台不明或单售配件的记录均跳过。[Limited Run Games](https://limitedrungames.com/collections/games) · [Super Rare Games 实体商品示例](https://superraregames.com/products/srg-164-kill-knight-switch) · [Fangamer 实体商品](https://www.fangamer.com/collections/physical-games)

每条商品记录的 `source` 指向具体版本，`marketSources` 记录地区及核对依据，例如发行商地区商品页、该款 Switch 包装上的分级标志或发行商对应分级目录。添加时，地区未选可浏览该世代全部已收录包装，选定地区后仅显示能对应此地区的选项。编辑已有收藏时保留先前保存的版本名。[《王国之泪》香港版商品页](https://www.nintendo.com/hk/zelda/totk/products/soft.html)

### 离线展示用的高清素材

目录封面的来源记录在 `art-sources.json`。《赛博朋克 2077：终极典藏版》使用[任天堂发布的高清方图](https://www.nintendo.com/eu/media/images/assets/nintendo_switch_2_games/cyberpunk2077ultimateedition/1x1_NSwitch2_Cyberpunk2077UE.jpg)，保留完整标志和人物。其中 53 张低分辨率贴纸从登记的原图重新取样，沿用旧版构图和地区归属。平铺模式使用的裁切范围随图片尺寸同步更新。

陈列架示例的《超级马力欧 奥德赛》《集合啦！动物森友会》《密特罗德 生存恐惧》使用目录中对应的一代任天堂方图。《马力欧卡丁车世界》和《咚奇刚 蕉力全开》采用任天堂发布的方形主视觉。原文件保存在 `artwork/key-art`，平铺与蒙层两套卡面由 `artwork/render_retail.py` 生成。[马力欧卡丁车世界原图](https://www.nintendo.com/eu/media/images/assets/nintendo_switch_2_games/mariokartworld/1x1_NSwitch2_MarioKartWorld.jpg) · [咚奇刚 蕉力全开原图](https://www.nintendo.com/eu/media/images/assets/nintendo_switch_2_games/donkey_kong_bananza/1x1_NSwitch2_DonkeyKongBananza_Launch.jpg)
