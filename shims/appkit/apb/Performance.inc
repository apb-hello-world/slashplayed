// Shared with sphover.m in the app shim. Only the counters cross threads.
#import "Thermal.h"
static _Atomic int apbFPS, apbFrames;
static struct {
    NSTimeInterval last;
    int scale, floor, serial;
    NSUInteger reason;
    BOOL ready, dynamic, controls;
} apbReport;

static inline void APBReadStrip(const uint8_t *p, NSTimeInterval now) {
    BOOL controls = p[0] == 'A' && p[1] == '6' && p[2] >= 35 && p[2] <= 100 && p[3] <= 100;
    BOOL passive = p[0] == 'P' && p[1] == '7' && p[2] > 0 && p[2] <= 200;
    if (!controls && !passive) {
        apbReport.last = 0;
        return;
    }
    apbReport.last = now;
    apbReport.scale = p[2];
    apbReport.floor = p[3];
    apbReport.controls = controls;
    apbReport.ready = controls && p[4] == 1;
    apbReport.reason = p[7];
    apbReport.dynamic = p[5] == 1;
    apbReport.serial = p[6];
}

static UILabel *APBMakeBadge(void) {
    UILabel *badge = [[UILabel alloc] initWithFrame:CGRectMake(51,2,158,40)];
    badge.layer.cornerRadius = 8; badge.clipsToBounds = YES;
    badge.textAlignment = NSTextAlignmentCenter;
    badge.numberOfLines = 2;
    badge.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightSemibold];
    badge.backgroundColor = [UIColor colorWithWhite:0 alpha:.75];
    return badge;
}

@interface APBPerformance : NSObject
@property(nonatomic,weak) UILabel *badge;
@property(nonatomic,copy) void (^qualityStep)(BOOL up);
@property(nonatomic,weak) UIView *sheet;
- (void)sample:(BOOL)active;
- (void)showIn:(UIView *)parent owner:(id)owner done:(SEL)done;
@end

