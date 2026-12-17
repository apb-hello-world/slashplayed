#pragma once
#import <Foundation/Foundation.h>

static inline NSInteger APBFrameLimit(NSString *profile, BOOL adaptive, NSProcessInfoThermalState state) {
    NSInteger target = [profile isEqualToString:@"performance"] ? 60 :
                       [profile isEqualToString:@"balanced"] ? 40 :
                       [profile isEqualToString:@"battery"] ? 30 : 0;
    if (!adaptive) return target;
    switch (state) {
        case NSProcessInfoThermalStateFair: return MIN(target, 40);
        case NSProcessInfoThermalStateSerious: return MIN(target, 30);
        case NSProcessInfoThermalStateCritical: return MIN(target, 20);
        default: return target;
    }
}
