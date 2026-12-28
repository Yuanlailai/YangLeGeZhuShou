#pragma once
#include "interlocked_models.hpp"

namespace tiles::mapped::interlocked {
// At most 62 visible cards, including parked ones. The mask for a card
// includes the card itself and all the known blockers that must go first.
// Skip cards whose full set of blockers has not been seen.
struct VisiblePlan {
    struct Tile {
        u64 take;
        float value;
        int i, f;
        int work, group;
        int fresh, free, dark, reach;
    };
    Tile t[64];
    u64 members[K], top;
    int index[R], n, r, count[K], exposed[K], left[K], sum[K];
    struct Hand {
        u8 count[K];
        int size;
    };
    Hand hand;
    // Present the two long piles to the encoders in the same
    // orientation as in the training layouts, using only the geometry.
    bool verticalAxis = true;
    int across(const Slot& s) const { return verticalAxis ? s.x : s.y; }
    int along(const Slot& s) const { return verticalAxis ? s.y : s.x; }
    int center[2], blinds[2], loose, buffer, stacks, big;
    static constexpr int limits[2] = {15, 7};
    static constexpr int cacheSize = 1024;
    struct Info {
        u64 set;
        float merit;
        int size;
    };
    struct Memo {
        u64 key;
        int when;
        Info res;
    };
    Memo memo[cacheSize]{};
    int generation = 0, budget;
    static constexpr u64 bit(int j) { return u64(1) << j; }
    template <class Fn> static void each(u64 a, Fn f) {
        for (; a; a &= a - 1) f(firstBit(a));
    }
    bool init(const Public& p) {
        int hold = p.reserve[0] + p.reserve[1] + p.reserve[2];
        if (p.known.count() + hold > 62 || p.ready.count() + hold > 60 || !p.ready.any() || p.tray.n >= 7)
            return false;
        hand.size = p.tray.n;
        std::copy(p.tray.count, p.tray.count + K, hand.count);
        std::fill(members, members + K, 0);
        std::fill(index, index + R, -1);
        std::fill(sum, sum + K, 0);
        center[0] = center[1] = blinds[0] = blinds[1] = loose = stacks = big = 0;
        buffer = hold;
        int xmin = 4096, xmax = -4096, ymin = 4096, ymax = -4096;
        p.live.each([&](int i) {
            auto& s = p.g->slot[i];
            xmin = std::min(xmin, across(s));
            xmax = std::max(xmax, across(s));
            if (s.span > 30 && !s.blind) {
                ymin = std::min(ymin, along(s));
                ymax = std::max(ymax, along(s));
                big = std::max(big, s.work);
            }
        });
        bool vertical = ymax - ymin >= xmax - xmin - 10;
        auto group = [&](int i) {
            auto& s = p.g->slot[i];
            return s.blind       ? 2 + (across(s) * 2 > xmin + xmax)
                   : s.span > 30 ? int(vertical ? along(s) * 2 > ymax + ymin : across(s) * 2 > xmin + xmax)
                                 : 4;
        };
        p.live.each([&](int i) {
            int a = group(i);
            if (a < 2)
                center[a]++;
            else if (a < 4)
                blinds[a - 2]++;
            else
                loose++;
        });
        n = 0;
        auto add = [&](int i, u64 need) {
            int j = n++, f = p.face[i];
            index[i] = j;
            members[f] |= bit(j);
            auto& u = t[j];
            u = {};
            u.take = need | bit(j);
            u.i = i;
            u.f = f;
            if (i >= S) {
                u.group = 5;
                u.work = (i % 2);
                u.value = u.work ? .3f : .02f;
                u.free = u.work;
                return;
            }
            auto& s = p.g->slot[i];
            u.work = s.work;
            u.group = group(i);
            if (u.group < 2) {
                u.value = .64f + .033f * std::min(s.height, 10) + .012f * std::min(s.work, 15);
            } else if (u.group < 4) {
                u.value = .24f + .062f * std::min(s.work, 9);
            } else
                u.value = .055f + .085f * std::min(s.work, 6);
            if (!s.work) u.value = 0;
            if (!need) {
                Mask live = p.live;
                live.clear(i);
                (s.under & live).each([&](int k) {
                    auto& c = p.g->slot[k];
                    bool ready = !(c.blockers & live).any();
                    u.free += ready;
                    if (!p.known.test(k) && (ready || p.g->visible(c, live))) {
                        u.fresh++;
                        u.dark += !ready;
                    }
                });
            }
        };
        p.ready.each([&](int i) { add(i, 0); });
        for (int c = 0; c < 3; c++) {
            if (p.reserve[c]) add(p.top(c), 0);
            stacks += p.reserve[c] == 2;
        }
        r = n;
        top = bit(r) - 1;
        p.known.each([&](int i) {
            sum[p.face[i]]++;
            if (p.ready.test(i)) return;
            u64 need = 0;
            (p.g->slot[i].parents & p.live).each([&](int k) {
                need |= index[k] < 0 ? bit(63) : t[index[k]].take;
            });
            if (!(need & bit(63))) {
                add(i, need);
                each(need & top, [&](int j) { ++t[j].reach; });
            }
        });
        for (int c = 0; c < 3; c++) {
            if (p.reserve[c] == 2) add(p.top(c) - 1, bit(index[p.top(c)]));
            for (int i = 0; i < p.reserve[c]; i++) sum[p.face[S + c * 2 + i]]++;
        }
        int mean = p.g->n / 45 * 3;
        for (int f = 1; f < K; f++) {
            count[f] = pop(members[f]);
            exposed[f] = pop(members[f] & top);
            sum[f] += hand.count[f];
            left[f] = std::max((3 - sum[f] % 3) % 3, mean - sum[f] - int(p.used[f]));
        }
        return r > 0;
    }
    void reset(int budget_) {
        if (generation >= 1000000000) {
            for (auto& v : memo) v.when = 0;
            generation = 0;
        }
        ++generation;
        budget = budget_;
    }
    // Only consider paths leading to a visible triple. Cost counts
    // shared blockers once. This is a feature with a bounded search budget,
    // never a guarantee about the contents of a hidden position.
    Info run(const Hand& h, u64 set, int cap, int depth = 0) {
        Info best{0, 0.f, h.size};
        if (h.size >= cap || depth >= 5) return best;
        auto& entry = memo[(set * 0x9e3779b97f4a7c15ull) >> 54];
        if (entry.when == generation && entry.key == set) return entry.res;
        --budget;
        int room = cap - h.size;
        auto attempt = [&](u64 need) {
            u64 bits = need & ~set;
            if (pop(bits) > room) return;
            Hand next = h;
            float reward = 0;
            each(bits, [&](int j) {
                auto& u = t[j];
                int f = u.f;
                reward += u.value;
                reward += next.count[f] == 1 ? .10f : next.count[f] == 2 ? -.10f : 0;
                ++next.size;
                if (++next.count[f] == 3) {
                    next.count[f] = 0;
                    next.size -= 3;
                }
            });
            reward += 1.03f * (h.size - next.size);
            Info tail{0, 0, next.size};
            if (budget > 0) tail = run(next, set | bits, cap, depth + 1);
            float v = reward + .88f * tail.merit;
            if (v > best.merit) best = {bits | tail.set, v, tail.size};
        };
        for (int f = 1; f < K; f++) {
            int need = 3 - h.count[f];
            u64 a = members[f] & ~set;
            if (need > room || pop(a) < need) continue;
            for (; a; a &= a - 1) {
                u64 i = t[firstBit(a)].take;
                if (need == 1) {
                    attempt(i);
                    continue;
                }
                if (pop(i & ~set) > room) continue;
                for (u64 b = a & (a - 1); b; b &= b - 1) {
                    u64 j = i | t[firstBit(b)].take;
                    if (need == 2) {
                        attempt(j);
                        continue;
                    }
                    for (u64 c = b & (b - 1); c; c &= c - 1) attempt(j | t[firstBit(c)].take);
                }
            }
        }
        entry = {set, generation, best};
        return best;
    }
    struct Option {
        int id;
        Info plan[2];
        bool certain;
    };
    int size;
    Option picks[64];
    Info first[2];
    // Check the occupied tray against a full set of prerequisites for each seen triple.
    u64 legal(const Hand& h, int room) {
        u64 ok = 0;
        auto add = [&](u64 a) {
            int cost = pop(a);
            if (cost < room) ok = top;
            if (cost == room) ok |= a & top;
        };
        for (int f = 1; f < K && ok != top; f++) {
            int need = 3 - h.count[f];
            if (need > room || count[f] < need) continue;
            for (auto a = members[f]; a; a &= a - 1) {
                u64 i = t[firstBit(a)].take;
                if (need == 1) {
                    add(i);
                    continue;
                }
                for (auto b = a & (a - 1); b; b &= b - 1) {
                    u64 j = i | t[firstBit(b)].take;
                    if (need == 2) {
                        add(j);
                        continue;
                    }
                    for (auto c = b & (b - 1); c; c &= c - 1) add(j | t[firstBit(c)].take);
                }
            }
        }
        return ok;
    }
    bool certain;
    int outcome(int k) const { return picks[k].id >= 0 ? t[picks[k].id].i : picks[k].id; }
    bool options(const Public& p) {
        if (!init(p)) return false;
        size = 0;
        int h = hand.size;
        auto m = p.items;
        u64 ok = legal(hand, 7 - h);
        certain = ok != 0;
        u32 seen = 0;
        for (int j = 0; j < r; j++) {
            auto& u = t[j];
            int f = u.f;
            if (u.i == p.lastUndo) continue;
            if (h >= 4 && ok && !(ok & bit(j))) continue;
            int v = hand.count[f];
            if (h == 6 && v < 2 && !m.revive) continue;
            if (!u.work) {
                if (v < 2 && (!v || exposed[f] < 2 || h >= 6)) continue;
                u32 mask = 1u << f;
                if (seen & mask) continue;
                seen |= mask;
            }
            if (h == 5 && !ok && !m.move && !m.revive && !m.undo && !m.shuffle &&
                (!u.fresh || u.fresh == u.dark))
                continue;
            picks[size++] = {j, {}, !!(ok & bit(j))};
        }
        if (!ok && h >= 3) {
            if (m.move && !m.revive) picks[size++] = {MOVE, {}, false};
            if (m.undo && p.undo >= 0) picks[size++] = {UNDO, {}, false};
            if (m.shuffle) picks[size++] = {SHUFFLE, {}, false};
        }
        if (!size) return false;
        return true;
    }
    // Compute the same summaries at the real tray limit and with
    // three extra slots to estimate the value of saving a transfer.
    void routes() {
        for (int k = 0; k < 2; k++) {
            int cap = 7 + 3 * k;
            reset(limits[k] * 2);
            first[k] = run(hand, 0, cap);
            for (int j = 0; j < size; j++) {
                auto& a = picks[j];
                if (a.id < 0) continue;
                auto& u = t[a.id];
                Hand h = hand;
                ++h.size;
                if (++h.count[u.f] == 3) {
                    h.count[u.f] = 0;
                    h.size -= 3;
                }
                budget = limits[k];
                auto res = run(h, bit(a.id), cap);
                float merit = u.value + 1.03f * (hand.size - h.size) + .88f * res.merit;
                a.plan[k] = {res.set | bit(a.id), merit, res.size};
            }
        }
    }
};
struct PositionFeatures : VisiblePlan {
    // Keep the feature order in sync with the embedded parameters.
    void context(const Public& p, float* out) {
        FeatureWriter<contextSize> x{out};
        int h = hand.size;
        auto m = p.items;
        int unknown = p.active - h - p.known.count() - buffer;
        x(p.active * .01f);
        x(unknown * .01f);
        x(m.revive);
        x(m.move);
        x(m.undo);
        x(m.shuffle);
        x(h * .25f);
        x(h >= 4);
        x(h == 5);
        x(h == 6);
        x(h < 3);
        x(m.undo && p.undo >= 0);
        x(m.undo && p.undo >= 0 && hand.count[p.undoFace] == 1);
        x(std::min(center[0], center[1]) * .025f);
        x(std::max(center[0], center[1]) * .025f);
        x(std::min(blinds[0], blinds[1]) * .1f);
        x(std::max(blinds[0], blinds[1]) * .1f);
        x(loose * .05f);
        x(big * .025f);
        x(buffer * .25f);
        x(stacks * .5f);
        x(r * .1f);
        x(n * .05f);
        x((p.known.count() + buffer - n) * .2f);
        x(unknown < 12);
        int opens = 0, exits = 0, news = 0, board = 0, core = 0;
        float power = 0;
        for (int j = 0; j < r; j++) {
            auto& u = t[j];
            opens += u.free > 0;
            exits += u.fresh > 0;
            news += u.fresh;
            board += u.work > 0;
            core += u.group < 2;
            power += u.value;
        }
        x(opens * .15f);
        x(exits * .2f);
        x(news * .2f);
        x(board * .1f);
        x(core * .25f);
        x(power * .15f);
        int wc = 0, stock = 0, twos = 0;
        for (int d : {1, 2, 20}) {
            int debt = 0, closed = 0, paid = 0, pair = 0, single = 0, tight = 0, hold = 0, plans = 0;
            float best = 0, spread = 0, stuck = 0;
            for (int f = 1; f < K; f++) {
                int a = hand.count[f];
                float w = 0;
                each(members[f], [&](int j) {
                    if (pop(t[j].take) <= d) {
                        ++a;
                        w += t[j].value;
                    }
                });
                debt += a >= 3 ? 0 : hand.count[f];
                closed += a == hand.count[f] && a > 0;
                paid += a / 3;
                pair += a % 3 == 2;
                single += a % 3 == 1;
                tight += a >= 3 && h - hand.count[f] <= 4;
                hold += hand.count[f] > 0 && a == 2;
                plans += a >= 3 && w > .6f;
                if (a >= 3)
                    best += w;
                else if (a == 2)
                    spread += w;
                if (a < 3 && hand.count[f]) stuck += left[f];
                if (d == 1) {
                    wc += sum[f] < 3 && a;
                    stock += left[f];
                    twos += hand.count[f] == 2;
                }
            }
            x(debt * .25f);
            x(closed * .33f);
            x(paid * .25f);
            x(pair * .2f);
            x(single * .2f);
            x(tight * .33f);
            x(hold * .5f);
            x(plans * .25f);
            x(best * .25f);
            x(spread * .25f);
            x(stuck * .1f);
        }
        x(wc * .1f);
        x((unknown - stock) * .1f);
        x(twos * .5f);
        x(certain);
        for (auto a : first) {
            x(a.merit * .2f);
            x(pop(a.set) * .13f);
            x(a.set != 0);
            x(a.size * .25f);
            x(pop(a.set & top) * .2f);
        }
        x(p.active < 50);
        x(p.active < 91);
        x.finish();
    }
    void describe(const Public& p, int k, float* out) {
        auto& a = picks[k];
        FeatureWriter<actionSize> x{out};
        x(a.id == MOVE);
        x(a.id == UNDO);
        x(a.id == SHUFFLE);
        x(a.id < 0);
        if (a.id < 0) {
            x.finish();
            return;
        }
        const auto& u = t[a.id];
        int i = u.i, f = u.f, b = u.group;
        int was = hand.count[f];
        x(was == 1);
        x(was == 2);
        x(was == 0);
        x(a.certain);
        x(u.value);
        x(u.free);
        x(u.fresh);
        x(u.dark);
        x(u.fresh > 0);
        x(u.fresh > u.dark);
        x(u.reach * .33f);
        x(!u.work);
        x(u.work * .04f);
        x(b < 2);
        x(b == 2 || b == 3);
        x(b == 4);
        x(b == 5);
        x(b < 2 ? (center[b] - center[1 - b]) * .05f : 0);
        x(b < 2 && center[b] >= center[1 - b]);
        x(b == 2 || b == 3 ? (blinds[b - 2] - blinds[3 - b]) * .125f : 0);
        x((i < S ? p.g->slot[i].height : 0) * .1f);
        x(i < S ? p.g->slot[i].root * .2f : 0);
        x(exposed[f] - 1);
        x(count[f] - exposed[f]);
        x(sum[f] - was - count[f]);
        x(was + exposed[f] >= 3);
        x(was + count[f] >= 3);
        x(sum[f] >= 3);
        x(sum[f] * .4f);
        x(left[f] * .16f);
        x(!left[f]);
        x(p.used[f] * .1f);
        x(u.work == 1);
        x(u.work > 4);
        x(u.free == 0);
        int copies = 0, now = 0, nearby = 0, locked = 0, other = 0;
        float quality = 0, access = 0;
        each(members[f] & ~bit(a.id), [&](int j) {
            auto& c = t[j];
            int cost = pop(c.take & ~bit(a.id));
            copies += cost == 1;
            now += cost == 1 && j >= r;
            nearby += cost <= 2;
            locked += cost > 2;
            other += c.value > u.value;
            quality += c.value;
            access += c.value / cost;
        });
        x(copies);
        x(now);
        x(nearby);
        x(locked);
        x(other);
        x(quality);
        x(access);
        for (int d = 0; d < 2; d++) {
            auto& res = a.plan[d];
            auto& start = first[d];
            int l = pop(res.set), opened = 0, z = 0, off = 0, flip = 0;
            float work = 0;
            each(res.set, [&](int j) {
                auto& c = t[j];
                opened += c.fresh;
                z += c.group < 2;
                off += c.value <= .2f;
                flip += c.group == 2 || c.group == 3;
                work += c.value;
            });
            x((start.set & bit(a.id)) != 0);
            x(res.merit * .2f);
            x((res.merit - start.merit) * .4f);
            x(res.merit >= start.merit - .08f);
            x(res.merit >= start.merit - .46f);
            x((res.size - hand.size) * .5f);
            x(res.size * .25f);
            x(l * .2f);
            x(l > 1);
            x((l + hand.size - res.size) * .125f);
            x(opened * .33f);
            x(z * .25f);
            x(off * .33f);
            x(flip * .5f);
            x(work * .25f);
            x(res.size >= 6);
            x((l - pop(start.set)) * .2f);
        }
        x.finish();
    }
};
} // namespace tiles::mapped::interlocked
