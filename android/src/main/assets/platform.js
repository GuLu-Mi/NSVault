// The generated iOS bundle supplies the native adapter. Android and Tauri keep their existing interfaces.
const native = document.documentElement.dataset.platform === 'ios';
export const platform = native
  ? window.parent.vaultPlatform
  : {
      native: false,
      getPreference: key => localStorage.getItem(key),
      setPreference: (key, value) => localStorage.setItem(key, value),
    };
export const preference = key => platform.getPreference(key);
