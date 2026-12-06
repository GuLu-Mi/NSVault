import './timeline.css';
import {faceElement} from '../../android/src/main/assets/card-face.js';
import {gameTitle} from '../../android/src/main/assets/locale.js';
import {t} from './desktop-locale.js';
import {physicalEditionKey} from '../../android/src/main/assets/library.js';
import {ranked, searchEntry} from '../../android/src/main/assets/catalog-search.js';
import {releases, records, regions, editionNames, describe, openEditor, addTimelineWish} from './collection.js';
import {createPicker} from './picker.js';

const get = id => document.getElementById(id);
const dayMillis = 86400000;
const dayOf = date => Date.parse(date + 'T00:00:00Z') / dayMillis;
const stamp = day => new Date(Math.floor(day) * dayMillis).toISOString().slice(0, 10);
const clamp = (value, min, max) => Math.max(min, Math.min(max, value));
const marketName = market => t(market === '*' ? '各地区最早发售' : regions[market]);
const countLabel = count => t('%d 张卡带').replace('%d', count);
const rowFor = event => describe({release:event.release.id, region:event.market});
const meta = event => 'NS' + event.release.gen + ' · ' + marketName(event.market) + ' · ' + event.date;
const sourceSheets = ['1FNyvbbU64Pb9lheg28gC_5fMalIYJ0aD763T7M1QqF0', '1LEIJUOanvkKq9kv1fSOnD40GdE1Jt5LzSYsg8yAPmb8'];
const sourceFor = event => event.release.sources?.[event.market] ||
  'https://docs.google.com/spreadsheets/d/' + sourceSheets[event.release.gen - 1] + '/edit';
function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
function localToday() {
  const now = new Date();
  return Date.UTC(now.getFullYear(), now.getMonth(), now.getDate()) / dayMillis;
}

// Match macOS when the same generation launches in multiple markets on one day.
export function compareReleaseDates(a, b) {
  return a.date.localeCompare(b.date) ||
    Number(b.market === 'JPN') - Number(a.market === 'JPN') ||
    a.market.localeCompare(b.market);
}

// A regional date is one physical generation/market pair. For simultaneous launches
// in the combined view, use the same Japan-first tie break as the desktop catalog.
function calendar() {
  const markets = new Map([['*', []]]);
  let first = Infinity, last = -Infinity;
  for (const release of releases) {
    let earliest;
    for (const [market, date] of Object.entries(release.dates)) {
      const event = {release, market, date, day:dayOf(date)};
      if (!Number.isFinite(event.day)) continue;
      if (!markets.has(market)) markets.set(market, []);
      markets.get(market).push(event);
      if (!earliest || compareReleaseDates(event, earliest) < 0) earliest = event;
      first = Math.min(first, event.day);
      last = Math.max(last, event.day);
    }
    if (earliest) markets.get('*').push(earliest);
  }
  for (const events of markets.values()) {
    events.sort((a, b) => a.day - b.day || a.release.gen - b.release.gen || a.release.english.localeCompare(b.release.english));
  }
  return {markets, first, last};
}

