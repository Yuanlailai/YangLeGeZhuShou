// Compare every first-pick score, including ties and rejected routes.
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {resolve} from 'node:path';
import {beamSearch} from '../../policy/supply_beam.mjs';
import {visiblePicks} from '../../policy/snapshot_sequence.mjs';

if(!process.argv[2]) throw Error('Expected a path to review.node');
const {visibleBeam}=createRequire(import.meta.url)(resolve(process.argv[2]));
assert.equal(typeof visibleBeam,'function');

// A click group is a prefix of the reviewed move's own route. The two
// index maps need not be in either score order or screenshot order.
{
    const cards=[1,1,1,2,2,2,3,4,5].map(face=>({face,parents:[]}));
    const view={cards,tray:[]};
    const frame={view,index:[4,6,5,0,2,1,3,7,8]};
    const observation={v:{active:48},index:[2,1,0,4,5,3,6,7,8]};
    const session={mappedOrdinary:true,observation,prefix:[0,1,2,3,4,5,6]};
    const picks=(opts={})=>visiblePicks({matched:true,session,frame},
        {index:5,scoreMode:'beam',...opts});
    const six=[5,6,4,2,1,0];
    assert.deepEqual(picks(),six);
    assert.equal(picks({index:6}),null);
    assert.equal(picks({risk:'probe'}),null);
    assert.equal(picks({item:'undo'}),null);
    observation.v.active=18;
    assert.equal(picks(),null);
    observation.v.active=48;
    cards[4].blind=true;
    assert.deepEqual(picks(),six.slice(0,3));
    cards[4].blind=false;
    cards[8].parents=[2];
    assert.deepEqual(picks(),six.slice(0,5));
    cards[8].parents=[];
    view.tray=[4,5,6,7];
    assert.deepEqual(picks(),six); // two triples with room between them
    view.tray.push(8);
    assert.equal(picks(),null); // picking the second card would fill the tray
    view.tray=[4,5,6];
    cards[3].face=3;
    assert.deepEqual(picks(),six.slice(0,4)); // stop before an unsafe tail
}
let calls=0;
globalThis.visibleBeam=buffer=>{
    calls++;
    const result=visibleBeam(buffer);
    assert.notEqual(result,-2);
    return result;
};
let seed=1821;
function random(n){
    seed=(Math.imul(seed,1664525)+1013904223)>>>0;
    return Math.floor(n*seed/4294967296);
}
function compare(v,paths,depths,opt,supported=true){
    const before=calls;
    function evaluate(nativeBeam){
        const firstScores=Array(v.cards.length);
        let best;
        const route=[];
        const chosen=beamSearch(v,paths,depths,{...opt,nativeBeam,firstScores,route,report:x=>best=x});
        assert.ok(route.length<=6 && new Set(route).size===route.length);
        assert.equal(route[0]??-1,chosen);
        return {chosen,firstScores,best,route};
    }
    assert.deepEqual(evaluate(true),evaluate(false));
    assert.equal(calls,before+Number(supported));
}

const base={steps:14,width:36,cost:2,discount:.96,cover:-2};
for(let j=0;j<180;j++){
    const n=[1,8,19,32,33,64,65,96,97][j%9];
    const cards=[], paths=[], depths=[], leaf=Array(n).fill(true);
    const tray=Array.from({length:j%7},(_,k)=>1+(k+(j%3?0:k))%5);
    for(let i=0;i<n;i++){
        const known=!i || random(8)>0;
        const path=known?[i]:null;
        if(known && i && random(4)){
            // Include high-index ready cards as blockers too.
            const p=random(i);
            if(paths[p] && paths[p].length<10){
                path.push(...paths[p]);
                leaf[p]=false;
            }
        }
        paths.push(path);
        cards.push({id:i,face:known?1+random(17):0,ready:path?.length===1});
        depths.push(j%4?random(10)+Math.sqrt(random(30)):0);
    }
    const v={tray,cards,lastUndo:j%2?0:null};
    compare(v,paths,depths,{...base,leaf,wideBeam:true,
        width:[1,8,36,28][j%4],steps:j%5?14:1,transferCost:j%3?48:0,
        stranded:j%4?3:0,variety:-.8,supply:1.1,extra:j%7?0:3},n<=96);
}
const v={tray:[1,1],cards:[{id:1,ready:true,face:1},{id:2,ready:true,face:1}]};
for(const other of [{},{exposure:2},{reserve:1},{pairDebt:.5},{safety:1},{diversity:1}]){
    compare(v,[[0],[1]],[0,0],{...base,leaf:[true,true],...other},!Object.keys(other).length);
}
// A host unable to accept the request must fall back to JS.
globalThis.visibleBeam=()=>-2;
compare(v,[[0],[1]],[0,0],{...base,leaf:[true,true]},false);
for(const bytes of [0,7,8*14,8*20,8*(14+6*97)]) assert.equal(visibleBeam(new ArrayBuffer(bytes)),-2);
const bad=new Float64Array(20);
bad.set([36,14,7,0,0,0,0,-2,.72,.24,0,0,0,.96,1,1,2,0,0,0]);
for(const [i,x] of [[0,37],[1,Infinity],[5,-1],[14,18],[15,NaN],[17,1],[18,2**32]]){
    const copy=bad.slice();
    copy[i]=x;
    assert.equal(visibleBeam(copy.buffer),-2);
}
console.log(calls,'native visible searches matched JS, fallback and buffer checks passed.');
