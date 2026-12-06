// Outline symbols shared by the album and device settings on Android and Windows.
const paths = {
  importFile: '<path d="M12 3v11m-4-4 4 4 4-4M4 15v5h16v-5"/>',
  exportFile: '<path d="M12 15V4m-4 4 4-4 4 4M4 15v5h16v-5"/>',
  close: '<path d="m6 6 12 12M18 6 6 18"/>',
  trash: '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 10v7m4-7v7"/>',
  sync: '<path d="M4 10a8 8 0 0 1 13.5-4L20 9m0-5v5h-5M20 14a8 8 0 0 1-13.5 4L4 15m0 5v-5h5"/>',
  device: '<rect x="3" y="4" width="14" height="12" rx="2"/><path d="M7 20h5m-2-4v4"/><rect x="15" y="9" width="6" height="11" rx="1.5"/>',
  pair: '<path d="m10 14 4-4m-5 6-1 1a3.5 3.5 0 0 1-5-5l4-4a3.5 3.5 0 0 1 5 0m0 8a3.5 3.5 0 0 0 5 0l4-4a3.5 3.5 0 0 0-5-5l-1 1"/>',
  back: '<path d="m15 6-6 6 6 6"/>',
  more: '<g fill="currentColor" stroke="none"><circle cx="5" cy="12" r="1.7"/><circle cx="12" cy="12" r="1.7"/><circle cx="19" cy="12" r="1.7"/></g>',
  forward: '<path d="m9 6 6 6-6 6"/>',
  album: '<rect x="3" y="5" width="15" height="15" rx="3"/><path d="m4 17 4-4 3 3 3-4 4 5m0-14v6m-3-3h6"/><circle cx="8" cy="10" r="1"/>',
  add: '<path d="M12 5v14M5 12h14"/>',
  pause: '<path d="M8 5v14m8-14v14" stroke-width="3.5"/>',
  silent: '<path d="M3 9h4l5-4v14l-5-4H3zM16 9l6 6m0-6-6 6"/>',
  sound: '<path d="M3 9h4l5-4v14l-5-4H3zM16 8a6 6 0 0 1 0 8m3-11a10 10 0 0 1 0 14"/>',
  globe: '<circle cx="12" cy="12" r="9"/><ellipse cx="12" cy="12" rx="4" ry="9"/><path d="M3 12h18M5 7h14M5 17h14"/>',
  waveform: '<path d="M4 10v4m4-8v12m4-16v20m4-16v12m4-8v4"/>',
  expand: '<path d="M4 9V4h5m6 0h5v5m0 6v5h-5M9 20H4v-5"/>',
  play: '<path fill="currentColor" stroke="none" d="M7 4v16l14-8z"/>'
};
export function mediaIcon(name) {
  const icon = document.createElement('i');
  icon.className = 'media-icon';
  icon.setAttribute('aria-hidden','true');
  icon.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">'+paths[name]+'</svg>';
  return icon;
}