function periodGroups(events, today, ordinals) {
  const levels = {day:[], week:[], month:[], year:[]};
  for (const event of events) {
    const week = Math.floor((event.day - 4) / 7);
    for (const [level, key, ordinal] of [
      ['day', event.date, ordinals.get(event.day)], ['week', week, week],
      ['month', event.date.slice(0, 7), Number(event.date.slice(5, 7))],
      ['year', event.date.slice(0, 4), Number(event.date.slice(0, 4))]
    ]) {
      const list = levels[level], future = event.day > today;
      let group = list.at(-1);
      if (!group || group.key !== key || group.future !== future) {
        group = {key, future, above:ordinal % 2 === 0, first:event.day, last:event.day, items:[]};
        list.push(group);
      }
      group.items.push(event);
      group.last = event.day;
    }
  }
  return levels;
}
function periodLabel(group) {
  const first = group.items[0].date, last = group.items.at(-1).date;
  if (first === last) return first.slice(5);
  if (last.slice(0, 4) !== first.slice(0, 4)) return first + ' – ' + last;
  if (group.last - group.first <= 6) return first.slice(5) + ' – ' + last.slice(5);
  return first.slice(0, 7) === last.slice(0, 7) ? first.slice(0, 7) : first.slice(0, 4);
}
function ticks(start, span, width) {
  const step = [1, 2, 7, 14, 30, 90, 180].find(days => days * width / span >= 80) || 365;
  const result = [];
  if (step < 30) {
    const anchor = step >= 7 ? 4 : 0;
    for (let day = Math.ceil((start - anchor) / step) * step + anchor; day <= start + span; day += step) {
      result.push([day, stamp(day).slice(5).replace('-', '/')]);
    }
  } else {
    const date = new Date(Math.floor(start) * dayMillis);
    const months = step === 365 ? 12 : step / 30;
    date.setUTCDate(1);
    date.setUTCMonth(Math.floor(date.getUTCMonth() / months) * months);
    while (date.getTime() / dayMillis <= start + span) {
      const day = date.getTime() / dayMillis;
      if (day >= start) result.push([day, stamp(day).slice(0, 7).replace('-', '.')]);
      date.setUTCMonth(date.getUTCMonth() + months);
    }
  }
  return result;
}

