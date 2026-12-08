import test from 'node:test';
import assert from 'node:assert/strict';
import {fileShortcut} from './file_shortcuts.mjs';

const key=(k,extra={})=>({key:k,metaKey:true,ctrlKey:false,altKey:false,shiftKey:false,repeat:false,...extra});

test('File shortcuts map like Word and Pages', ()=>{
  assert.equal(fileShortcut(key('s')),'save');
  assert.equal(fileShortcut(key('S',{shiftKey:true})),'saveAs');
  assert.equal(fileShortcut(key('p')),'print');
  assert.equal(fileShortcut(key('w')),'close');
  assert.equal(fileShortcut(key('o')),'open');
  assert.equal(fileShortcut(key('n')),'newNote');
  assert.equal(fileShortcut(key('s',{metaKey:false,ctrlKey:true})),'save');
});

test('Other keys stay with the editor', ()=>{
  assert.equal(fileShortcut(key('b')),null);
  assert.equal(fileShortcut(key('p',{shiftKey:true})),null);
  assert.equal(fileShortcut(key('s',{metaKey:false})),null);
  assert.equal(fileShortcut(key('s',{altKey:true})),null);
  assert.equal(fileShortcut(key('s',{repeat:true})),null);
});
