import {build} from 'esbuild';
import {mkdir,readFile,writeFile,readdir} from 'node:fs/promises';
import path from 'node:path';
await mkdir('../../assets/journal',{recursive:true});
const result=await build({entryPoints:['bootstrap.mjs'],bundle:true,format:'iife',target:['safari15','chrome100'],minify:true,metafile:true,legalComments:'linked',outfile:'../../assets/journal/editor.js'});
const packages=new Map();
for(const input of Object.keys(result.metafile.inputs)){
 if(!input.startsWith('node_modules/'))continue;
 const parts=input.split('/'),dir=parts[1].startsWith('@')?parts.slice(0,3).join('/'):parts.slice(0,2).join('/');
 if(packages.has(dir))continue;
 const info=JSON.parse(await readFile(path.join(dir,'package.json'),'utf8'));
 const names=(await readdir(dir)).filter(n=>/^licen[sc]e(?:\.|$)/i.test(n));
 const licenses=await Promise.all(names.map(n=>readFile(path.join(dir,n),'utf8')));
 if(!licenses.length)throw new Error(`Missing license for ${info.name}`);
 packages.set(dir,`${info.name} ${info.version} (${info.license})\n${licenses.join('\n')}`);
}
await writeFile('../../assets/journal/THIRD_PARTY_LICENSES.txt',[...packages.values()].join('\n\n--------------------\n\n'));
console.log(`Bundled offline editor; included ${packages.size} dependency licenses.`);