// Only lay out the visible calendar groups. Each side has independent lanes.
// The axis stays halfway down the viewport when a dense date needs vertical scrolling.
function layout(levels, start, span, width, height) {
  const length = Math.max(1, width - 24);
  const cardWidth = Math.min(width - 12, clamp(width * .16, 146, 178));
  const x = day => 12 + (day - start) * length / span;
  const daysPerCard = span * cardWidth / length;
  const dense = levels.day.length > 30;
  const level = dense && daysPerCard > 95 ? 'year' : daysPerCard > 30 / .85 ? 'month' :
    dense && daysPerCard > 4 ? 'week' : 'day';
  const lanes = [[], []], branches = [];
  for (const group of levels[level]) {
    if (group.last < start) continue;
    if (group.first > start + span) break;
    const dateX = x(Math.max(group.first, start));
    const left = clamp(dateX + 9, 6, width - cardWidth - 6);
    const grouped = group.items.length > 1 && (level !== 'day' || group.items.length > 3);
    const count = grouped ? 1 : group.items.length;
    const side = lanes[Number(group.above)];
    let lane = 0;
    for (;;) {
      const occupied = side.slice(lane, lane + count).findIndex(right => right > Math.min(dateX, left) - 5);
      if (occupied === -1) break;
      lane += occupied + 1;
    }
    for (let i = lane; i < lane + count; i++) side[i] = left + cardWidth;
    branches.push({group, dateX, left, lane, count, grouped});
  }
  const half = Math.round(height / 2);
  const count = Math.max(1, lanes[0].length, lanes[1].length);
  const pitch = clamp(Math.floor((half - 15) / count), 36, level === 'month' || level === 'year' ? 43 : 52);
  const axis = Math.max(half, lanes[1].length * pitch + 14);
  return {x, branches, cardWidth, pitch, axis, top:axis - half, height:axis + Math.max(height - half, lanes[0].length * pitch + 14)};
}
function canvasContext(canvas, width, height) {
  const ratio = devicePixelRatio;
  const w = Math.max(1, Math.round(width * ratio)), h = Math.max(1, Math.round(height * ratio));
  if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
  const ctx = canvas.getContext('2d');
  ctx.setTransform(ratio, 0, 0, ratio, 0, 0);
  ctx.clearRect(0, 0, width, height);
  return ctx;
}
function line(ctx, x1, y1, x2, y2, color, weight = 1, dash = []) {
  ctx.strokeStyle = color;
  ctx.lineWidth = weight;
  ctx.setLineDash(dash);
  ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke();
}
function setupSearch(input, results, getEvents, choose) {
  const holder = element('div', 'time-search');
  input.before(holder);
  holder.append(input, results);
  input.placeholder = t('搜索游戏、别名或卡号');
  input.setAttribute('aria-label', input.placeholder);
  input.setAttribute('role', 'combobox');
  input.setAttribute('aria-autocomplete', 'list');
  input.setAttribute('aria-controls', results.id);
  input.setAttribute('aria-expanded', 'false');
  results.setAttribute('role', 'listbox');
  results.setAttribute('aria-label', t('匹配的卡带'));
  let index = new WeakMap();
  document.addEventListener('vault-library-change', () => { index = new WeakMap(); });
  let hits = [], selected = -1;
  const rowHeight = 52;
  function close(clear = false) {
    results.hidden = true;
    input.setAttribute('aria-expanded', 'false');
    input.removeAttribute('aria-activedescendant');
    if (clear) input.value = '';
  }
  function commit(i) {
    if (!hits[i]) return;
    const event = hits[i];
    close(true);
    choose(event);
  }
  function drawList() {
    if (!hits.length) {
      results.replaceChildren(element('p', 'time-no-results', t('当前地区和世代没有匹配的发售记录')));
      return;
    }
    const first = Math.max(0, Math.floor(results.scrollTop / rowHeight) - 2);
    const last = Math.min(hits.length, first + Math.ceil(results.clientHeight / rowHeight) + 5);
    const content = element('div', 'time-result-space');
    content.style.height = hits.length * rowHeight + 'px';
    for (let i = first; i < last; i++) {
      const event = hits[i];
      const row = element('div', 'time-result');
      row.style.top = i * rowHeight + 'px';
      row.id = 'release-result-' + i;
      row.setAttribute('role', 'option');
      row.setAttribute('aria-selected', String(i === selected));
      row.setAttribute('aria-posinset', i + 1);
      row.setAttribute('aria-setsize', hits.length);
      row.append(element('b', '', gameTitle(event.release)), element('small', '', meta(event)));
      row.onpointerdown = e => { if (e.pointerType === 'mouse') e.preventDefault(); };
      row.onclick = () => commit(i);
      content.append(row);
    }
    results.replaceChildren(content);
    if (selected >= first && selected < last) input.setAttribute('aria-activedescendant', 'release-result-' + selected);
    else input.removeAttribute('aria-activedescendant');
  }
  function search() {
    if (!input.value.trim()) { close(); return; }
    hits = ranked(getEvents(), input.value, ({release}) => {
      if (!index.has(release)) {
        const packaging = Object.values(release.regional).flatMap(region => region.package ? [region.package, t(region.package)] : []);
        index.set(release, searchEntry(release, gameTitle(release), [...packaging, ...editionNames(release)]));
      }
      return index.get(release);
    });
    selected = hits.length ? 0 : -1;
    results.hidden = false;
    input.setAttribute('aria-expanded', 'true');
    results.scrollTop = 0;
    drawList();
  }
  input.addEventListener('input', search);
  input.addEventListener('focus', search);
  results.addEventListener('scroll', drawList);
  input.addEventListener('keydown', e => {
    if (e.isComposing) return;
    if (e.key === 'Escape') { close(true); e.stopPropagation(); return; }
    if (e.key === 'Tab') { close(); return; }
    if (results.hidden || !hits.length) return;
    if (e.key === 'Enter') { e.preventDefault(); commit(selected); return; }
    const jump = {ArrowDown:1, ArrowUp:-1, PageDown:5, PageUp:-5}[e.key];
    if (!jump) return;
    e.preventDefault();
    selected = clamp(selected + jump, 0, hits.length - 1);
    const top = selected * rowHeight;
    if (top < results.scrollTop) results.scrollTop = top;
    else if (top + rowHeight > results.scrollTop + results.clientHeight) results.scrollTop = top + rowHeight - results.clientHeight;
    drawList();
  });
  document.addEventListener('pointerdown', e => { if (!holder.contains(e.target)) close(); });
  return () => close(true);
}

