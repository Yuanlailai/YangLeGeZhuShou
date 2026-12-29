import {insert} from './screen_hint_session.mjs';

// Only examine unsuccessful observations. Coordinates and face IDs are
// already aligned to the last verified session, including reserve columns.
const tops=view=>view.cards.filter(c=>!c.parents.length);
const near=(a,b,pitch)=>!!a.reserve===!!b.reserve &&
    Math.max(Math.abs(a.x-b.x),Math.abs(a.y-b.y))<pitch;
const point=c=>[c.x,c.y,c.face,c.reserve?'reserve':c.blind?'stack':'board'];
const same=(a,b)=>a.length===b.length && a.every((f,i)=>b[i]===f);
const ordinary=c=>!c.marked && c.gold==null && !c.stack?.bolts?.length && c.face>=1 && c.face<=16;

const stationary=(c,t,pitch)=>near(c,t,.035*pitch) && t.face===c.face &&
    !!t.blind===!!c.blind && c.stack?.remaining===t.stack?.remaining &&
    c.rim?.count===t.rim?.count;

// A cloud layout can agree with the opening but predict a lower tile on
// empty ground. Ask the capture layer to check that exact site. A failed
// projection or a missing icon alone is never evidence of an empty site.
export function missingMapTop(game,input){
    const old=game.frame?.view, s=game.session;
    if(!game.matched || game.history?.original?.cloud?.mode!=='ordinary' || !s.mappedOrdinary ||
       !old?.tray.length || game.awaitingMove || game.simulating || game.paid ||
       input.returned || input.confirmPick!=null || input.spent?.length ||
       input.pendingShuffle || input.colorFaces?.length || input.reviveUncertain ||
       input.tray.length!==old.tray.length+1 || input.tray.length>=7 ||
       Math.abs(input.pitch-s.pitch)>2 || s.columns.size ||
       !old.cards.concat(input.cards).every(c=>!c.reserve && ordinary(c)))return null;
    const before=tops(old),after=tops(input),left=new Set(before);
    if(after.length<4 || before.length!==after.length+1)return null;
    for(const n of after){
        const found=before.filter(c=>stationary(c,n,s.pitch));
        if(found.length!==1 || !left.delete(found[0]))return null;
    }
    const [pick]=left;
    if(pick.blind || !same(insert(old.tray,pick.face),input.tray))return null;
    const {slots,taken}=game.round;
    const revealed=slots.filter(([,,,parents],i)=>!taken.has(i) &&
        parents.includes(pick.slot) && parents.every(j=>j===pick.slot || taken.has(j)));
    if(revealed.length!==1 || revealed[0][2])return null;
    const [x,y]=revealed[0];
    if(after.some(c=>near(c,{x,y},.9*s.pitch)))return null;
    return [Math.round(x),Math.round(y)];
}

// Identical tops after one pick are ambiguous even if a hint pointed
// at one of them. Keep just one pending observation per verified frame.
export function repeatCandidates(game,input){
    const s=game.session, old=game.frame?.view;
    if(!old || game.simulating || game.paid || input.confirmPick!=null || input.returned ||
       input.spent?.length || input.pendingShuffle || input.colorFaces?.length ||
       s.mode!=='ordinary' || s.activeGold || s.world.colors.known.size ||
       game.history?.pendingReveal!=null || Math.abs(input.pitch-s.pitch)>4)return null;
    if(old.tray.length>=7 || input.tray.length>=7 || !old.tray.concat(input.tray).every(f=>f>=1 && f<=16) ||
       !old.cards.every(ordinary) || !input.cards.every(ordinary))return null;
    const before=tops(old), after=tops(input);
    if(before.length!==after.length || !before.every(c=>after.filter(t=>stationary(c,t,s.pitch)).length===1))return null;
    const possible=before.filter(c=>same(insert(old.tray,c.face),input.tray));
    if(possible.length<2 || possible.length>16 || possible.some(c=>c.blind))return null;
    const candidates=possible.filter(c=>game.project(input,c));
    return candidates.length>1 ? {face:candidates[0].face,candidates,tray:input.tray} : null;
}

