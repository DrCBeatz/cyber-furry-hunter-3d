/** Small portable correctness suite; build the ROM before npm test. */
import {spawnSync} from 'node:child_process';
import {existsSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
const root=fileURLToPath(new URL('../',import.meta.url));
if(!existsSync(new URL('../build/mission01.lbl',import.meta.url))){
 console.error('Build the ROM first: python3 tools/build.py');process.exit(1);
}
for(const test of ['check_banking','check_shared_interrupts','check_spark_banking','check_spark_ram_restore','check_system_guide','check_reveal_typewriter']){
 const result=spawnSync(process.execPath,[`tests/${test}.mjs`],{cwd:root,encoding:'utf8',maxBuffer:4*1024*1024});
 if(result.error)throw result.error;
 if(result.status!==0){
  process.stdout.write(result.stdout??'');process.stderr.write(result.stderr??'');
  process.exit(result.status??1);
 }
 console.log(`PASS ${test}`);
}
console.log('All portable smoke checks passed. Detailed reports: verification/.');
console.log('Full controller campaign: npm run test:campaign');
