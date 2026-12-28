// Compare complete games on identical deals. The paired margin is a noise
// guard for selection, not a guarantee of the true win rate.
export function chooseReview(baseline,results){
    const ref=results[baseline];
    if(!ref || ref.length!==2 || !ref[0].length || ref[0].length!==ref[1].length)
        throw Error('Expected two equally sized batches');
    const deals=ref.flat();
    if(new Set(deals.map(r=>r.id)).size!==deals.length)throw Error('Overlapping batches');
    const scores={};
    for(const [plan,batches] of Object.entries(results)){
        if(batches.length!==ref.length)throw Error('Missing batch');
        let gains=0,losses=0,wins=0;
        const times=[];
        const delta=batches.map((batch,b)=>{
            if(batch.length!==ref[b].length)throw Error('Missing games');
            let d=0;
            for(const [j,r] of batch.entries()){
                const a=ref[b][j];
                if(r.id!==a.id || !Number.isSafeInteger(r.id) || !Number.isInteger(r.left) ||
                   r.left<0 || r.left%3 || !r.tape.length || !r.checked ||
                   r.times.length!==r.tape.length || r.times.some(t=>!Number.isFinite(t)||t<0))
                    throw Error('Inconsistent paired data');
                times.push(...r.times);
                if(!r.left)wins++;
                if(a.left && !r.left){ gains++;d++; }
                if(!a.left && r.left){ losses++;d--; }
            }
            return d;
        });
        times.sort((a,b)=>a-b);
        const mean=times.reduce((x,y)=>x+y,0)/times.length;
        const p95=times[Math.ceil(.95*times.length)-1];
        scores[plan]={wins,gains,losses,delta,mean,p95};
    }
    const base=scores[baseline];
    let plan=baseline;
    for(const [k,s] of Object.entries(scores)){
        if(k===baseline)continue;
        // Use one independent batch for confirmation. Require a net gain
        // of at least one paired standard error, and keep a latency budget.
        s.eligible=deals.length>=128 && s.delta.every(d=>d>0) &&
            s.gains-s.losses>=Math.sqrt(s.gains+s.losses) &&
            s.mean<=base.mean*1.05 && s.p95<=base.p95*1.10;
        const best=scores[plan];
        if(s.eligible && (s.wins>best.wins || (s.wins===best.wins && s.mean<best.mean)))plan=k;
    }
    return {baseline,plan,games:deals.length,scores};
}
