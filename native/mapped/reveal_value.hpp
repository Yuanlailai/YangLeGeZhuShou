#pragma once
#include "interlocked_models.hpp"
namespace tiles::mapped::interlocked {
// For the next face to be revealed, estimate how favorable each
// possible observation would be. Inputs used for different symbols
// share one context. No face is shown to the player before its turn.
struct RevealEffect {
    struct Set {
        int n, top, one, two, deep, head, core, blind, spare, blocked, near;
        int together, within;
        float mass, open, accessible;
    } seen[K];

    int hand, known, total, depth;
    void prepare(const Public& p, Mask visible, int tile, float* x) {
        std::memset(seen, 0, sizeof(seen));
        const auto* g = p.g;
        auto& next = g->slot[tile];
        const auto path = next.ancestors & p.live;
        depth = path.count();
        int behind = 0, width = 0, load = 0, locked = 0, central = 0, blinds = 0, holders = 0;
        visible.each([&](int i) {
            auto& u = seen[p.face[i]];
            auto& t = g->slot[i];
            ++u.n;
            int cost = 0, shared = 0;
            if (!p.ready.test(i)) {
                auto b = t.ancestors & p.live;
                cost = b.count();
                shared = (b & path).count();
            } else
                width++;
            u.top += cost == 0;
            u.one += cost == 1;
            u.two += cost == 2;
            u.deep += cost > 2;
            u.head += t.work && cost == 0;
            u.core += !t.blind && t.span >= 30;
            u.blind += t.blind;
            u.spare += !t.work;
            u.blocked += path.test(i);
            u.near += (t.parents & p.live).test(tile);
            int need = cost - shared;
            u.together += need == 0;
            u.within += need <= 1;
            float v = std::min(1.f, t.work * .15f);
            u.mass += v;
            u.open += cost ? 0 : v;
            u.accessible += v / (cost + 1.f);
            behind += t.work && cost <= 1;
            central += !t.blind && t.span > 30 && cost == 0;
            blinds += t.blind && cost == 0;
            load += t.work && cost == 0;
            locked += cost > 2;
        });
        for (int col = 0; col < 3; col++) {
            for (int k = 0; k < p.reserve[col]; k++) {
                auto& u = seen[p.face[p.top(col) - k]];
                ++u.n;
                u.top += k == 0;
                u.one += k == 1;
                u.spare++;
                u.together += !k;
                u.within++;
                ++holders;
            }
        }
        int amount = 0, single = 0, pair = 0, match = 0, debt = 0, early = 0, near = 0, tough = 0, sole = 0,
            top = 0;
        int slack = 0, open = 0, flow = 0;
        for (int i = 1; i < K; i++) {
            auto& u = seen[i];
            int h = p.tray.count[i], n = u.n + h;
            amount += h > 0;
            single += n == 1;
            pair += n == 2;
            match += n >= 3;
            debt += n < 3 ? h : 0;
            early += u.top + h >= 3;
            near += u.top + u.one + h >= 3;
            tough += u.n == 0 && h > 0;
            sole += h == 2;
            top += u.top + h == 2;
            slack += u.top + h == 1;
            if (h && h + u.top >= 3) open += h;
            flow += u.head && u.n + h >= 3;
        }
        hand = p.tray.n;
        known = visible.count();
        total = p.active - known - holders - hand;
        FeatureWriter<revealContext> out{x};
        out(hand * .25f);
        out(hand >= 4);
        out(hand >= 5);
        out(hand == 6);
        out(hand <= 2);
        out(p.items.revive);
        out(p.items.move);
        out(p.items.undo);
        out(p.items.shuffle);
        out(p.active * .01f);
        out(total * .01f);
        out(total <= 15);
        out(p.active <= 54);
        out(known * .05f);
        out(depth == 0);
        out(depth == 1);
        out(depth == 2);
        out(depth * .33f);
        out(next.blind);
        out(next.work == 0);
        out(next.work * .03f);
        out(next.span > 30 && !next.blind);
        out(next.height * .1f);
        out(next.root * .2f);
        out(next.children.count() * .5f);
        out(load * .15f);
        out(width * .08f);
        out(central * .25f);
        out(blinds * .5f);
        out(behind * .1f);
        out(holders * .25f);
        out(locked * .1f);
        out(amount * .25f);
        out(single * .2f);
        out(pair * .2f);
        out(match * .25f);
        out(debt * .25f);
        out(early * .4f);
        out(near * .25f);
        out(tough * .33f);
        out(sole * .5f);
        out(top * .25f);
        out(slack * .2f);
        out(open * .25f);
        out(flow * .25f);
        out(hand + depth >= 6);
        out(early > 0);
        out(near > 0);
        out.finish();
    }
    void choice(const Public& p, int f, int num, float* z) {
        auto& u = seen[f];
        int h = p.tray.count[f], n = h + u.n;
        FeatureWriter<revealChoice> x{z};
        x(h == 1);
        x(h == 2);
        x(u.top);
        x(u.one);
        x(u.two);
        x(u.deep);
        x(u.head);
        x(u.core);
        x(u.blind);
        x(u.spare);
        x(u.blocked);
        x(u.near);
        x(u.together);
        x(u.within);
        x(u.mass);
        x(u.open);
        x(u.accessible);
        x(n == 0);
        x(n == 1);
        x(n == 2);
        x(n == 3);
        x(n > 3);
        x(n * .4f);
        x(h + u.top == 2);
        x(h + u.top == 1);
        x(h + u.top >= 3);
        x(h + u.top + u.one == 2);
        x(h + u.top + u.one == 1);
        x(h + u.top + u.one >= 3);
        x(num * .16f);
        x(num == 1);
        x(num <= 2);
        x(num * 8.f / std::max(1, total));
        x(p.used[f] * .1f);
        x(depth == 0 && h == 2);
        x(depth + hand + std::max(0, 2 - h - u.blocked) < 7);
        x(h + u.together >= 2);
        x(h + u.within >= 2);
        x(n % 3 == 2);
        x(n % 3 == 1);
        x.finish();
    }
    // Conditional on an assignment's remaining counts, every unseen
    // location is exchangeable. Subtracting this centered difference
    // reduces sampling noise without changing the expected score of a
    // fixed continuation. Exposures in one turn are handled in order.
    float luck(const Public& p, Mask visible, int tile, const int* pool) {
        const auto& net = weights().reveal;
        float super[revealContext], h[32], z[revealChoice], sum = 0, actual = 0;
        prepare(p, visible, tile, super);
        net.a.apply(super, h, false, 0, revealContext);
        for (int f = 1; f < K; f++)
            if (pool[f]) {
                choice(p, f, pool[f], z);
                float v = net.measure(h, z);
                sum += pool[f] * v;
                if (f == p.face[tile]) actual = v;
            }
        assert(total > 0);
        return actual - sum / total;
    }
};
} // namespace tiles::mapped::interlocked