@implementation APBPerformance {
    APBBudget _budget;
    NSString *_profile;
    BOOL _adaptive, _managed, _live;
    int _launchCap;
    APBExchange _exchange;
    NSTimeInterval _last;
    double _measured;
    __weak UILabel *_status, *_detail;
    __weak UIButton *_smart, *_showBadge;
}
- (NSString *)key:(NSString *)suffix {
    return [NSString stringWithFormat:@"APB%@%@",_profile,suffix];
}
- (int)value:(NSString *)suffix fallback:(int)fallback min:(int)min max:(int)max {
    NSNumber *n = [NSUserDefaults.standardUserDefaults objectForKey:[self key:suffix]];
    int raw = n ? n.intValue : fallback;
    return MAX(min,MIN(raw,max));
}
- (instancetype)init {
    if ((self = [super init])) {
        NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
        _profile = [d stringForKey:@"APBProfile"] ?: @"off";
        _managed = [@[@"performance",@"balanced",@"battery"] containsObject:_profile];
        _adaptive = ![d objectForKey:@"APBAdaptive"] || [d boolForKey:@"APBAdaptive"];
        _live = [d boolForKey:@"APBBridge"] && ![d objectForKey:@"APBControlsError"];
        int high = [@{@"performance":@60,@"balanced":@40,@"battery":@30}[_profile] intValue];
        int quality = [@{@"performance":@65,@"balanced":@50,@"battery":@80}[_profile] intValue];
        _budget.high = [self value:@"MaxFPS" fallback:high min:20 max:120];
        _launchCap = _budget.high;
        _budget.low = [self value:@"MinFPS" fallback:MIN(40,high) min:20 max:_budget.high];
        _budget.ceiling = [self value:@"MaxScale" fallback:quality min:35 max:100];
        _budget.floor = [self value:@"MinScale" fallback:40 min:35 max:_budget.ceiling];
        _budget.fps = _budget.high;
        _budget.quality = _budget.ceiling;
        apbFPS = _managed ? _budget.fps : 0;
        apbFrames = 0;
        _last = NSProcessInfo.processInfo.systemUptime;
    }
    return self;
}
- (BOOL)fresh {
    return apbReport.last && NSProcessInfo.processInfo.systemUptime-apbReport.last < .45;
}
- (void)sample:(BOOL)active {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    double elapsed = now-_last;
    int frames = atomic_exchange(&apbFrames,0);
    _last = now;
    [self update:active at:now fps:elapsed > 0 && elapsed < 3 ? frames/elapsed : 0];
}
- (void)update:(BOOL)active at:(NSTimeInterval)now fps:(double)fps {
    _measured = fps;
    if (_managed && active) {
        BOOL fresh = _live && apbReport.controls && [self fresh];
        APBAcknowledge(&_exchange,now,fresh,apbReport.serial,apbReport.scale);
        BOOL linked = fresh && apbReport.ready && !_exchange.failed && _qualityStep;
        NSProcessInfoThermalState state = NSProcessInfo.processInfo.thermalState;
        // Compare delivery against the lower of the game and native limits.
        if (_measured || state >= NSProcessInfoThermalStateSerious)
            APBStep(&_budget,state,_measured * MAX(1., (double)_budget.fps/_launchCap),
                    _adaptive,linked && apbReport.scale-5 >= MAX(_budget.floor,apbReport.floor));
        apbFPS = MIN(_launchCap,_budget.fps);
        // One acknowledged step per sample at most. Never queue blind
        // key repeats when the add-on is missing or a setting is rejected.
        if (linked && !_exchange.expected && _measured) {
            int next = APBNextScale(apbReport.scale,apbReport.floor,_budget.quality);
            if (next) {
                _exchange.expected = next;
                _exchange.from = apbReport.scale;
                _exchange.serial = apbReport.serial;
                _exchange.sent = now;
                _qualityStep(next > apbReport.scale);
            }
        }
    } else _budget.pressure = _budget.recovery = 0;
    [self render];
}
- (void)render {
    NSInteger state = MIN(3,MAX(0,NSProcessInfo.processInfo.thermalState));
    NSString *heat = @[@"Normal",@"Warm",@"Hot",@"Critical"][state];
    NSString *fps = _measured ? [NSString stringWithFormat:@"%.0f FPS",_measured] : @"– FPS";
    BOOL badge = [NSUserDefaults.standardUserDefaults boolForKey:@"APBThermalBadge"];
    _badge.hidden = !badge;
    BOOL fresh = [self fresh];
    NSString *scale = fresh ? [NSString stringWithFormat:@"Scale %@%d%%",apbReport.dynamic ? @"≤" : @"",apbReport.scale] : @"Scale —";
    NSString *cap = _managed ? [NSString stringWithFormat:@"Cap %d",MIN(_launchCap,_budget.fps)] : @"Cap off";
    NSString *link, *detail;
    if (!_managed || !_live) {
        link = @"Add-on off";
        detail = !_managed ? @"Select a profile in launcher Settings to manage performance." :
            @"Live control off · Check Live quality control in launcher Settings";
    } else if (_exchange.failed) {
        link = @"No reply";
        detail = [NSString stringWithFormat:@"No confirmation from %d%% · FPS only until relaunch",_exchange.from];
    } else if (!fresh || !apbReport.controls) {
        link = @"Waiting";
        detail = fresh ? @"Scale only · Check Slashplayed Controls in AddOns" :
                         @"Waiting for SPKeyboard and Slashplayed Controls";
    } else if (!apbReport.ready) {
        NSArray *reasons = @[@"Paused",@"Combat",@"Typing",@"Modifier",@"Loading",@"F15 bound",@"F20 bound"];
        link = reasons[apbReport.reason < reasons.count ? apbReport.reason : 0];
        detail = [NSString stringWithFormat:@"Live quality paused · %@",link];
    } else if (_exchange.expected) {
        link = [NSString stringWithFormat:@"→%d%%",_exchange.expected];
        detail = [NSString stringWithFormat:@"Waiting for WoW to confirm %d%%",_exchange.expected];
    } else {
        link = _exchange.confirmed ? [NSString stringWithFormat:@"Live ✓%d",_exchange.confirmed] : @"Ready";
        detail = [NSString stringWithFormat:@"Connected · Dynamic scale %@ · Intelligent %@",
                  apbReport.dynamic ? @"on" : @"off",_adaptive ? @"on" : @"off"];
    }
    _badge.text = [NSString stringWithFormat:@"%@ · %@ · %@\n%@ · %@",fps,cap,heat,scale,link];
    _badge.textColor = @[UIColor.systemGreenColor,UIColor.systemYellowColor,UIColor.systemOrangeColor,UIColor.systemRedColor][state];
    if (!_sheet) return;
    _status.text = [NSString stringWithFormat:@"%@  ·  %@  ·  %@  ·  %@",fps,heat,cap,scale];
    if (_exchange.confirmed)
        detail = [detail stringByAppendingFormat:@" · Last confirmed %d%% → %d%% (×%d)",
                  _exchange.lastFrom,_exchange.lastTo,_exchange.confirmed];
    _detail.text = detail;
    [_smart setTitle:_adaptive ? @"Intelligent · On" : @"Intelligent · Off" forState:0];
    [_showBadge setTitle:badge ? @"Overlay · On" : @"Overlay · Off" forState:0];
    int values[] = {_budget.high,_budget.low,_budget.ceiling,_budget.floor};
    for (int i=0;i<4;i++) {
        UILabel *label = (id)[_sheet viewWithTag:100+i];
        label.text = [NSString stringWithFormat:@"%@  %d%@",@[@"Max FPS",@"Min FPS",@"Max scale",@"Min scale"][i],
                      values[i],i>=2 ? @"%" : @""];
    }
}
- (void)adjust:(UIButton *)sender {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if (sender == _showBadge) {
        [d setBool:![d boolForKey:@"APBThermalBadge"] forKey:@"APBThermalBadge"];
        [self render];
        return;
    } else if (sender == _smart) {
        _adaptive = !_adaptive;
        [d setBool:_adaptive forKey:@"APBAdaptive"];
        _budget.fps = _budget.high;
        _budget.quality = _budget.ceiling;
    } else {
        int *values[] = {&_budget.high,&_budget.low,&_budget.ceiling,&_budget.floor};
        int mins[] = {_budget.low,20,_budget.floor,35};
        int maxes[] = {120,_budget.high,100,_budget.ceiling};
        NSInteger i = sender.tag/2;
        int value = MAX(mins[i],MIN(maxes[i],*values[i]+(sender.tag%2 ? 5 : -5)));
        *values[i] = value;
        [d setInteger:value forKey:[self key:@[@"MaxFPS",@"MinFPS",@"MaxScale",@"MinScale"][i]]];
        _budget.fps = i == 0 ? value : MAX(_budget.low,_budget.fps);
        _budget.quality = i == 2 ? value : MAX(_budget.floor,_budget.quality);
    }
    _budget.pressure = _budget.recovery = 0;
    if (_managed) {
        APBStep(&_budget,NSProcessInfo.processInfo.thermalState,0,_adaptive,NO);
        apbFPS = MIN(_launchCap,_budget.fps);
    }
    [self render];
}
- (UIButton *)button:(NSString *)title tag:(NSInteger)tag {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.tag = tag;
    button.layer.cornerRadius = 10;
    button.backgroundColor = [UIColor colorWithWhite:.22 alpha:1];
    button.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    [button setTitle:title forState:0];
    [button addTarget:self action:@selector(adjust:) forControlEvents:UIControlEventTouchUpInside];
    button.enabled = _managed || tag == 41;
    button.alpha = button.enabled ? 1 : .4;
    return button;
}
- (UILabel *)label:(CGFloat)size {
    UILabel *label = [UILabel new];
    label.textColor = UIColor.whiteColor;
    label.textAlignment = NSTextAlignmentCenter;
    label.adjustsFontSizeToFitWidth = YES;
    label.font = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    return label;
}
- (void)showIn:(UIView *)parent owner:(id)owner done:(SEL)done {
    CGRect safe = UIEdgeInsetsInsetRect(parent.bounds,parent.safeAreaInsets);
    CGFloat width = MIN(600,safe.size.width-16), height = MIN(296,safe.size.height-12);
    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(CGRectGetMidX(safe)-width/2,CGRectGetMidY(safe)-height/2,width,height)];
    panel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                              UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    panel.layer.cornerRadius = 18;
    panel.backgroundColor = [UIColor colorWithRed:.06 green:.08 blue:.13 alpha:.98];
    panel.accessibilityIdentifier = @"apb.performancePanel";
    [parent addSubview:panel];
    _sheet = panel;
    UILabel *status = [self label:19], *detail = [self label:14], *note = [self label:13];
    status.frame = CGRectMake(12,6,width-24,28);
    detail.frame = CGRectMake(12,34,width-24,21);
    [panel addSubview:status]; [panel addSubview:detail];
    _status = status; _detail = detail;
    CGFloat col = (width-28)/2, row = (height-90)/3;
    for (int i=0;i<4 && _managed;i++) {
        CGFloat x = 10+(i/2)*(col+8), y = 60+(i%2)*row;
        UILabel *label = [self label:16];
        label.frame = CGRectMake(x+45,y,col-90,row-5);
        label.tag = 100+i;
        [panel addSubview:label];
        for (int plus=0;plus<=1;plus++) {
            UIButton *b = [self button:plus ? @"+" : @"−" tag:2*i+plus];
            b.accessibilityIdentifier = [NSString stringWithFormat:@"apb.limit.%d.%d",i,plus];
            b.accessibilityLabel = [NSString stringWithFormat:@"%@ %@",plus ? @"Increase" : @"Decrease",
                                     @[@"maximum FPS",@"minimum FPS",@"maximum scale",@"minimum scale"][i]];
            b.frame = CGRectMake(x+plus*(col-43),y,43,row-5);
            [panel addSubview:b];
        }
    }
    CGFloat third = (width-36)/3;
    for (int i=0;i<3;i++) {
        UIButton *b = [self button:@"Done" tag:40+i];
        b.frame = CGRectMake(10+i*(third+8),60+2*row,third,row-5);
        [panel addSubview:b];
        if (!i) _smart = b;
        else if (i==1) _showBadge = b;
        else {
            b.enabled = YES; b.alpha = 1;
            b.backgroundColor = UIColor.systemBlueColor;
            [b removeTarget:self action:@selector(adjust:) forControlEvents:UIControlEventTouchUpInside];
            b.accessibilityIdentifier = @"apb.performance.done";
            [b addTarget:owner action:done forControlEvents:UIControlEventTouchUpInside];
        }
    }
    note.frame = CGRectMake(12,height-29,width-24,22);
    note.text = _managed ? @"WoW launch limits still apply. Relaunch to sync all settings." : @"Use my settings · Monitoring only";
    [panel addSubview:note];
    [self render];
}
@end
