#pragma once
#import <Foundation/Foundation.h>
#include <stdatomic.h>

// Sampled once per second. Only the game layer increments the frame counter.
// State decisions run on the main thread. Metal reads only the atomic cap.
typedef struct {
    int low, high, floor, ceiling;
    int fps, quality;
    int pressure, recovery;
} APBBudget;

static inline void APBStep(APBBudget *b, NSProcessInfoThermalState state,
                           double measured, BOOL adaptive, BOOL canScale) {
    if (!adaptive) {
        b->fps = b->high;
        b->quality = b->ceiling;
        b->pressure = b->recovery = 0;
        return;
    }
    if (state == NSProcessInfoThermalStateCritical) {
        b->fps = 20;
        b->quality = b->floor;
        b->pressure = b->recovery = 0;
        return;
    }
    // A critical episode must not leave the cap stuck below the user's
    // floor once the device returns to fair or nominal.
    if (state <= NSProcessInfoThermalStateFair && b->fps < b->low) b->fps = b->low;
    BOOL hot = state >= NSProcessInfoThermalStateSerious;
    BOOL warm = state == NSProcessInfoThermalStateFair;
    BOOL slow = measured > 0 && measured < b->fps * .88;
    if (hot || warm || slow) {
        b->recovery = 0;
        if (++b->pressure < (hot ? 3 : warm ? 10 : 6)) return;
        b->pressure = 0;
        if (canScale && b->quality > b->floor) {
            b->quality = MAX(b->floor,b->quality-5);
        } else if (b->fps > b->low) {
            b->fps = MAX(b->low,b->fps-5);
        }
    } else {
        b->pressure = 0;
        if (measured < b->fps * .94) { b->recovery = 0; return; }
        if (++b->recovery < 15) return;
        b->recovery = 0;
        if (b->fps < b->high) b->fps = MIN(b->high,b->fps+5);
        else if (b->quality < b->ceiling) b->quality = MIN(b->ceiling,b->quality+5);
    }
}

// Return one legal five-point move, including when a limit was changed
// several steps at once. The active WoW minimum may differ until relaunch.
static inline int APBNextScale(int reported, int minimum, int target) {
    if (target <= reported-5 && reported-5 >= MAX(35,minimum)) return reported-5;
    if (target >= reported+5 && reported+5 <= 100) return reported+5;
    return 0;
}

// A missing acknowledgement suspends further requests for this session.
typedef struct {
    int expected, serial, from;
    int confirmed, lastFrom, lastTo;
    NSTimeInterval sent;
    BOOL failed;
} APBExchange;

static inline void APBAcknowledge(APBExchange *x, NSTimeInterval now, BOOL fresh, int serial, int reported) {
    if (!x->expected) return;
    if (fresh && serial != x->serial && reported == x->expected) {
        x->confirmed++;
        x->lastFrom = x->from;
        x->lastTo = reported;
        x->expected = 0;
    } else if (now-x->sent >= 2) {
        x->failed = YES;
        x->expected = 0;
    }
}
