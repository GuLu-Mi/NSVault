export async function localJSON(path) {
  try {
    const response = await fetch(path);
    if (!response.ok) throw Error('Bundled JSON unavailable');
    return await response.json();
  } catch (error) {
    if (!window.VaultLibrary?.bundledAsset) throw error;
    return JSON.parse(await VaultLibrary.bundledAsset(path));
  }
}
