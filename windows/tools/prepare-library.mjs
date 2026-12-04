import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const script=fileURLToPath(new URL('../../android/tools/assets.py',import.meta.url));
const command=process.platform==='win32'?'python':'python3';
const result=spawnSync(command,[script,'--windows'],{stdio:'inherit'});
if(result.error) console.error(result.error.message);
process.exitCode=result.status??1;

if (!process.exitCode) {
  const {cpSync} = await import('node:fs');
  cpSync(new URL('../../assets/sounds/',import.meta.url),new URL('../public/library/sounds/',import.meta.url),{recursive:true});
}
