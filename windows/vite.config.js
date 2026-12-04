import {cpSync} from 'node:fs';
import {resolve} from 'node:path';
import {defineConfig} from 'vite';

export default defineConfig({
  base:'./',
  build:{target:'es2022',copyPublicDir:false},
  plugins:[{
    name:'offline-library',
    apply:'build',
    writeBundle(options) {
      // The current viewer reads these two directories. The prototype's covers are separate.
      for (const folder of ['library','models']) {
        cpSync(resolve('public',folder),resolve(options.dir,folder),{recursive:true});
      }
    }
  }]
});