export function setupTimeline({detail, spec, onToggle}) {
  const page = get('timeline'), track = get('track'), mini = get('overview');
  const ruler = element('canvas', 'time-ruler'), scroll = element('div', 'time-scroll');
  const plot = element('div', 'time-plot'), drawing = element('canvas', 'time-lines');
  const empty = element('span', 'time-empty', t('这段时间暂无卡带'));
  for (const canvas of [ruler, drawing]) canvas.setAttribute('aria-hidden', 'true');
  plot.append(drawing, empty); scroll.append(plot); track.append(ruler, scroll);
  const miniRow = element('div', 'time-mini'), miniTrack = element('div', 'time-mini-track');
  const firstMonth = element('span'), lastMonth = element('span'), miniDrawing = element('canvas');
  mini.before(miniRow); miniTrack.append(miniDrawing, mini); miniRow.append(firstMonth, miniTrack, lastMonth);
  const counts = element('div', 'time-summary'), total = element('span');
  counts.append(total, element('span', '', t('资料截至 %@').replace('%@', '2026-12-03')),
    element('span', 'time-past-key', t('已发售')), element('span', 'time-future-key', t('预计发售')));
  get('timeBoard').after(counts);
  const marketPicker = createPicker(get('timeChoices'));
  const cache = new Map();
  let data, events = [], groups, today, min, max, center, span, market = '*', gen = 0, active;
  let frame = 0, lastScrollOrigin, appearance = 0;
  const minSpan = 7;
  const start = () => center - span / 2;
  const maxSpan = () => max - min;
  const locate = day => { center = clamp(day, min + span / 2, max - span / 2); };
  function zoom(value, anchor = .5) {
    const spot = start() + anchor * span;
    span = clamp(value, minSpan, maxSpan());
    locate(spot + (.5 - anchor) * span);
    schedule();
  }
  function updateDay() {
    today = localToday();
    data ??= calendar();
    min = Math.min(data.first, today) - 5;
    max = Math.max(data.last, today) + 8;
    center ??= today;
    span ??= 21;
    span = Math.min(span, maxSpan());
  }
  function filter() {
    const all = data.markets.get(market);
    const days = [...new Set(all.map(e => e.day))];
    const ordinals = new Map(days.map((day, i) => [day, i]));
    events = gen ? all.filter(e => e.release.gen === gen) : all;
    groups = periodGroups(events, today, ordinals);
    active = events.reduce((nearest, e) => !nearest || Math.abs(e.day - center) < Math.abs(nearest.day - center) ? e : nearest, null);
    if (active && Math.abs(active.day - center) > span / 2) locate(active.day);
    else locate(center);
    get('timelineMarket').textContent = marketName(market);
    for (const button of get('timelineGen').children) button.setAttribute('aria-pressed', String(Number(button.dataset.gen) === gen));
    total.textContent = countLabel(events.length);
    firstMonth.textContent = stamp(min).slice(0, 7);
    lastMonth.textContent = stamp(max).slice(0, 7);
    searchClose(); selection(); schedule();
  }
  function reveal(event) {
    active = event;
    zoom(Math.min(span, 21));
    locate(event.day);
    selection(); schedule();
    track.focus({preventScroll:true});
  }
  const searchClose = setupSearch(get('releaseSearch'), get('releaseResults'), () => events, reveal);
  marketPicker('timelineMarket', () => ['*', ...[...data.markets.keys()].filter(k => k !== '*').sort()]
    .map(value => ({value, label:marketName(value)})), () => market, value => { market = value; filter(); });
  get('timelineMarket').setAttribute('aria-label', t('卡带地区'));
  get('timelineMarket').setAttribute('aria-haspopup', 'listbox');
  get('timelineGen').setAttribute('role', 'group');
  get('timelineGen').setAttribute('aria-label', t('卡带世代'));
  for (const value of [0, 1, 2]) {
    const button = element('button', '', value ? 'NS' + value : t('全部'));
    button.dataset.gen = value;
    button.onclick = () => { gen = value; filter(); };
    get('timelineGen').append(button);
  }
  const groupDialog = get('dateGroup');
  groupDialog.setAttribute('aria-labelledby', 'groupTitle');
  groupDialog.querySelector('.dismiss').onclick = () => groupDialog.close();
  function showChoices(title, options) {
    get('groupTitle').textContent = title;
    get('groupItems').replaceChildren(...options.map(({title, subtitle, disabled, select}) => {
      const button = element('button');
      button.append(element('b', '', title), element('small', '', subtitle));
      button.disabled = !!disabled;
      button.onclick = () => { groupDialog.close(); select(); };
      return button;
    }));
    groupDialog.showModal();
    get('groupItems').scrollTop = 0;
  }
  function expand(group) {
    if (group.first === group.last) {
      showChoices(group.items[0].date, group.items.map(event => ({
        title:gameTitle(event.release), subtitle:'NS' + event.release.gen + ' · ' + marketName(event.market),
        select:() => { active = event; selection(); schedule(); }
      })));
    } else {
      if (!group.items.includes(active)) active = group.items[0];
      zoom(Math.max(minSpan, group.last - group.first + 2)); locate((group.first + group.last) / 2);
      selection(); schedule();
    }
  }
  function selection() {
    const box = get('timeSelection');
    box.replaceChildren();
    box.hidden = !active;
    if (!active) return;
    const event = active, row = rowFor(event);
    const cover = element('button', 'time-cover');
    cover.id = 'timelineCover';
    cover.setAttribute('aria-label', t('卡带详情') + ' · ' + row.title);
    cover.append(faceElement(spec(row), true));
    cover.onclick = () => detail({...row, timeline:true});
    const description = element('div', 'time-description'), source = element('a', '', t('查看发售来源'));
    source.href = sourceFor(event);
    if (!window.__TAURI_INTERNALS__) { source.target = '_blank'; source.rel = 'noopener noreferrer'; }
    description.append(element('small', '', meta(event)), element('strong', '', row.title), source);
    const actions = element('div', 'actions');
    const wish = element('button'), add = element('button', 'time-add', t('添加到收藏'));
    wish.id = 'timelineWish'; add.id = 'timelineAdd';
    const eligible = event.market === 'CHT' ? ['HK', 'TW'] : [event.market];
    const saved = code => records.some(r => r.wish && r.release === event.release.id && r.region === code && !physicalEditionKey(r.physicalEdition));
    wish.disabled = eligible.every(saved);
    wish.textContent = t(wish.disabled ? '已在心愿单' : '加入心愿单');
    const addWish = async code => { await addTimelineWish(event.release.id, code); selection(); };
    if (eligible.length === 1) wish.onclick = () => addWish(eligible[0]);
    else wish.onclick = () => showChoices(t('加入心愿单'), eligible.map(code => ({
      title:marketName(code), subtitle:saved(code) ? t('已在心愿单') : '', disabled:saved(code), select:() => addWish(code)
    })));
    add.onclick = () => openEditor({release:event.release.id, market:event.market, wishlist:false});
    actions.append(wish, add); box.append(cover, description, actions);
  }
  function drawMini(colors) {
    const width = miniTrack.clientWidth, height = miniTrack.clientHeight;
    if (!width || !height) return;
    const ctx = canvasContext(miniDrawing, width, height);
    const x = day => (day - min) / maxSpan() * width;
    ctx.globalAlpha = .55;
    for (const group of groups.day) {
      ctx.fillStyle = group.future ? colors.future : colors.past;
      ctx.fillRect(x(group.first), height / 2 - 4, 1, 8);
    }
    ctx.globalAlpha = 1;
    const w = Math.max(4, width * span / maxSpan());
    const left = clamp(x(start()), 1, width - w - 1);
    ctx.fillStyle = colors.blue; ctx.globalAlpha = .14;
    ctx.fillRect(left, 2, w - 1, height - 4);
    ctx.globalAlpha = 1; ctx.strokeStyle = colors.blue; ctx.lineWidth = 1.4;
    ctx.strokeRect(left, 2, w - 1, height - 4);
    mini.min = min; mini.max = max; mini.step = 'any'; mini.value = center;
    mini.setAttribute('aria-valuetext', stamp(center));
  }
  function nodeFor(group, i, grouped, key) {
    let button = cache.get(key);
    if (button) return button;
    const event = group.items[i];
    button = element('button', 'time-node');
    const marker = grouped ? element('span', 'time-count', group.items.length) : faceElement(spec(rowFor(event)), true);
    const label = element('span', 'time-node-label');
    const heading = grouped ? periodLabel(group) + ' ↗' : 'NS' + event.release.gen + ' · ' + event.date.slice(5);
    label.append(element('small', '', heading), element('b', '', grouped ? countLabel(group.items.length) : gameTitle(event.release)));
    button.title = grouped ? heading + ' · ' + countLabel(group.items.length) : gameTitle(event.release) + ' · ' + meta(event);
    button.append(marker, label);
    button.dataset.future = group.future;
    button.dataset.grouped = grouped;
    button.onclick = () => {
      if (grouped) expand(group);
      else { active = event; selection(); schedule(); }
    };
    cache.set(key, button); plot.append(button);
    return button;
  }
  function render() {
    frame = 0;
    if (page.hidden || !groups) return;
    const width = scroll.clientWidth, viewport = scroll.clientHeight, rulerHeight = ruler.clientHeight;
    if (!width || !viewport) return;
    const style = getComputedStyle(page);
    const colors = Object.fromEntries(['past', 'future', 'grid', 'blue', 'text', 'paper', 'muted'].map(k =>
      [k, style.getPropertyValue(['past','future','grid'].includes(k) ? '--time-' + k : '--' + k).trim()]));
    const geo = layout(groups, start(), span, width, viewport);
    const {x, height, axis, pitch, branches, cardWidth} = geo;
    plot.style.height = height + 'px';
    if (geo.top !== lastScrollOrigin) { scroll.scrollTop = geo.top; lastScrollOrigin = geo.top; }
    const ctx = canvasContext(drawing, width, height);
    const top = canvasContext(ruler, ruler.clientWidth, rulerHeight);
    const todayX = x(today), split = clamp(todayX, 0, width);
    const hasToday = today >= start() && today <= start() + span;
    ctx.fillStyle = colors.future; ctx.globalAlpha = .06; ctx.fillRect(split, 0, width - split, height); ctx.globalAlpha = 1;
    top.font = '11px "Segoe UI", sans-serif'; top.textBaseline = 'middle';
    const badge = t('今天') + ' ' + stamp(today).slice(5), badgeWidth = top.measureText(badge).width + 16;
    const badgeLeft = clamp(todayX - badgeWidth / 2, 2, width - badgeWidth - 2);
    let lastTick = -Infinity;
    for (const [day, label] of ticks(start(), span, width - 24)) {
      const at = x(day), labelWidth = top.measureText(label).width;
      const left = clamp(at + 4, 2, width - labelWidth - 2);
      line(ctx, at, 0, at, height, colors.grid, 1, [3, 4]);
      if (left <= lastTick + 4 || (hasToday && left < badgeLeft + badgeWidth + 3 && left + labelWidth > badgeLeft - 3)) continue;
      top.fillStyle = colors.muted; top.fillText(label, left, rulerHeight / 2);
      lastTick = left + labelWidth;
    }
    line(ctx, 12, axis, clamp(split, 12, width - 12), axis, colors.past, 2);
    line(ctx, clamp(split, 12, width - 12), axis, width - 12, axis, colors.future, 2, [4, 4]);
    if (hasToday) {
      line(ctx, todayX, 0, todayX, height, colors.muted, 1, [3, 4]);
      top.fillStyle = colors.text; top.beginPath(); top.roundRect(badgeLeft, 2, badgeWidth, rulerHeight - 4, 4); top.fill();
      top.fillStyle = colors.paper; top.fillText(badge, badgeLeft + 8, rulerHeight / 2);
    }
    const live = new Set();
    let dateRight = -Infinity;
    for (const branch of branches) {
      const {group, dateX, left, lane, count, grouped} = branch;
      const color = group.future ? colors.future : colors.past;
      for (let i = 0; i < count; i++) {
        const distance = 13 + (lane + i) * pitch, h = pitch - 4;
        const y = group.above ? axis - distance - h : axis + distance;
        if (i === count - 1) line(ctx, dateX, axis, dateX, y + h / 2, color, 1.2);
        if (dateX < left) line(ctx, dateX, y + h / 2, left, y + h / 2, color, 1.2);
        const key = [appearance, market, gen, group.items[i].release.id, group.key, group.future, grouped, count].join(':');
        const button = nodeFor(group, i, grouped, key);
        button.style.left = left + 'px'; button.style.top = y + 'px';
        button.style.width = cardWidth + 'px'; button.style.height = h + 'px';
        button.setAttribute('aria-pressed', String(grouped ? group.items.includes(active) : active === group.items[i]));
        live.add(key);
      }
      ctx.setLineDash([]); ctx.beginPath(); ctx.arc(dateX, axis, 3.8, 0, 2 * Math.PI);
      ctx.fillStyle = group.future ? colors.paper : color; ctx.fill(); ctx.strokeStyle = color; ctx.lineWidth = 1.4; ctx.stroke();
      const label = periodLabel(group);
      ctx.font = '11px "Segoe UI", sans-serif';
      const w = ctx.measureText(label).width, at = clamp(dateX - w / 2, 3, width - w - 3);
      if (at > dateRight + 4) {
        ctx.fillStyle = color; ctx.textBaseline = group.above ? 'top' : 'bottom';
        ctx.fillText(label, at, axis + (group.above ? 5 : -5));
        dateRight = at + w;
      }
    }
    for (const [key, node] of cache) if (!live.has(key)) { node.remove(); cache.delete(key); }
    empty.hidden = !!branches.length; empty.style.top = Math.max(0, axis - 36) + 'px';
    get('timeRange').textContent = stamp(start()) + ' — ' + stamp(start() + span);
    get('zoomOut').disabled = span >= maxSpan(); get('zoomIn').disabled = span <= minSpan;
    get('zoom').value = 100 * Math.log(maxSpan() / span) / Math.log(maxSpan() / minSpan);
    drawMini(colors);
  }
  function schedule() { if (!frame && !page.hidden) frame = requestAnimationFrame(render); }
  get('today').onclick = () => { zoom(21); locate(today); schedule(); };
  get('allTime').onclick = () => zoom(maxSpan());
  get('zoomIn').onclick = () => zoom(span / 1.7);
  get('zoomOut').onclick = () => zoom(span * 1.7);
  get('zoom').oninput = e => zoom(maxSpan() * (minSpan / maxSpan()) ** (Number(e.target.value) / 100));
  mini.oninput = () => { locate(Number(mini.value)); schedule(); };
  mini.onkeydown = e => {
    const jump = {ArrowLeft:-1, ArrowRight:1, ArrowDown:-1, ArrowUp:1, PageUp:6, PageDown:-6}[e.key];
    if (jump) { e.preventDefault(); locate(center + span / 6 * jump); schedule(); }
  };
  let drag, canceledClick = false;
  track.addEventListener('pointerdown', e => {
    if (e.button !== 0 || !e.isPrimary || e.offsetX >= track.clientWidth) return;
    drag = {id:e.pointerId, x:e.clientX, y:e.clientY, center, moved:false, scroll:scroll.scrollTop};
    canceledClick = false;
  });
  track.addEventListener('pointermove', e => {
    if (e.pointerId !== drag?.id) return;
    const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
    if (!drag.moved && Math.hypot(dx, dy) <= 4) return;
    if (!drag.moved) { drag.moved = true; track.setPointerCapture(e.pointerId); track.classList.add('dragging'); }
    locate(drag.center - dx * span / Math.max(1, scroll.clientWidth - 24));
    scroll.scrollTop = drag.scroll - dy;
    schedule();
  });
  function endDrag(e) {
    if (e.pointerId !== drag?.id) return;
    canceledClick = drag.moved;
    if (track.hasPointerCapture(e.pointerId)) track.releasePointerCapture(e.pointerId);
    drag = null; track.classList.remove('dragging');
  }
  track.addEventListener('pointerup', endDrag);
  track.addEventListener('pointercancel', endDrag);
  track.addEventListener('pointerleave', e => { if (drag && !drag.moved) endDrag(e); });
  track.addEventListener('click', e => {
    if (canceledClick) { canceledClick = false; e.preventDefault(); e.stopPropagation(); }
  }, true);
  track.addEventListener('wheel', e => {
    const factor = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? scroll.clientHeight : 1;
    const dx = e.deltaX * factor, dy = e.deltaY * factor;
    if (!e.ctrlKey && !e.metaKey && !e.shiftKey && Math.abs(dy) > Math.abs(dx) &&
        scroll.scrollHeight > scroll.clientHeight + 2 &&
        ((dy > 0 && scroll.scrollTop < scroll.scrollHeight - scroll.clientHeight - 1) || (dy < 0 && scroll.scrollTop > 1))) return;
    e.preventDefault();
    if (e.shiftKey || (!e.ctrlKey && Math.abs(dx) > Math.abs(dy))) {
      locate(center + (Math.abs(dx) > Math.abs(dy) ? dx : dy) * span / Math.max(1, scroll.clientWidth - 24));
    } else {
      const anchor = clamp((e.clientX - scroll.getBoundingClientRect().left - 12) / Math.max(1, scroll.clientWidth - 24), 0, 1);
      zoom(span * Math.exp(clamp(dy * .004, -2, 2)), anchor);
    }
    schedule();
  }, {passive:false});
  track.addEventListener('keydown', e => {
    if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') locate(center + (e.key === 'ArrowLeft' ? -1 : 1) * span / 6);
    else if (e.key === '=' || e.key === '+') zoom(span / 1.5);
    else if (e.key === '-') zoom(span * 1.5);
    else return;
    e.preventDefault(); schedule();
  });
  document.addEventListener('keydown', e => {
    if (!page.hidden && !document.querySelector('dialog[open]') && (e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'f') {
      e.preventDefault(); get('releaseSearch').focus(); get('releaseSearch').select();
    }
  });
  function toggle(open) {
    const back = get('timelineBack');
    get('timelineOpen').hidden = open;
    if (open) {
      const destination = document.querySelector('#shelfTab[aria-current], #wishTab[aria-current]').textContent;
      back.title = t('返回') + ' · ' + destination;
      back.setAttribute('aria-label', back.title);
    }
    page.hidden = !open; onToggle(open);
    if (open) {
      if (!data || today !== localToday()) { updateDay(); filter(); }
      else { selection(); schedule(); }
      track.focus({preventScroll:true});
    } else { searchClose(); get('timelineOpen').focus({preventScroll:true}); }
  }
  get('timelineOpen').onclick = () => toggle(page.hidden);
  get('timelineBack').onclick = () => toggle(false);
  new ResizeObserver(schedule).observe(track);
  matchMedia('(prefers-color-scheme: dark)').addEventListener('change', schedule);
  new MutationObserver(schedule).observe(document.documentElement, {attributes:true, attributeFilter:['data-theme']});
  function updateDateIfOpen() {
    if (!page.hidden && !document.hidden && today !== localToday()) { updateDay(); filter(); }
  }
  window.addEventListener('focus', updateDateIfOpen);
  document.addEventListener('visibilitychange', updateDateIfOpen);
  // Midnight may pass while the window is frontmost.
  const refreshAtMidnight = () => {
    const next = new Date();
    next.setHours(24, 0, 0, 0);
    setTimeout(() => { updateDateIfOpen(); refreshAtMidnight(); }, next.getTime() - Date.now() + 50);
  };
  refreshAtMidnight();
  return {refresh() { appearance++; if (!page.hidden) { selection(); schedule(); } }};
}
