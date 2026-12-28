import assert from 'node:assert/strict';
import {layoutKey,needsReview,ordinaryPlan,review} from '../../policy/template_review.mjs';
import {prepareShape} from '../../policy/gold_open_play.mjs';
import {profiles} from '../../policy/review_profiles.mjs';
import {chooseReview} from './choose_review.mjs';
import {describe} from './calibrate.mjs';

const sequence=Array.from({length:24},(_,i)=>[i,0,i===4?2:1]);
const blockers=sequence.map((_,i)=>i?[i-1]:[]);
const shape=prepareShape({sequence,blockers});
const slots=sequence.map(([x,y,k],i)=>[5+10*x,y,k===2,blockers[i]]);
const layout=layoutKey(slots,80);
assert.ok(layout);
assert.equal(layout,layoutKey(slots.map(([x,y,b,p])=>[17+x*.51,3+y*.51,b,p]),41));
for(const change of [s=>s[0][0]+=.4,s=>s[0][2]=true,s=>s[2][3]=[],s=>s[0][1]+=10]){
    const copy=structuredClone(slots);
    change(copy);
    assert.notEqual(layoutKey(copy,80),layout);
}
function session(plan,key=layout){
    const memory={shape,live:new Uint8Array(24).fill(1),slots:new Map([[1,0],[2,1]])};
    return {round:{slots},base:{memory},pitch:80,mappedOrdinary:true,columns:new Map(),
        totals:new Uint8Array(18),faces:new Map(),reviewV1:{plan,layout:key}};
}
for(const plan of ['regular','late','pressure','rescue'])assert.equal(ordinaryPlan(session(plan)),plan);
for(const plan of ['opening','twin','random',null])assert.equal(ordinaryPlan(session(plan)),'regular');
assert.equal(ordinaryPlan(session('pressure','stale')),'regular');
const archive=sequence.map(([x,y,k],i)=>[x,y,sequence.length-i,k]);
const geometry=()=>({slots:structuredClone(slots)});
assert.equal(describe(archive,geometry).baseline,'regular');
assert.ok(!profiles.has(layout));
profiles.set(layout,'rescue');
try{
    assert.equal(describe(archive,geometry).baseline,'rescue');
    const local=session('pressure');
    delete local.reviewV1;
    assert.equal(ordinaryPlan(local),'rescue');
    assert.equal(ordinaryPlan(session('pressure','stale')),'rescue');
    assert.equal(ordinaryPlan(session('twin')),'rescue');
    assert.equal(ordinaryPlan(session('regular')),'regular');
}finally{profiles.delete(layout);}
const cached=session('late');
assert.equal(ordinaryPlan(cached),'late');
cached.reviewV1.plan='pressure';
assert.equal(ordinaryPlan(cached),'late');

const cards=[{id:1,ready:true,face:2},{id:2,ready:true,face:4}];
const v={active:102,tray:[1,2,3,4,5],items:{move_out:true,revive:true},cards};
const used={...v,items:{...v.items,revive:false}};
const before=structuredClone(used);
let calls=0,states=[];
globalThis.templatePick=(_,state)=>{
    calls++;states.push(new Int32Array(state)[59]);return -1;
};
try{
    assert.equal(review(cached,v,1),1);
    assert.equal(review(cached,used,1),1);
    assert.equal(review(cached,used,1),1);
    assert.equal(calls,2);
    assert.equal(review(cached,{...used,active:168},1),1);
    assert.equal(review(session('pressure'),v,1),1);
    assert.equal(review(session('pressure'),{...used,tray:[1,2,2,4]},1),1);
    assert.equal(review({...cached,mappedOrdinary:false},used,1),1);
    assert.equal(review(cached,used,'revive'),'revive');
    assert.deepEqual(states,[0,1,0,1,0]);
    const rescue=session('rescue');
    assert.equal(review(rescue,v,1),1);
    assert.equal(review(rescue,used,1),1);
    assert.equal(review(rescue,used,'move_out'),'move_out');
    const last={...used,items:{move_out:false,shuffle:true,revive:false}};
    assert.equal(review(rescue,last,1),1);
    assert.equal(review(rescue,{...last,active:18},1),1);
    assert.deepEqual(states.slice(5),[0,0,1,1,0]);
    assert.deepEqual(used,before);
}finally{delete globalThis.templatePick;}

// Cross-check the allocation-free bit sets against direct counting.
for(const n of [3,4,5,6,7])for(const held of [0,1,2])for(const free of [0,1,2,3]){
    const tray=[...Array(held).fill(16),...Array.from({length:n-held},(_,i)=>i+1)];
    const cards=[...Array.from({length:free},()=>({face:16,ready:true})),
        {face:16,ready:true,forecast:true},{face:16,ready:false}];
    for(const left of [18,21,96,165,168]){
        const available=n>=4 && n<=6 && left>=21 && left<=165;
        const expect=available && !(held+free>=3 && 3-held<=7-n);
        assert.equal(needsReview({...v,tray,cards},left),expect);
    }
}
assert.equal(needsReview({...v,items:{undo:true}},60),false);
assert.equal(needsReview({...v,items:{undo:true},undo:0},60),true);

function sample(wins,cost=100){
    return wins.map((w,b)=>Array.from({length:64},(_,i)=>({
        id:64*b+i,left:i<w?0:15,checked:1,tape:[1],times:[cost]
    })));
}
const select=options=>chooseReview('regular',{regular:sample([30,30]),...options}).plan;
assert.equal(select({late:sample([35,40]),pressure:sample([40,42],124)}),'late');
assert.equal(select({late:sample([35,40]),pressure:sample([40,42],102)}),'pressure');
assert.equal(select({late:sample([50,29])}),'regular');
assert.equal(select({late:sample([30,30])}),'regular');
assert.equal(select({late:sample([35,35],106)}),'regular');
assert.equal(select({late:sample([35,35]),rescue:sample([35,35],95)}),'rescue');
// A small lead in both batches may hide many reversals.
const noisy=sample([31,31]);
for(const batch of noisy)for(const [i,row] of batch.entries())row.left=i<33?15:0;
assert.equal(select({pressure:noisy}),'regular');
const duplicate=sample([30,30]);
duplicate[1][0].id=0;
assert.throws(()=>chooseReview('regular',{regular:duplicate}),/Overlapping/);
const slow=sample([45,45]);
for(const b of slow)for(const r of b.slice(0,4))r.times=[120];
assert.equal(select({late:slow}),'regular');
const unpaired=sample([32,36]);
unpaired[0].reverse();
assert.throws(()=>select({late:unpaired}),/paired/);
console.log('Layout matching, late decisions, cache, paired ranking and timing limits passed.');