// In a continuously observed round a single transfer cannot put two
// layers in a reserve column. A visible survivor rules out that source.
export function singleBoardSource(game,input,pending){
    const s=game.session;
    if(!pending || !game.history?.file || game.matched ||
       !(s.items.move_out || s.items.revive) || input.reviveUncertain)return null;
    const left=pending.candidates.filter(c=>!c.reserve ||
        s.columns.get(Math.round(c.x/s.pitch))?.length!==1);
    if(left.length!==1 || left[0].reserve)return null;
    const value=left[0],frame=game.project(input,value);
    if(!frame || game.history.missingReveals(frame.view,value).length)return null;
    return {frame,card:{value,index:game.frame.view.cards.indexOf(value)},hand:input.tray};
}

// Two identical picks at one site are indistinguishable from picks at two
// separate sites unless an exact layout can rule out every alternative.
// Re-project both layers from scratch, including during checkpoint replay.
export function followRepeat(game,input,waiting){
    if(!game.matched || input.tray.length>=7 || input.spent?.length ||
       input.returned || input.pendingShuffle || input.confirmPick!=null ||
       !input.cards.every(ordinary) || input.colorFaces?.length)return null;
    const old=game.frame.view, pitch=game.session.pitch;
    const middle=input.repeatTray??waiting?.tray;
    if(!Array.isArray(middle))return null;
    const interim={...input,cards:old.cards,tray:middle};
    const pending=waiting??repeatCandidates(game,interim);
    if(!pending || !same(insert(middle,pending.face),input.tray) ||
       game.session.mode!=='ordinary' || game.session.activeGold ||
       Math.abs(pitch-input.pitch)>4 || game.history?.pendingReveal!=null ||
       pending.candidates.some(c=>c.reserve))return null;
    const now=tops(input), before=tops(old);
    if(now.length!==before.length-1 || now.length<3)return null;
    const gone=before.filter(c=>!now.some(t=>stationary(c,t,pitch)));
    if(gone.length!==1 || !pending.candidates.includes(gone[0]))return null;
    const [site]=gone, {round,session}=game;
    let solution=null;
    for(const first of pending.candidates){
        const projected=game.project(interim,first);
        if(!projected)return null;
        const second=tops(projected.view).find(c=>near(c,site,pitch*.035));
        if(!second || second.blind || second.face!==first.face)continue;
        const taken=new Set(round.taken).add(first.slot).add(second.slot);
        const frame=round.project({...input,pitch},taken);
        if(!frame)continue;
        if(solution)return null;
        const id=session.token(first), nextId=session.token(second);
        const cards=session.observation.v.cards.map(c=>c.id===id?{...c,id:nextId}:c);
        solution={frame,repeatTray:middle,gap:[
            {card:first,id,tray:old.tray},
            {card:second,id:nextId,tray:middle,cards}
        ]};
    }
    return solution?.gap[0].card===site ? solution : null;
}

export function comparePicks(game,input,pending,missingSite){
    const old=game.frame.view, pitch=game.session.pitch;
    const before=tops(old), after=tops(input);
    const changed=before.filter(c=>!after.some(n=>near(c,n,.1*pitch) && n.face===c.face));
    const revealed=after.filter(c=>!before.some(n=>near(c,n,.1*pitch) && n.face===c.face));
    const triple=changed.length===1 && old.tray.length===input.tray.length+2 &&
        same(insert(old.tray,changed[0].face),input.tray);
    const striped=triple && (changed[0].stack?.remaining??changed[0].rim?.count)>1;
    const reserve=cards=>cards.filter(c=>c.reserve).sort((a,b)=>a.x-b.x).map(c=>c.face);
    const reason=game.history?.pendingReveal!=null ? 'color' :
        pending ? 'repeat' : input.spent?.length || !same(reserve(before),reserve(after)) ? 'transfer' :
        missingSite ? 'mapReveal' :
        triple && game.awaitingMove ? (striped ? 'tripleStack' : 'tripleMotion') :
        game.awaitingMove ? 'motion' : changed.length || revealed.length ? 'board' : 'tray';
    return {pitch,before:before.map(point),after:after.map(point),beforeTray:old.tray,afterTray:input.tray,
        lost:changed.map(point),revealed:revealed.map(point),
        candidates:pending?.candidates.map(point)??[],reason};
}
