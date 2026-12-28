#pragma once
#include "continuation.hpp"
#include "visible_routes.hpp"
namespace tiles::mapped::interlocked {
// The policy predicts the next move from the current view. A sample's
// hidden assignments are never passed to it, even at the last simulated step.
struct Agent : PositionFeatures {
    Strategy beam;
    int basis, order[64], candidates;
    float priority[64];
    PolicyInputs here;
    Competent standby;

    int action(int j) const { return outcome(order[j]); }
    void extract(const Public& p, PolicyInputs& item) {
        const auto& h = p.tray;
        const int held = h.n;
        auto& d = beam.d;
        auto& q = beam.pick;
        auto opt = narrowPlan(p);
        opt.width = 9;
        opt.steps = std::min(10, p.active);
        bool ok = d.prepare(p, opt);
        if (ok) beam.b.search<true>(d, p, opt, q);
        basis = ok && q.chosen >= 0 ? d.t[q.chosen].site : STOP;
        auto m = p.items;

        routes();
        context(p, item.context);
        FeatureWriter<policyContext - contextSize> xx{item.context + contextSize};
        auto bounded = [](float v) { return std::clamp(v, -3.f, 3.f); };
        xx(opt.transfer);
        xx(ok);
        xx(basis >= 0);
        if (ok) {
            xx(q.layers * .1f);
            xx(q.clears * .33f);
            xx(bounded(q.score * .04f));
            for (float v : q.ceil) xx(bounded((v - q.score) * .06f));
        } else
            for (int i = 0; i < 6; i++) xx(0);
        int news = 0, total = 0, pairs = 0, triples = 0, points = 0;
        for (int j = 0; j < r; j++) {
            auto& u = t[j];
            news += u.fresh > u.dark;
            total += u.fresh - u.dark;
            pairs += sum[u.f] == 2;
            triples += sum[u.f] >= 3;
            points += u.work && hand.count[u.f];
        }
        xx(news * .25f);
        xx(total * .25f);
        xx(pairs * .2f);
        xx(triples * .2f);
        xx(points * .33f);
        xx(m.move || m.revive);
        xx(held == 3);
        xx(held == 4);
        xx(held < 2);
        xx(m.move && held >= 3);
        xx(m.undo && p.undo >= 0 && p.undo >= S);
        xx(m.shuffle && held >= 4);
        xx(m.undo && p.undo >= 0 && sum[p.undoFace] >= 3);
        xx(m.undo && p.undo >= 0 && h.count[p.undoFace] == 2);
        int freeLeaves = 0, leaves = 0, can = 0;
        for (int j = 0; j < n; j++) {
            auto& u = t[j];
            freeLeaves += !u.work && j < r;
            leaves += !u.work;
            can += sum[u.f] >= 3;
        }
        xx(freeLeaves * .1f);
        xx(leaves * .1f);
        xx(can * .1f);
        xx(p.active <= 75);
        xx(p.active <= 33);
        xx(p.lastUndo >= 0);
        xx(m.revive + m.move);
        xx(m.undo + m.shuffle);
        xx(certain && held >= 4);
        xx.finish();
        for (int i = 0; i < size; i++) {
            order[i] = i;
            int j = picks[i].id;
            if (j < 0) {
                priority[i] = 90;
                continue;
            }
            auto& u = t[j];
            float score = opt.transfer ? picks[i].plan[1].merit : picks[i].plan[0].merit;
            int e = ok ? d.ix[u.i] : -1;
            if (e >= 0 && e < d.r) score += .075f * std::clamp(q.best[e] - q.score, -40.f, 0.f);
            priority[i] = score + u.value * .55f + .4f * (u.fresh - u.dark) + .42f * (u.free > 0) +
                          .24f * (held >= 4 && h.count[u.f]) + 8 * (h.count[u.f] == 2) +
                          10 * (basis == u.i);
        }
        candidates = std::min(policyOptions, size);
        if (size > policyOptions)
            std::partial_sort(order, order + policyOptions, order + size,
                              [&](int i, int j) { return priority[i] > priority[j]; });

        for (int k = 0; k < candidates; k++) {
            int z = order[k], j = picks[z].id;
            describe(p, z, item.x[k]);
            FeatureWriter<policyAction - actionSize> x{item.x[k] + actionSize};
            if (j < 0) {
                x.finish();
                continue;
            }
            auto& u = t[j];
            int f = u.f;
            int e = ok ? d.ix[u.i] : -1;
            x(basis == u.i);
            if (e >= 0 && e < d.r && q.path[e].len) {
                auto& b = q.path[e];
                x(1);
                x(bounded(q.best[e] * .04f));
                x(bounded((q.best[e] - q.score) * .10f));
                x(q.best[e] >= q.score - 2);
                x(q.best[e] >= q.score - 5);
                x(b.len * .1f);
                x(b.cost * .25f);
                x(b.load * .2f);
                x(b.secure);
                x(b.hold);
                x(b.unsupported * .5f);
                x(b.solo * .33f);
                x(b.duo * .33f);
                x(b.top * .1f);
                x(b.park);
                x(bounded(d.t[e].gain * .1f));
                x(bounded(d.t[e].firstBonus * .2f));
            } else
                for (int w = 0; w < 17; w++) x(0);
            for (int bound : {1, 2, 4}) {
                int count = 0, access = 0, pieces = 0, pairs = 0, outs = 0, open = 0, latest = 0,
                    reward = 0;
                float energy = 0;
                for (int s = r; s < n; s++) {
                    if (!(t[s].take & bit(j)) || pop(t[s].take) > bound + 1) continue;
                    auto& w = t[s];
                    int g = w.f;
                    ++count;
                    energy += w.value;
                    pieces += h.count[g] + exposed[g] + 1 >= 3;
                    latest += g == f;
                    pairs += h.count[g] + (g == f) == 1;
                    outs += h.count[g] + (g == f) == 2;
                    access += sum[g] >= 3;
                    open += !!w.work;
                    reward += h.count[g] + exposed[g];
                }
                x(count * .5f);
                x(energy * .5f);
                x(pieces);
                x(latest);
                x(pairs);
                x(outs);
                x(access * .5f);
                x(open * .5f);
                x(reward * .5f);
            }
            int copies = 0, pairs = 0, empty = 0, near = 0, high = 0, early = 0, heldF = h.count[f];
            float squares = 0;
            each(members[f] & ~bit(j), [&](int s) {
                auto& w = t[s];
                int cost = pop(w.take & ~bit(j));
                copies += !w.work && cost == 1;
                empty += !w.work;
                pairs += w.group == u.group;
                near += cost <= 3;
                high += cost > 4;
                early += w.value >= .7f;
                squares += w.value * w.value;
            });
            x(copies);
            x(empty);
            x(pairs);
            x(near);
            x(high);
            x(early);
            x(squares * .4f);
            x(f == p.undoFace && p.undo >= 0);
            x(heldF + exposed[f] == 2);
            x(heldF + count[f] == 2);
            x(heldF + exposed[f] > 3);
            x(left[f] / (1.f + p.active - buffer - held - p.known.count()) * 6);
            x(u.fresh - u.dark);
            x(u.free - u.fresh + u.dark);
            x(u.free > 1);
            x(u.fresh > 1);
            x(u.dark > 0);
            x(u.work && !u.free);
            x(u.value > .9f && early);
            x.finish();
        }
    }
    int select(const Public& p) {
        if (p.tray.n >= 7 || p.active < 18 || p.active > 195 || !options(p))
            return standby.review(p, base(p));
        if (size == 1) return outcome(0);
        extract(p, here);
        float q[policyOptions];
        weights().actor.predict(here, candidates, q);
        return action(int(std::max_element(q, q + candidates) - q));
    }
};

// Evaluate both interlocked regions and the supply of accessible cards
// separately from the cost of completing known triples.
struct Forecast : PositionFeatures {
    struct Part {
        int live, known, seen, heads, takers, gates, desc, free, near, bulk, joint;
    };
    // Report an unsupported position explicitly, including when no move
    // could keep this rollout alive. Do not infer validity from a feature.
    bool state(const Public& p, float* out) {
        if (!options(p)) return false;
        int h = p.tray.n;
        for (int k = 0; k < 2; k++) {
            reset(50);
            first[k] = run(hand, 0, 7 + 3 * k);
        }
        context(p, out);
        FeatureWriter<outcomeSize - contextSize> x{out + contextSize};
        int unknown = p.active - h - buffer - p.known.count();
        int middle = 0, lo = 5000, hi = -5000;
        p.live.each([&](int i) {
            auto& s = p.g->slot[i];
            if (!s.blind && s.span > 30) {
                lo = std::min(lo, along(s));
                hi = std::max(hi, along(s));
            }
        });
        middle = lo + hi;
        Part parts[4]{};
        int maskCount[5]{}, knownDebt = 0, unseenDebt = 0;
        p.live.each([&](int i) {
            auto& s = p.g->slot[i];
            auto& part = parts[s.blind ? 2 : s.span > 30 ? (2 * along(s) > middle) : 3];
            ++part.live;
            int w = s.covering(p.live);
            part.heads += !w;
            part.gates += !w && s.children.count() >= 2;
            part.takers += !w && s.work;
            part.known += p.known.test(i);
            int d = (s.ancestors & p.live).count();
            part.desc = std::max(d, part.desc);
            part.free += d <= 1;
            part.near += d <= 3;
            part.bulk += d <= 7;
            part.joint += w >= 2 && d <= 6;
            if (d <= 4) ++maskCount[d];
            if (d <= 7 && !p.known.test(i)) unseenDebt += d;
            if (p.known.test(i)) {
                knownDebt += d;
                if (d <= 4) ++part.seen;
            }
        });
        if (parts[0].live > parts[1].live) std::swap(parts[0], parts[1]);
        for (auto& u : parts) {
            x(u.live * .035f);
            x(u.heads * .25f);
            x(u.takers * .25f);
            x(u.gates * .5f);
            x(u.known * .13f);
            x(u.desc * .03f);
            x(u.free * .2f);
            x(u.near * .125f);
            x(u.bulk * .09f);
            x(u.joint * .2f);
            x(u.seen * .15f);
        }
        for (int i : maskCount) x(i * .17f);
        x(knownDebt * .025f);
        x(unseenDebt * .025f);
        int burden = 0, removable = 0, needs = 0, natural = 0;
        for (int f = 1; f < K; f++) {
            int need = 3 - hand.count[f];
            int cost = 12;
            auto a = members[f];
            for (; a; a &= a - 1) {
                u64 i = t[firstBit(a)].take;
                if (need == 1) {
                    cost = std::min(cost, pop(i));
                    continue;
                }
                for (u64 b = a & (a - 1); b; b &= b - 1) {
                    u64 j = i | t[firstBit(b)].take;
                    if (need == 2) {
                        cost = std::min(cost, pop(j));
                        continue;
                    }
                    for (u64 c = b & (b - 1); c; c &= c - 1)
                        cost = std::min(cost, pop(j | t[firstBit(c)].take));
                }
            }
            burden += hand.count[f] * (cost - need);
            removable += cost + h <= 7;
            needs += cost + h <= 10;
            natural += cost + h <= 6;
        }
        x(removable * .4f);
        x(needs * .25f);
        x(natural * .4f);
        x(burden * .025f);
        for (int cap = 7; cap <= 10; cap++) {
            u64 m = legal(hand, cap - h);
            int opens = 0, discovery = 0, gates = 0, survive = 0;
            float power = 0;
            each(m, [&](int j) {
                auto& a = t[j];
                opens += a.free > 0;
                discovery += a.fresh > 0;
                gates += a.group < 2;
                survive += a.work != 0;
                power += a.value;
            });
            x(pop(m) * .1f);
            x(m != 0);
            x(opens * .16f);
            x(discovery * .2f);
            x(gates * .25f);
            x(power * .15f);
            x(survive * .13f);
        }
        for (int d : {1, 2, 4, 18}) {
            float weight = 0, pairs = 0, singles = 0, pay = 0, flex = 0, odds = 0, need = 0, extra = 0;
            int debt = 0, pending = 0, easy = 0, draw = 0, types = 0;
            for (int f = 1; f < K; f++) {
                int h = hand.count[f], a = h;
                float benefit = 0;
                each(members[f], [&](int j) {
                    auto& u = t[j];
                    if (pop(u.take) <= d) {
                        ++a;
                        benefit += u.value;
                    }
                });
                if (a == 0) continue;
                float p = float(left[f]) / std::max(1, unknown);
                types++;
                weight += benefit;
                if (a >= 3) {
                    pay += benefit;
                    easy++;
                } else if (a == 2) {
                    pairs += benefit;
                    flex += h ? 1 : .5f;
                    odds += p;
                    need += h * p;
                    draw += left[f];
                } else {
                    singles += benefit;
                    extra += p * p;
                }
                debt += h && a < 3;
                pending += a < 3 && a == h;
            }
            x(weight * .1f);
            x(pay * .2f);
            x(pairs * .25f);
            x(singles * .25f);
            x(flex * .3f);
            x(odds * 4);
            x(need * 5);
            x(extra * 10);
            x(draw * .1f);
            x(types * .1f);
            x(debt * .4f);
            x(pending * .33f);
            x(easy * .25f);
        }
        x(p.active <= 60);
        x(p.active <= 36);
        x(unknown * .025f);
        x(unknown <= 6);
        x(n * .04f);
        x(big * .04f);
        x(unknown == 0);
        x(unknown <= 16);
        x.finish();
        return true;
    }
};

} // namespace tiles::mapped::interlocked
