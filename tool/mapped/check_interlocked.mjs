// Synthetic blocking graphs exercise the trigger without shipping any daily deal.
import assert from 'node:assert/strict';
import {prepareShape} from '../../policy/gold_open_play.mjs';
import {interlockedPiles,layoutKey,ordinaryPlan,review} from '../../policy/template_review.mjs';

function layout(groups,{blind=false,joined=false,levels=22,width=3}={}){
    const sequence=[],blockers=[];
    for(let level=0;level<levels;level++){
        for(let group=0;group<groups;group++)for(let offset=0;offset<width;offset++){
            const previous=sequence.length-groups*width;
            const above=level?[previous]:[];
            if(level && offset+1<width)above.push(previous+1);
            if(joined && level && group && offset===0)above.push(previous-1);
            sequence.push([offset+group*width,level,blind && group===0?2:1]);
            blockers.push(above);
        }
    }
    return prepareShape({sequence,blockers});
}

const deep=layout(2,{levels:32});
assert.equal(interlockedPiles(deep),true);
assert.equal(interlockedPiles(deep),true);
for(const shape of [
    layout(1),layout(3),layout(4),layout(2,{levels:14}),layout(2,{blind:true}),
    layout(2,{joined:true}),layout(2,{width:1}),
])assert.equal(interlockedPiles(shape),false);

const view={
    active:192,tray:[1,2,3,4,5],items:{move_out:true,revive:true,undo:true,shuffle:true},
    cards:[{id:11,face:2,ready:true},{id:12,face:1,ready:true},{id:13,face:3,ready:false}],
};
const snapshot=structuredClone(view);
function synthetic(shape,scale){
    const slots=shape.sequence.map(([x,y],i)=>[21+x*scale,37+y*scale/2,false,shape.blockers[i]]);
    const live=new Uint8Array(slots.length).fill(1);
    const memory={shape,live,slots:new Map([[11,0],[12,1],[13,2]])};
    return {mappedOrdinary:true,base:{memory},round:{slots},pitch:80,
        faces:new Map(),columns:new Map(),totals:new Uint8Array(18)};
}
try {
    for(const plan of ['twin','opening','regular','late','pressure','rescue','invalid']){
        const session=synthetic(deep,82);
        session.reviewV1={layout:layoutKey(session.round.slots,80),plan};
        assert.equal(ordinaryPlan(session),['opening','regular'].includes(plan)?plan:'twin');
    }
    for(const scale of [77,79.5,80,82,83]){
        const session=synthetic(deep,scale);
        let calls=0;
        globalThis.templatePick=(layout,state)=>{
            const data=new Int32Array(state),coordinates=new Int32Array(layout);
            assert.equal(data[59],1);
            assert.equal(coordinates[5],8);
            assert.equal(coordinates.at(-4),124); // full height at half-tile spacing
            assert.equal(data[64+3],256); // present but never observed
            calls++;
            return calls===1?1:calls===2?2:-104;
        };
        assert.equal(review(session,view,11),12);
        assert.equal(review(session,view,11),12);
        assert.equal(calls,1);
        assert.equal(review(session,view,12),12); // covered suggestion
        assert.equal(review(session,view,11),11); // opening cannot spend a shuffle
        assert.equal(review(session,view,'shuffle'),'shuffle');
        assert.equal(review(session,view,'revive'),'revive');
        assert.equal(review(session,view,13),13);
        assert.equal(calls,3);
        const spent={...view,items:{...view.items,revive:false}};
        assert.equal(review(session,spent,11),'shuffle');
        assert.equal(calls,4);
        assert.deepEqual(view,snapshot);
    }
    // A special layout may compare a valid item before a revive. Never
    // return an unavailable item or undo a move the session cannot locate.
    {
        const active=synthetic(deep,80);
        const tight={...view,active:120};
        let code=-104,visits=0;
        globalThis.templatePick=(layout,state)=>{
            visits++;
            assert.equal(new Int32Array(state)[59],1);
            return code;
        };
        assert.equal(review(active,tight,11),'shuffle');
        code=-102;
        assert.equal(review(active,tight,'shuffle'),'move_out');
        assert.equal(review(active,{...tight,items:{...tight.items,move_out:false}},12),12);
        code=-103;
        assert.equal(review(active,tight,12),12);
        code=-104;
        assert.equal(review(active,{...tight,active:165},12),'shuffle');
        assert.equal(review(active,{...tight,active:168},12),12);
        assert.equal(review(active,{...tight,active:18},12),12);
        assert.equal(review(active,{...tight,tray:[1,2,3]},12),12);
        assert.equal(visits,8);
        assert.deepEqual(view,snapshot);
    }

    const ordinary=synthetic(layout(3),83);
    let calls=0;
    globalThis.templatePick=(layout,state)=>{
        calls++;
        assert.equal(new Int32Array(state)[59],0);
        // Leave the original projection alone for other shapes.
        assert.equal(new Int32Array(layout).at(-4),Math.round(21*4*83/80));
        return -1;
    };
    assert.equal(review(ordinary,view,11),11);
    assert.equal(review({...ordinary,mappedOrdinary:false},view,11),11);
    assert.equal(calls,1);

    // A pitch outside the template tolerance or a single off-grid slot
    // must not rescale the rest of the board.
    for(const scale of [82,85]){
        const session=synthetic(deep,scale);
        if(scale===82)session.round.slots[1][0]+=.3;
        globalThis.templatePick=(layout,state)=>{
            calls++;
            assert.equal(new Int32Array(state)[59],1);
            assert.equal(new Int32Array(layout).at(-4),Math.round(31*4*scale/80));
            return -1;
        };
        assert.equal(review(session,view,11),11);
    }
    assert.equal(calls,3);
    const color=synthetic(deep,82);
    color.mappedOrdinary=false;
    color.mappedColor=true;
    color.world={colors:{taken:[],known:new Set(),shown:0}};
    globalThis.templatePick=(layout,state)=>{
        const words=new Int32Array(state);
        assert.equal(words[0],1);
        assert.equal(words[59],0);
        calls++;
        return -1;
    };
    assert.equal(review(color,view,11),11);
    assert.equal(calls,4);
} finally {
    delete globalThis.templatePick;
}
console.log('Interlocked pile detection, projection and public-view checks passed.');
