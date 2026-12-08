import {test} from 'node:test';
import assert from 'node:assert/strict';
import {resizedShapeBox,shapeSettings,shapeDimensions} from './shape_picture.mjs';
import {shapeStyle} from './picture_wrap.mjs';

test('side handles change one dimension and corners change both',()=>{
  const box={width:120,height:80,left:40,top:30,dx:25,dy:15};
  assert.deepEqual(resizedShapeBox({...box,side:'e'}),{width:145,height:80,left:40,top:30});
  assert.deepEqual(resizedShapeBox({...box,side:'s'}),{width:120,height:95,left:40,top:30});
  assert.deepEqual(resizedShapeBox({...box,side:'se'}),{width:145,height:95,left:40,top:30});
});
test('top and left handles preserve the opposite edges and stay on the page',()=>{
  const box={width:120,height:80,left:40,top:30,dx:-200,dy:-200,minLeft:10,minTop:12};
  assert.deepEqual(resizedShapeBox({...box,side:'nw'}),{width:150,height:98,left:10,top:12});
  assert.deepEqual(resizedShapeBox({...box,side:'se',maxRight:170,maxBottom:120,dx:100,dy:100}),
    {width:130,height:90,left:40,top:30});
});
test('legacy shapes and separate fill/border transparency remain valid',()=>{
  for(const value of ['circle #43634e','triangle #324f6e #943d40 12 90',
    'rectangle #324f6e #943d40 8 0 50 75'])assert.equal(shapeStyle(value),value);
  for(const value of ['rectangle #324f6e #943d40 8 0 101 0',
    'rectangle #324f6e #943d40 8 0 20 -1'])assert.equal(shapeStyle(value),null);
  assert.equal(shapeSettings('circle #43634e').fillTransparency,0);
  assert.equal(shapeSettings('rectangle #324f6e #943d40 8 0 50 75').strokeTransparency,75);
});
test('shape dimensions use the saved PNG proportions at the displayed width',()=>{
  const header=Buffer.alloc(30);header.writeUInt32BE(0x89504e47);header.writeUInt32BE(480,16);header.writeUInt32BE(240,20);
  assert.deepEqual(shapeDimensions({attrs:{width:160,src:'data:image/png;base64,'+header.toString('base64')}}),
    {width:160,height:80});
});

test('a rectangle can be narrowed into a one-pixel gold rule',()=>{
  assert.deepEqual(resizedShapeBox({width:120,height:80,left:40,top:30,side:'s',dx:0,dy:-79}),{width:120,height:1,left:40,top:30});
});
