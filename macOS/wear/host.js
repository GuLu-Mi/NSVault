const modelURLs = new Map();
const viewer = new AndroidViewer.Viewer(document.getElementById('model'), {
  animateReset: true,
  mouseDragOnly: true,
  modelURL: name => modelURLs.get(name),
});
let requestedWear = 0;
window.vaultSetWear = level => {
  requestedWear = level;
  viewer.wear.set(level);
  viewer.render();
};
window.vaultPresentWear = async (card, model, modelData, artwork) => {
  if (modelData) modelURLs.set(model, 'data:model/gltf-binary;base64,' + modelData);
  requestedWear = card.wear;
  const image = new Image();
  const loaded = new Promise((resolve, reject) => {
    image.onload = () => resolve(image);
    image.onerror = reject;
  });
  image.src = 'data:image/png;base64,' + artwork;
  try {
    await viewer.show(card, loaded, model === 'ns1-green');
    if (viewer.renderer.getContext().isContextLost() || !viewer.texture) {
      throw new Error('The cartridge texture is unavailable');
    }
    window.vaultSetWear(requestedWear);
  } finally {
    if (modelData) modelURLs.delete(model);
  }
};
