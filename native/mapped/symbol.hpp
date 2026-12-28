#pragma once
#include "interlocked_features.hpp"
namespace tiles::mapped::interlocked {
// One row per regular face, indexed from zero. Sum and maximum
// projections share weights so a recognizer's numbering has no special meaning.
constexpr int symCount = 16, symDim = 40, dsSize = 256;
struct Input {
    float x[dsSize], faces[symCount][symDim];
};
struct Symbols : Forecast {
    bool encode(const Public& p, Input& out) {
        if (!p.active || p.mode != Ordinary ||
            p.known.count() + p.reserve[0] + p.reserve[1] + p.reserve[2] > 62)
            return false;
        if (!state(p, out.x)) return false;
        int h = hand.size;
        u64 clearMask = legal(hand, 7 - h), extraMask = legal(hand, 10 - h);
        float room = 7 - h;
        int inventory = p.g->n / 45 * 3;
        int bag = p.active - h - buffer - p.known.count();
        int demand = bag;
        for (int f = 1; f <= symCount; f++) demand -= left[f];
        int priorities[18]{};
        for (int i = 0; i < h; i++) priorities[p.tray.face[i]] += i < 3 ? 1 : 0;
        float cross[3][6]{};
        int safe = 0, later = 0, looseFaces = 0, reserveFaces = 0;
        for (int f = 1; f <= symCount; f++) {
            auto& row = out.faces[f - 1];
            FeatureWriter<symDim> z{row};
            if (!sum[f] && !p.used[f]) {
                z.finish();
                continue;
            }
            int b = hand.count[f], need = 3 - b;
            int remain = sum[f];
            int owned = exposed[f];
            int least = 18, second = 18, third = 18;
            int peaks = 0, under = 0, spare = 0, locked = 0, loose = 0, fresh = 0;
            int reaches = 0, near = 0, opportunities = 0, good = 0, sure = 0;
            float score = 0, power = 0, deep = 0, free = 0, joints = 0;
            u64 involved = 0;
            each(members[f], [&](int j) {
                auto& a = t[j];
                int d = pop(a.take);
                if (d < least) {
                    third = second;
                    second = least;
                    least = d;
                } else if (d < second) {
                    third = second;
                    second = d;
                } else if (d < third)
                    third = d;
                if (d == 1) {
                    if (a.i >= S)
                        ++spare;
                    else {
                        peaks += a.group < 2;
                        loose += !a.work;
                    }
                    fresh += a.fresh;
                    reaches += a.reach;
                    free += a.free;
                    sure += !!(clearMask & bit(j));
                    good += !!(extraMask & bit(j));
                    deep += a.value;
                } else {
                    under += a.i >= S;
                    locked += a.i < S && d > 2;
                }
                near += d <= 2;
                opportunities += d <= room - (need > 1 ? need - 1 : 0);
                score += a.value / d;
                power += a.value;
                involved |= a.take & top;
                joints += float(pop(a.take & top)) / d;
            });
            int leastCost = 15, reachable = 0;
            auto record = [&](u64 v) {
                int d = pop(v);
                leastCost = std::min(leastCost, d);
                reachable += d <= room;
            };
            if (count[f] >= need)
                for (u64 a = members[f]; a; a &= a - 1) {
                    auto i = t[firstBit(a)].take;
                    if (need == 1) {
                        record(i);
                        continue;
                    }
                    for (u64 c = a & (a - 1); c; c &= c - 1) {
                        auto j = i | t[firstBit(c)].take;
                        if (need == 2) {
                            record(j);
                            continue;
                        }
                        for (u64 d = c & (c - 1); d; d &= d - 1) record(j | t[firstBit(d)].take);
                    }
                }
            safe += leastCost <= room;
            later += leastCost <= room + 3;
            looseFaces += loose > 0;
            reserveFaces += spare > 0;
            z(b == 1);
            z(b == 2);
            z(priorities[f]);
            z(f == p.undoFace && p.undo >= 0);
            z(owned);
            z(near - owned);
            z(count[f] - near);
            z(remain - count[f] - b);
            z(peaks);
            z(spare);
            z(under);
            z(loose);
            z(fresh);
            z(free);
            z(reaches * .4f);
            z(score);
            z(power);
            z(deep);
            z(least < 18 ? 1.f / least : 0);
            z(second < 18 ? 1.f / second : 0);
            z(third < 18 ? 1.f / third : 0);
            z(pop(involved));
            z(opportunities);
            z(sure);
            z(good);
            z(reachable);
            z(leastCost <= room);
            z(leastCost <= room + 3);
            z(leastCost <= room - 1);
            z(leastCost < 15 ? (leastCost - need) * .33f : 2);
            z(owned + b >= 3);
            z(owned + b == 2);
            z(remain % 3 == 2);
            z(remain >= 3);
            z(remain == 1);
            z(left[f] * .25f);
            z(left[f] * 8.f / std::max(1, bag));
            z(remain + p.used[f] <= inventory);
            z(p.used[f] * .0833333f);
            z(power > 0 && remain == 2);
            z.finish();
            cross[b][0] += leastCost > room;
            cross[b][1] += leastCost > room + 3;
            cross[b][2] += owned + b == 2 ? left[f] : 0;
            cross[b][3] += power * (leastCost > room);
            cross[b][4] += free * (leastCost > room);
            cross[b][5] += score * (remain < 3);
        }
        FeatureWriter<dsSize - outcomeSize> z{out.x + outcomeSize};
        for (auto& row : cross)
            for (auto v : row) z(v * .25f);
        z(safe);
        z(later);
        z(looseFaces);
        z(reserveFaces);
        z(p.active / 180.f);
        z(h);
        z(p.items.move);
        z(p.items.revive);
        z(p.items.undo);
        z(p.items.shuffle);
        z(p.undo >= 0 && p.items.undo);
        z(certain);
        z(demand * .1f);
        z(size * .1f);
        z.finish();
        return true;
    }
};
constexpr int symWidth = 24, symOutput = 16;
struct SymModel;
inline void initializeSymbols(SymModel&);
struct SymModel {
    SymModel() { initializeSymbols(*this); }
    Layer<symDim, symWidth> a;
    Layer<symWidth, symOutput> b;
    Layer<dsSize + symOutput * 2, 112> c;
    Layer<112, 48> d;
    Layer<48, 12> e;
    void eval(const Input& in, float* out) const {
        float x[dsSize + symOutput * 2]{};
        std::copy(in.x, in.x + dsSize, x);
        float u[symWidth], v[symOutput];
        for (auto& row : in.faces) {
            a.apply(row, u, false);
            b.apply(u, v);
            for (int k = 0; k < symOutput; k++) {
                auto val = std::max(0.f, v[k]);
                x[dsSize + k] += val * .25f;
                x[dsSize + symOutput + k] = std::max(x[dsSize + symOutput + k], val);
            }
        }
        float h[112], m[48];
        c.apply(x, h, false);
        d.apply(h, m);
        e.apply(m, out);
    }
};
#include "symbol.inc"
inline const SymModel& sym() {
    static const SymModel fitted;
    return fitted;
}
} // namespace tiles::mapped::interlocked
