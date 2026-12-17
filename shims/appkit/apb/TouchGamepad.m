#import "TouchGamepad.h"
#include "Performance.inc"
#import "TouchGamepadLayout.h"
#import "AKHostLocalization.h"
#import "TouchHaptics.h"
#import "TouchControls.h"
#include <math.h>
// The guest log in the app; a plain [ak] line where the fixture builds this file alone.
#if __has_include("AKSupport.h")
#import "AKSupport.h"
#define AKGamepadLog(...) AKLog(__VA_ARGS__)
#else
#define AKGamepadLog(...) NSLog(@"[ak] %@", [NSString stringWithFormat:__VA_ARGS__])
#endif

CGPoint AKTouchGamepadStickPosition(CGPoint point, CGSize size) {
    if (!isfinite(point.x) || !isfinite(point.y) || !isfinite(size.width) || !isfinite(size.height) ||
        size.width <= 0 || size.height <= 0) return CGPointZero;
    CGFloat radius = MIN(size.width,size.height) / 2;
    CGFloat x = (point.x - size.width / 2) / radius, y = (size.height / 2 - point.y) / radius;
    CGFloat length = hypot(x,y);
    if (!isfinite(x) || !isfinite(y) || !isfinite(length)) return CGPointZero;
    if (length < 0.10) return CGPointZero;
    CGFloat scale = MIN(1,(length - 0.10) / 0.90) / length;
    return CGPointMake(x * scale,y * scale);
}

typedef NS_ENUM(NSInteger, AKLatch) { AKIdle, AKArmed, AKLocked, AKPaired };

static BOOL AKStickyOption(NSString *suffix, BOOL fallback) {
    NSNumber *value = [NSUserDefaults.standardUserDefaults objectForKey:[@"APBSticky" stringByAppendingString:suffix]];
    return value ? value.boolValue : fallback;
}

// Honor explicit APB.3 toggles until a new mode has been chosen.
static NSString *AKShoulderMode(NSString *key) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *mode = [defaults stringForKey:[@"APBMode" stringByAppendingString:key]];
    if (mode) return mode;
    NSNumber *legacy = [defaults objectForKey:[@"APBSticky" stringByAppendingString:key]];
    if (legacy) return legacy.boolValue ? @"sticky" : @"normal";
    if ([key isEqualToString:@"RB"]) return @"joystick";
    return [key hasSuffix:@"T"] ? @"sticky" : @"normal";
}

@interface AKGamepadButton : UIButton
@property(nonatomic, copy) NSString *element;
@property(nonatomic, readonly) BOOL pressed;
@property(nonatomic) NSInteger sector;
@property(nonatomic, copy) void (^aimMoved)(AKGamepadButton *, CGPoint, CGPoint);
@property(nonatomic) CGPoint aimOrigin;
@property(nonatomic) AKLatch latch;
@property(nonatomic) BOOL tap, used, reentered;
@property(nonatomic) NSTimeInterval downAt, armedAt;
- (void)releaseInput;
@end
@implementation AKGamepadButton { CAShapeLayer *_sectorLayer; UIBezierPath *_sectorPath; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _sector = -1;
        self.exclusiveTouch = NO;
        self.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        self.layer.cornerRadius = 22; self.layer.borderWidth = 1;
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.3].CGColor;
        self.backgroundColor = [UIColor colorWithWhite:0.13 alpha:0.64];
        [self setTitleColor:[UIColor colorWithWhite:1 alpha:0.95] forState:UIControlStateNormal];
        [self addTarget:self action:@selector(pressInput) forControlEvents:UIControlEventTouchDown];
        [self addTarget:self action:@selector(reenterInput) forControlEvents:UIControlEventTouchDragEnter];
        [self addTarget:self action:@selector(tapEnded) forControlEvents:UIControlEventTouchUpInside];
        [self addTarget:self action:@selector(releaseInput) forControlEvents:UIControlEventTouchUpOutside|UIControlEventTouchCancel|UIControlEventTouchDragExit];
    }
    return self;
}
- (void)setPressed:(BOOL)pressed {
    if (_pressed == pressed) return;
    _pressed = pressed;
    [self paintButton];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}
- (void)setLatch:(AKLatch)state {
    _latch = state;
    self.accessibilityValue = state == AKPaired ? @"Bumpers locked" : state == AKLocked ? @"Locked" : state == AKArmed ? @"Armed" : nil;
    [self setImage:state == AKPaired ? [UIImage systemImageNamed:@"link"] : state == AKLocked ? [UIImage systemImageNamed:@"lock.fill"] : nil forState:UIControlStateNormal];
    self.tintColor = UIColor.whiteColor;
    [self paintButton];
}
- (void)paintButton {
    UIColor *color = _pressed ? [UIColor colorWithRed:0.1 green:0.55 blue:0.65 alpha:0.8] : [UIColor colorWithWhite:0.13 alpha:0.64];
    if (_latch == AKArmed) color = [UIColor colorWithRed:.04 green:.37 blue:.95 alpha:1];
    if (_latch == AKPaired) color = UIColor.systemPurpleColor;
    if (_latch == AKLocked) color = [UIColor colorWithRed:.85 green:.46 blue:.02 alpha:1];
    if (_sector >= 0) _sectorLayer.fillColor = color.CGColor; else self.backgroundColor = color;
}
- (void)setSector:(NSInteger)sector {
    _sector = sector; self.backgroundColor = UIColor.clearColor; self.layer.borderWidth = 0;
    if (!_sectorLayer) { _sectorLayer = [CAShapeLayer layer]; [self.layer insertSublayer:_sectorLayer atIndex:0]; }
    _sectorLayer.fillColor = [UIColor colorWithWhite:0.13 alpha:0.64].CGColor;
    _sectorLayer.strokeColor = [UIColor colorWithWhite:1 alpha:0.3].CGColor; _sectorLayer.lineWidth = 1;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews]; if (_sector < 0) return;
    CGPoint center = CGPointMake(self.bounds.size.width/2,self.bounds.size.height/2);
    CGFloat angle = (_sector - 1) * M_PI_2, start = angle - M_PI_4 + 0.045, end = angle + M_PI_4 - 0.045;
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path addArcWithCenter:center radius:104 startAngle:start endAngle:end clockwise:YES];
    [path addArcWithCenter:center radius:60 startAngle:end endAngle:start clockwise:NO]; [path closePath];
    _sectorPath = path; _sectorLayer.frame = self.bounds; _sectorLayer.path = path.CGPath;
    self.titleLabel.frame = CGRectMake(center.x+82*cos(angle)-26,center.y+82*sin(angle)-18,52,36);
    self.titleLabel.textAlignment = NSTextAlignmentCenter;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (_sector >= 0) return [_sectorPath containsPoint:point];
    return [super pointInside:point withEvent:event];
}
- (CGPoint)accessibilityActivationPoint {
    if (_sector < 0 || !self.window) return super.accessibilityActivationPoint;
    CGPoint point = [self convertPoint:self.titleLabel.center toView:self.window];
    return [self.window convertPoint:point toCoordinateSpace:self.window.screen.coordinateSpace];
}
// A targeting touch owns the shoulder until lift, even outside its bounds.
// Bypass UIButton's drag-exit release only for this mode. The layout
// editor's pan recognizer still receives the original touch sequence.
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_aimMoved) { [super touchesBegan:touches withEvent:event]; return; }
    _aimOrigin = [touches.anyObject locationInView:self.superview];
    [self pressInput];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_aimMoved) { [super touchesMoved:touches withEvent:event]; return; }
    if (_pressed) _aimMoved(self, _aimOrigin, [touches.anyObject locationInView:self.superview]);
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_aimMoved) { [super touchesEnded:touches withEvent:event]; return; }
    [self tapEnded];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_aimMoved) { [super touchesCancelled:touches withEvent:event]; return; }
    [self releaseInput];
}
- (void)pressInput { _reentered = NO; [self setPressed:YES]; }
- (void)reenterInput { _reentered = YES; [self setPressed:YES]; }
- (void)tapEnded {
    _tap = !_reentered && NSProcessInfo.processInfo.systemUptime - _downAt < .30;
    [self setPressed:NO];
}
- (void)releaseInput { _tap = NO; [self setPressed:NO]; }
@end

@interface AKGamepadStick : UIControl
@property(nonatomic, copy) NSString *element;
@property(nonatomic, readonly) CGPoint position;
@property(nonatomic, copy) void (^click)(BOOL);
@property(nonatomic) NSInteger fallbackKey;
@property(nonatomic) BOOL nativeClick;
- (void)updatePosition:(CGPoint)position;
- (void)reset;
@end
@implementation AKGamepadStick {
    UIView *_knob;
    NSTimeInterval _start, _firstEnd;
    CGPoint _origin;
    BOOL _tapCandidate, _clickDown;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.exclusiveTouch = NO;
        self.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.48];
        self.layer.borderWidth = 1; self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
        _knob = [UIView new]; _knob.userInteractionEnabled = NO;
        _knob.backgroundColor = [UIColor colorWithWhite:0.8 alpha:0.55]; [self addSubview:_knob];
        self.isAccessibilityElement = YES;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat diameter = MIN(self.bounds.size.width,self.bounds.size.height);
    self.layer.cornerRadius = diameter/2;
    _knob.bounds = CGRectMake(0,0,diameter*0.42,diameter*0.42); _knob.layer.cornerRadius = diameter*0.21;
    _knob.center = CGPointMake(self.bounds.size.width/2 + _position.x*diameter*0.27,
                               self.bounds.size.height/2 - _position.y*diameter*0.27);
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    (void)event;
    return hypot(point.x-self.bounds.size.width/2,point.y-self.bounds.size.height/2) <= MIN(self.bounds.size.width,self.bounds.size.height)/2;
}
- (void)updatePosition:(CGPoint)position {
    if (CGPointEqualToPoint(_position,position)) return;
    _position = position; [self setNeedsLayout]; [self sendActionsForControlEvents:UIControlEventValueChanged];
}
// Two short, centered touches. A held second touch keeps the button
// down and can still steer. Ordinary movement never waits for a timer.
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    _origin = [touch locationInView:self];
    _start = NSProcessInfo.processInfo.systemUptime;
    _tapCandidate = _click && hypot(_origin.x-CGRectGetMidX(self.bounds),
                                   _origin.y-CGRectGetMidY(self.bounds)) <= self.bounds.size.width*.15;
    if (_tapCandidate && _firstEnd && _start-_firstEnd <= .32) {
        _tapCandidate = NO;
        _clickDown = YES;
        _knob.backgroundColor = UIColor.systemBlueColor;
        _click(YES);
    }
    _firstEnd = 0;
    [self updatePosition:(_tapCandidate || _clickDown) ? CGPointZero : AKTouchGamepadStickPosition(_origin,self.bounds.size)];
    return YES;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    CGPoint point = [touch locationInView:self];
    if (hypot(point.x-_origin.x,point.y-_origin.y)>7) _tapCandidate = NO;
    if (!_tapCandidate) [self updatePosition:AKTouchGamepadStickPosition(point,self.bounds.size)];
    return YES;
}
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    BOOL first = _tapCandidate && now-_start < .24;
    [self reset];
    if (first) _firstEnd = now;
}
- (void)cancelTrackingWithEvent:(UIEvent *)event { [self reset]; }
- (void)reset {
    _tapCandidate = NO;
    _firstEnd = 0;
    if (_clickDown) {
        _clickDown = NO;
        _knob.backgroundColor = [UIColor colorWithWhite:0.8 alpha:0.55];
        if (_click) _click(NO);
    }
    [self updatePosition:CGPointZero];
}
@end

// Lightweight tracking without a system slider's animated thumb.
@interface AKPadSlider : UIControl
@property(nonatomic) CGFloat minimumValue, maximumValue, value;
@end
@implementation AKPadSlider
- (CGSize)intrinsicContentSize { return CGSizeMake(120, 36); }
- (void)setValue:(CGFloat)value {
    _value = MIN(_maximumValue, MAX(_minimumValue, value));
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    CGFloat y = CGRectGetMidY(self.bounds);
    CGFloat width = self.bounds.size.width - 26;
    CGFloat x = 13 + width * (_value-_minimumValue)/(_maximumValue-_minimumValue);
    [UIColor.darkGrayColor setFill]; UIRectFill(CGRectMake(13,y-2,width,4));
    [UIColor.systemBlueColor setFill]; UIRectFill(CGRectMake(13,y-2,x-13,4));
    [UIColor.whiteColor setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x-12,y-12,24,24)] fill];
}
- (void)adjust:(CGFloat)value {
    self.value = value;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}
- (void)accessibilityIncrement { [self adjust:_value+.05]; }
- (void)accessibilityDecrement { [self adjust:_value-.05]; }
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    CGFloat fraction = ([touch locationInView:self].x-13)/MAX(1,self.bounds.size.width-26);
    [self adjust:_minimumValue + fraction*(_maximumValue-_minimumValue)];
    return YES;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    return [self beginTrackingWithTouch:touch withEvent:event];
}
@end

@interface AKGamepadOverlay : UIView <UIGestureRecognizerDelegate>
@property(nonatomic, readonly) NSDictionary<NSString *,AKGamepadButton *> *buttons;
@property(nonatomic, readonly) AKGamepadStick *leftStick;
@property(nonatomic, readonly) AKGamepadStick *rightStick;
@property(nonatomic, readonly) AKGamepadLayout *preferences;
@property(nonatomic) BOOL controlsVisible;
@property(nonatomic, readonly) BOOL configuring;
@property(nonatomic, readonly) BOOL editing;
@property(nonatomic, copy) void (^clearModifiers)(void);
@property(nonatomic, copy) void (^configurationChanged)(void);
- (void)reset;
- (void)toggleSettings;
- (void)finishConfiguration;
@end
@implementation AKGamepadOverlay {
    NSDictionary<NSString *,UIView *> *_items;
    NSMutableDictionary<NSString *,NSValue *> *_dragOrigins;
    UIView *_settings;
    UIButton *_editDone;
    UILabel *_hint;
    UIButton *_hapticsSwitch, *_swapShouldersSwitch, *_full, *_compact, *_backdrop;
    UIStackView *_layoutPicker;
    UIStackView *_settingsColumns;
    NSArray<AKPadSlider *> *_sliders;
    NSArray<UILabel *> *_values;
    CAShapeLayer *_editGrid, *_editAxes;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.multipleTouchEnabled = YES;
        // Above the guest surface, below the cursor and keyboard toolbar.
        self.layer.zPosition = 99999;
        _preferences = [[AKGamepadLayout alloc] initWithDefaults:NSUserDefaults.standardUserDefaults];
        _dragOrigins = [NSMutableDictionary new];
        _editGrid = [CAShapeLayer layer]; _editAxes = [CAShapeLayer layer];
        _editGrid.name = @"WolkaraForeverEditGrid"; _editAxes.name = @"WolkaraForeverEditAxes";
        for (CAShapeLayer *layer in @[_editGrid, _editAxes]) {
            layer.fillColor = nil; layer.zPosition = -1; [self.layer addSublayer:layer];
        }
        _editGrid.strokeColor = [UIColor colorWithWhite:1 alpha:0.16].CGColor; _editGrid.lineWidth = 0.5;
        _editAxes.strokeColor = [UIColor.systemYellowColor colorWithAlphaComponent:0.6].CGColor; _editAxes.lineWidth = 1;
        _editAxes.lineDashPattern = @[@4,@4];
        NSArray *elements = @[GCInputButtonA,GCInputButtonB,GCInputButtonX,GCInputButtonY,
            GCInputLeftShoulder,GCInputLeftTrigger,GCInputRightTrigger,GCInputRightShoulder,
            GCInputButtonMenu,@"dpad.up",@"dpad.right",@"dpad.down",@"dpad.left"];
        NSArray *titles = @[@"A",@"B",@"X",@"Y",@"LB",@"LT",@"RT",@"RB",@"+",@"↑",@"→",@"↓",@"←"];
        NSMutableDictionary *buttons = [NSMutableDictionary new];
        UIView *left = [UIView new], *right = [UIView new];
        left.multipleTouchEnabled = right.multipleTouchEnabled = YES;
        [self addSubview:left]; [self addSubview:right];
        for (NSUInteger i=0; i<elements.count; i++) {
            AKGamepadButton *button = [AKGamepadButton new]; button.element = elements[i];
            [button setTitle:titles[i] forState:UIControlStateNormal];
            button.accessibilityLabel = AKHostLocalizedFormat(@"touch.gamepad.button", elements[i]);
            button.accessibilityIdentifier = [@"tolkara.gamepad." stringByAppendingString:elements[i]];
            buttons[elements[i]] = button;
            [(i<4 ? right : i>=9 ? left : self) addSubview:button];
        }
        _buttons = buttons;
        _leftStick = [AKGamepadStick new]; _rightStick = [AKGamepadStick new];
        _leftStick.element = GCInputLeftThumbstick; _rightStick.element = GCInputRightThumbstick;
        _leftStick.accessibilityLabel = AKHostLocalized(@"touch.gamepad.leftStick");
        _rightStick.accessibilityLabel = AKHostLocalized(@"touch.gamepad.rightStick");
        _leftStick.accessibilityIdentifier = @"tolkara.gamepad.leftStick"; _rightStick.accessibilityIdentifier = @"tolkara.gamepad.rightStick";
        [left addSubview:_leftStick]; [right addSubview:_rightStick];
        _items = @{@"left":left,@"right":right,@"LB":buttons[GCInputLeftShoulder],@"LT":buttons[GCInputLeftTrigger],
            @"RB":buttons[GCInputRightShoulder],@"RT":buttons[GCInputRightTrigger],@"menu":buttons[GCInputButtonMenu]};
        for (NSString *name in _items) {
            UIView *item = _items[name]; item.accessibilityIdentifier = [@"wolkaraforever.layout." stringByAppendingString:name];
            // Retain button identifiers used by input tests and accessibility.
            if ([item isKindOfClass:AKGamepadButton.class]) item.accessibilityIdentifier = [@"tolkara.gamepad." stringByAppendingString:((AKGamepadButton *)item).element];
            UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
            pan.delegate = self; [item addGestureRecognizer:pan];
        }
        _editDone = [UIButton buttonWithType:UIButtonTypeSystem];
        [_editDone setTitle:AKHostLocalized(@"touch.gamepad.doneEditing") forState:UIControlStateNormal];
        _editDone.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.96];
        _editDone.tintColor = UIColor.systemYellowColor; _editDone.layer.cornerRadius = 14;
        _editDone.accessibilityIdentifier = @"wolkaraforever.layout.done";
        [_editDone addTarget:self action:@selector(finishConfiguration) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_editDone];
        _hint = [UILabel new]; _hint.text = AKHostLocalized(@"touch.gamepad.dragHint");
        _hint.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        _hint.textColor = UIColor.whiteColor; _hint.textAlignment = NSTextAlignmentCenter;
        _hint.userInteractionEnabled = NO; [self addSubview:_hint];
        [self updateAppearance];
    }
    return self;
}
- (BOOL)configuring { return _settings != nil || _editing; }
- (void)setControlsVisible:(BOOL)visible { _controlsVisible = visible; [self updateAppearance]; }
- (void)updateAppearance {
    self.hidden = !_controlsVisible && !self.configuring;
    for (UIView *item in _items.allValues) {
        item.hidden = !_controlsVisible && !self.configuring;
        item.alpha = _editing ? MAX(0.5,_preferences.opacity) : _preferences.opacity;
        item.layer.borderWidth = _editing ? 1 : ([item isKindOfClass:AKGamepadButton.class] ? 1 : 0);
        item.layer.borderColor = (_editing ? UIColor.systemYellowColor : [UIColor colorWithWhite:1 alpha:0.3]).CGColor;
    }
    // Preview exactly the controls that will be visible after Done.
    BOOL sticksOnly = _preferences.sticksOnly;
    NSArray<UIView *> *placed = _items.allValues;
    for (AKGamepadButton *button in _buttons.allValues) {
        BOOL jump = [button.element isEqualToString:GCInputButtonA];
        if (sticksOnly) button.hidden = !jump;
        else if (![placed containsObject:button]) button.hidden = NO;
        if (jump) [button setTitle:sticksOnly ? AKHostLocalized(@"touch.gamepad.jump") : @"A" forState:UIControlStateNormal];
    }
    // An enabled UIControl is needed for its own pan recognizer to receive
    // touches. The manager suppresses game input throughout configuration.
    for (AKGamepadButton *button in _buttons.allValues) button.enabled = !self.configuring || _editing;
    _leftStick.enabled = _rightStick.enabled = !self.configuring;
    _editDone.hidden = _hint.hidden = !_editing;
    _editGrid.hidden = _editAxes.hidden = !_editing;
    [self setNeedsLayout];
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (self.configuring) return hit; // Editing/settings must never click the game.
    if (hit == self || hit == _items[@"left"] || hit == _items[@"right"]) {
        AKGamepadButton *jump = [self jumpAround:point event:event];
        return jump;
    }
    return hit;
}
// With sticks only, the jump is the one button under the camera stick, and a thumb that is
// steering does not aim: it lands in the gap next to the stick or just under the drawn ring,
// and that touch used to fall through to the game as a camera drag. B, X and Y are hidden in
// this mode, so the lower half of the space around the camera stick, out to 1.4 times the
// ring, is the jump's. Each touch caught this way is logged once, with how far it was from
// the stick, so a device run shows whether the drawn ring was too small.
static const CGFloat AKJumpReachOuter = 146, AKJumpReachInner = 50, AKJumpReachAngle = M_PI / 3;
- (AKGamepadButton *)jumpAround:(CGPoint)point event:(UIEvent *)event {
    if (!_preferences.sticksOnly || self.configuring) return nil;
    AKGamepadButton *jump = _buttons[GCInputButtonA];
    UIView *ring = _items[@"right"];
    if (!jump || jump.hidden || !jump.enabled || !ring || ring.hidden) return nil;
    CGPoint local = [self convertPoint:point toView:ring];
    CGFloat dx = local.x - ring.bounds.size.width / 2, dy = local.y - ring.bounds.size.height / 2;
    CGFloat distance = hypot(dx, dy), fromDown = fabs(atan2(dy, dx) - M_PI_2);
    if (distance < AKJumpReachInner || distance > AKJumpReachOuter || fromDown > AKJumpReachAngle) return nil;
    static NSTimeInterval logged;
    if (event && event.timestamp != logged) {
        logged = event.timestamp;
        AKGamepadLog(@"touch gamepad: jump caught %.0f pt from the camera stick, outside its drawn ring", distance);
    }
    return jump;
}
- (CGRect)usableBounds { return UIEdgeInsetsInsetRect(self.bounds,self.safeAreaInsets); }
- (NSString *)positionName:(NSString *)name {
    if (!_preferences.swapShoulders) return name;
    return @{@"LT":@"LB",@"LB":@"LT",@"RT":@"RB",@"RB":@"RT"}[name] ?: name;
}
- (void)place:(NSString *)name frame:(CGRect)frame baseSize:(CGSize)base safe:(CGRect)safe {
    UIView *item = _items[[self positionName:name]];
    CGRect placed = [_preferences frameForItem:name defaultFrame:frame inBounds:safe];
    item.transform = CGAffineTransformIdentity; item.bounds = (CGRect){CGPointZero,base};
    item.center = CGPointMake(CGRectGetMidX(placed),CGRectGetMidY(placed));
    item.transform = CGAffineTransformMakeScale(placed.size.width/base.width,placed.size.height/base.height);
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGRect safe = [self usableBounds];
    if (_editing) [self layoutEditGridInBounds:safe];
    CGFloat side = MIN(216*_preferences.frontScale,MIN(safe.size.height-70,safe.size.width/2-12));
    side = MAX(44,side);
    CGFloat w = 56*_preferences.rearScale, h = 44*_preferences.rearScale;
    CGFloat left = CGRectGetMinX(safe)+6, right = CGRectGetMaxX(safe)-6;
    CGFloat bottom = CGRectGetMaxY(safe)-6, top = CGRectGetMinY(safe)+8;
    [self place:@"left" frame:CGRectMake(left,bottom-side,side,side) baseSize:CGSizeMake(216,216) safe:safe];
    [self place:@"right" frame:CGRectMake(right-side,bottom-side,side,side) baseSize:CGSizeMake(216,216) safe:safe];
    _leftStick.frame = _rightStick.frame = CGRectMake(56,56,104,104);
    NSArray *leftNames = @[@"dpad.up",@"dpad.right",@"dpad.down",@"dpad.left"];
    NSArray *rightNames = @[GCInputButtonY,GCInputButtonB,GCInputButtonA,GCInputButtonX];
    for (NSUInteger i=0; i<4; i++) {
        AKGamepadButton *a = _buttons[leftNames[i]], *b = _buttons[rightNames[i]];
        if (a.sector != (NSInteger)i) a.sector = i;
        if (b.sector != (NSInteger)i) b.sector = i;
        a.frame = b.frame = CGRectMake(0,0,216,216);
    }
    [self place:@"LT" frame:CGRectMake(left,top,w,h) baseSize:CGSizeMake(56,44) safe:safe];
    [self place:@"LB" frame:CGRectMake(left+w+8,top,w,h) baseSize:CGSizeMake(56,44) safe:safe];
    [self place:@"RT" frame:CGRectMake(right-w,top,w,h) baseSize:CGSizeMake(56,44) safe:safe];
    [self place:@"RB" frame:CGRectMake(right-w*2-8,top,w,h) baseSize:CGSizeMake(56,44) safe:safe];
    // The app's toolbar sits at the bottom centre (TouchControls, 44 pt tall and 8 pt up): the
    // full layout's menu button waits just above it rather than under it.
    [self place:@"menu" frame:CGRectMake(CGRectGetMidX(self.bounds)-22,CGRectGetMaxY(safe)-8-44-8-44,44,44)
        baseSize:CGSizeMake(44,44) safe:safe];
    _editDone.frame = CGRectMake(CGRectGetMidX(safe)-70,CGRectGetMinY(safe)+60,140,40);
    _hint.frame = CGRectMake(CGRectGetMidX(safe)-150,CGRectGetMinY(safe)+103,300,22);
    if (_settings) {
        // Keep the fixed toolbar clear: it sits at the bottom, so the sheet hangs from the top.
        // Wide screens use two columns; smaller windows retain a scrollable single column and
        // a fixed Done button.
        BOOL wide = safe.size.width >= 620;
        CGFloat width = MIN(wide ? 700 : 390,safe.size.width-24), height = MIN(wide ? 350 : 470,safe.size.height-68);
        _settingsColumns.axis = wide ? UILayoutConstraintAxisHorizontal : UILayoutConstraintAxisVertical;
        _settingsColumns.alignment = wide ? UIStackViewAlignmentTop : UIStackViewAlignmentFill;
        _settingsColumns.distribution = wide ? UIStackViewDistributionFillEqually : UIStackViewDistributionFill;
        _settings.frame = CGRectMake(CGRectGetMidX(safe)-width/2,CGRectGetMinY(safe)+8,width,height);
    }
}
- (void)layoutEditGridInBounds:(CGRect)safe {
    // Symmetric spacing about the safe-area center. Layers are visual guides
    // only: they cannot intercept drags or change a saved control position.
    UIBezierPath *grid = [UIBezierPath bezierPath], *axes = [UIBezierPath bezierPath];
    CGFloat x = CGRectGetMidX(safe), y = CGRectGetMidY(safe), step = 24;
    for (NSInteger column = -(NSInteger)floor(safe.size.width / (2*step)); column*step <= safe.size.width/2; column++) {
        CGFloat line = x + column*step;
        [grid moveToPoint:CGPointMake(line,CGRectGetMinY(safe))]; [grid addLineToPoint:CGPointMake(line,CGRectGetMaxY(safe))];
    }
    for (NSInteger row = -(NSInteger)floor(safe.size.height / (2*step)); row*step <= safe.size.height/2; row++) {
        CGFloat line = y + row*step;
        [grid moveToPoint:CGPointMake(CGRectGetMinX(safe),line)]; [grid addLineToPoint:CGPointMake(CGRectGetMaxX(safe),line)];
    }
    [axes moveToPoint:CGPointMake(x,CGRectGetMinY(safe))]; [axes addLineToPoint:CGPointMake(x,CGRectGetMaxY(safe))];
    [axes moveToPoint:CGPointMake(CGRectGetMinX(safe),y)]; [axes addLineToPoint:CGPointMake(CGRectGetMaxX(safe),y)];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _editGrid.frame = _editAxes.frame = self.bounds;
    _editGrid.path = grid.CGPath; _editAxes.path = axes.CGPath;
    [CATransaction commit];
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    (void)gestureRecognizer; return _editing;
}
- (void)drag:(UIPanGestureRecognizer *)pan {
    NSString *name = [_items allKeysForObject:pan.view].firstObject;
    if (!name || !_editing) return;
    if (pan.state == UIGestureRecognizerStateBegan) {
        [_dragOrigins setObject:[NSValue valueWithCGRect:pan.view.frame] forKey:name]; [self reset];
    }
    CGRect frame = [_dragOrigins[name] CGRectValue];
    if (pan.state == UIGestureRecognizerStateCancelled) {
        [_preferences moveItem:[self positionName:name] toFrame:frame inBounds:[self usableBounds]];
    } else {
        CGPoint delta = [pan translationInView:self];
        frame.origin.x += delta.x; frame.origin.y += delta.y;
        [_preferences moveItem:[self positionName:name] toFrame:frame inBounds:[self usableBounds]];
    }
    [self setNeedsLayout]; [self layoutIfNeeded];
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        [_preferences save]; [_dragOrigins removeObjectForKey:name];
    }
}
- (UILabel *)label:(NSString *)text {
    UILabel *label = [UILabel new]; label.text = text; label.textColor = UIColor.whiteColor;
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium]; label.numberOfLines = 0;
    return label;
}
- (UIButton *)choice:(NSString *)name title:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.accessibilityIdentifier = [@"wolkaraforever.controls." stringByAppendingString:name];
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    button.layer.cornerRadius = 10;
    button.backgroundColor = [UIColor colorWithWhite:.19 alpha:1];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}
- (void)updateChoices {
    _compact.selected = _preferences.sticksOnly;
    _full.selected = !_compact.selected;
    _hapticsSwitch.selected = _preferences.hapticsEnabled;
    _swapShouldersSwitch.selected = !_preferences.swapShoulders;
    for (UIButton *button in @[_compact,_full,_hapticsSwitch,_swapShouldersSwitch]) {
        button.backgroundColor = button.selected ? UIColor.systemBlueColor : [UIColor colorWithWhite:.19 alpha:1];
    }
    for (UIButton *button in @[_hapticsSwitch,_swapShouldersSwitch]) {
        NSString *title = button == _hapticsSwitch ? @"Haptics" : @"Outer triggers";
        [button setTitle:[title stringByAppendingString:button.selected ? @" · On" : @" · Off"] forState:UIControlStateNormal];
    }
}
- (void)removeSettings {
    [_backdrop removeFromSuperview]; _backdrop = nil;
    [_settings removeFromSuperview]; _settings = nil;
    _sliders = nil; _values = nil; _hapticsSwitch = nil; _swapShouldersSwitch = nil;
    _layoutPicker = nil; _full = nil; _compact = nil; _settingsColumns = nil;
}
- (void)toggleSettings {
    if (_settings || _editing) { [self finishConfiguration]; return; }
    [self reset];
    _backdrop = [UIButton buttonWithType:UIButtonTypeCustom];
    _backdrop.frame = self.bounds;
    _backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_backdrop addTarget:self action:@selector(finishConfiguration) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_backdrop];
    _settings = [UIView new]; _settings.backgroundColor = [UIColor colorWithRed:.06 green:.08 blue:.11 alpha:1];
    _settings.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _settings.layer.cornerRadius = 20; _settings.layer.borderWidth = 1;
    _settings.layer.borderColor = [UIColor colorWithWhite:1 alpha:.2].CGColor;
    _settings.accessibilityIdentifier = @"wolkaraforever.controls.settings";
    [self addSubview:_settings];
    UIScrollView *scroll = [UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints = NO; scroll.delaysContentTouches = NO;
    [_settings addSubview:scroll];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[[self label:AKHostLocalized(@"touch.settings.title")]]];
    stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 6; stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    UIStackView *sizes = [UIStackView new], *options = [UIStackView new];
    sizes.axis = options.axis = UILayoutConstraintAxisVertical; sizes.spacing = 6; options.spacing = 8;
    _settingsColumns = [[UIStackView alloc] initWithArrangedSubviews:@[sizes,options]];
    _settingsColumns.spacing = 24; _settingsColumns.alignment = UIStackViewAlignmentTop;
    [stack addArrangedSubview:_settingsColumns];
    NSMutableArray *sliders = [NSMutableArray new], *values = [NSMutableArray new];
    NSArray *names = @[AKHostLocalized(@"touch.settings.transparency"), AKHostLocalized(@"touch.settings.shoulderSize"),
                       AKHostLocalized(@"touch.settings.stickSize")];
    CGFloat initial[] = {1-_preferences.opacity,_preferences.rearScale,_preferences.frontScale};
    CGFloat min[] = {0,0.8,0.65}, max[] = {0.95,1.5,1.4};
    for (NSUInteger i=0; i<3; i++) {
        UILabel *value = [self label:@""]; [values addObject:value]; [sizes addArrangedSubview:value];
        AKPadSlider *slider = [AKPadSlider new]; slider.opaque = NO; slider.contentMode = UIViewContentModeRedraw;
        slider.isAccessibilityElement = YES; slider.accessibilityTraits = UIAccessibilityTraitAdjustable;
        slider.tag = i; slider.minimumValue = min[i]; slider.maximumValue = max[i]; slider.value = initial[i];
        slider.accessibilityLabel = names[i]; slider.accessibilityIdentifier = [@"wolkaraforever.controls." stringByAppendingString:@[@"transparency",@"rearScale",@"frontScale"][i]];
        [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
        [sliders addObject:slider]; [sizes addArrangedSubview:slider];
    }
    _sliders = sliders; _values = values; [self updateValues];
    // Keep both choices above the scroll area, even on short landscape screens.
    _full = [self choice:@"full" title:@"Full gamepad" action:@selector(layoutChanged:)];
    _compact = [self choice:@"sticksOnly" title:@"Sticks + jump" action:@selector(layoutChanged:)];
    _layoutPicker = [[UIStackView alloc] initWithArrangedSubviews:@[_full,_compact]];
    _layoutPicker.spacing = 6;
    _layoutPicker.distribution = UIStackViewDistributionFillEqually;
    _layoutPicker.translatesAutoresizingMaskIntoConstraints = NO;
    [_settings addSubview:_layoutPicker];
    _swapShouldersSwitch = [self choice:@"swapShoulders" title:@"" action:@selector(swapShouldersChanged)];
    _hapticsSwitch = [self choice:@"haptics" title:@"" action:@selector(hapticsChanged)];
    UIButton *edit = [self choice:@"edit" title:AKHostLocalized(@"touch.settings.edit") action:@selector(beginEditing)];
    for (UIButton *option in @[_swapShouldersSwitch,_hapticsSwitch,edit]) {
        [options addArrangedSubview:option];
        [option.heightAnchor constraintEqualToConstant:44].active = YES;
    }
    [self updateChoices];
    UIButton *reset = [self choice:@"reset" title:AKHostLocalized(@"touch.settings.reset") action:@selector(resetLayout)];
    UIButton *done = [self choice:@"done" title:AKHostLocalized(@"common.done") action:@selector(finishConfiguration)];
    done.backgroundColor = UIColor.systemBlueColor;
    UIStackView *footer = [[UIStackView alloc] initWithArrangedSubviews:@[reset,done]];
    footer.spacing = 6; footer.axis = UILayoutConstraintAxisHorizontal; footer.distribution = UIStackViewDistributionFillEqually;
    footer.translatesAutoresizingMaskIntoConstraints = NO; [_settings addSubview:footer];
    [NSLayoutConstraint activateConstraints:@[
        [footer.bottomAnchor constraintEqualToAnchor:_settings.bottomAnchor constant:-8], [footer.heightAnchor constraintEqualToConstant:44],
        [footer.leadingAnchor constraintEqualToAnchor:_settings.leadingAnchor constant:18], [footer.trailingAnchor constraintEqualToAnchor:_settings.trailingAnchor constant:-18],
        [_layoutPicker.topAnchor constraintEqualToAnchor:_settings.topAnchor constant:10],
        [_layoutPicker.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor],
        [_layoutPicker.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor],
        [_layoutPicker.heightAnchor constraintEqualToConstant:44],
        [scroll.topAnchor constraintEqualToAnchor:_layoutPicker.bottomAnchor constant:8], [scroll.bottomAnchor constraintEqualToAnchor:footer.topAnchor constant:-8],
        [scroll.leadingAnchor constraintEqualToAnchor:_settings.leadingAnchor constant:18], [scroll.trailingAnchor constraintEqualToAnchor:_settings.trailingAnchor constant:-18],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor], [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor], [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor]
    ]];
    [self updateAppearance]; if (self.configurationChanged) self.configurationChanged();
}
- (void)updateValues {
    _values[0].text = AKHostLocalizedFormat(@"touch.settings.transparency.value", (1-_preferences.opacity)*100);
    _values[1].text = AKHostLocalizedFormat(@"touch.settings.shoulderSize.value", _preferences.rearScale*100);
    _values[2].text = AKHostLocalizedFormat(@"touch.settings.stickSize.value", _preferences.frontScale*100);
    for (NSUInteger i=0; i<_sliders.count; i++) _sliders[i].accessibilityValue = _values[i].text;
}
- (void)sliderChanged:(AKPadSlider *)slider {
    if (slider.tag == 0) _preferences.opacity = 1-slider.value;
    else if (slider.tag == 1) _preferences.rearScale = slider.value;
    else if (slider.tag == 2) _preferences.frontScale = slider.value;
    [self updateValues]; [self updateAppearance]; // Save when leaving the sheet.
}
- (void)swapShouldersChanged {
    _preferences.swapShoulders = !_preferences.swapShoulders; [_preferences save];
    [self updateChoices]; [self updateAppearance];
}
- (void)layoutChanged:(UIButton *)sender {
    _preferences.sticksOnly = sender == _compact;
    [self updateChoices]; [self updateAppearance];
}
- (void)hapticsChanged {
    _preferences.hapticsEnabled = !_preferences.hapticsEnabled;
    [self updateChoices];
}
- (void)beginEditing {
    [self reset]; [_preferences save]; _editing = YES; [self removeSettings];
    [self updateAppearance]; if (self.configurationChanged) self.configurationChanged();
}
- (void)resetLayout {
    [self reset]; [_preferences reset];
    _sliders[0].value = 1-_preferences.opacity; _sliders[1].value = _preferences.rearScale; _sliders[2].value = _preferences.frontScale;
    [self updateChoices];
    [self updateValues]; [self updateAppearance];
}
- (void)finishConfiguration {
    [self reset]; [_preferences save]; _editing = NO; [_dragOrigins removeAllObjects];
    [self removeSettings];
    [self updateAppearance]; if (self.configurationChanged) self.configurationChanged();
}
- (void)reset {
    if (self.clearModifiers) self.clearModifiers();
    for (AKGamepadButton *button in _buttons.allValues) [button releaseInput];
    [_leftStick reset]; [_rightStick reset];
}
@end

// Separate relative surface and buttons so lifting the moving thumb does
// not release a window being dragged. Blank areas still pass through.
@interface AKTrackSurface : UIControl
@property(nonatomic) CGPoint previous;
@property(nonatomic) CGFloat speed;
@property(nonatomic, copy) void (^motion)(CGPoint);
@end
@implementation AKTrackSurface
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    self.previous = [touch locationInView:self];
    return YES;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    CGPoint p = [touch locationInView:self];
    if (_motion) _motion(CGPointMake((p.x-_previous.x)*_speed,(p.y-_previous.y)*_speed));
    _previous = p;
    return YES;
}
@end

@interface AKTrackpad : UIView
@property(nonatomic) AKTrackSurface *surface;
@property(nonatomic) NSArray<AKGamepadButton *> *clicks;
- (void)releaseClicks;
@end
@implementation AKTrackpad
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.multipleTouchEnabled = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.layer.zPosition = 2;
        _surface = [AKTrackSurface new];
        _surface.accessibilityIdentifier = @"apb.trackpad";
        _surface.backgroundColor = [UIColor colorWithWhite:.08 alpha:.48];
        _surface.layer.cornerRadius = 24;
        _surface.layer.borderWidth = 1.5;
        _surface.layer.borderColor = [UIColor colorWithWhite:1 alpha:.55].CGColor;
        CGFloat speed = [NSUserDefaults.standardUserDefaults doubleForKey:@"APBPadSpeed"];
        _surface.speed = speed >= .5 && speed <= 3 ? speed : 1;
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0,10,0,24)];
        label.text = @"Trackpad"; label.textColor = UIColor.whiteColor;
        label.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        label.textAlignment = NSTextAlignmentCenter;
        label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [_surface addSubview:label];
        [self addSubview:_surface];
        _clicks = @[[AKGamepadButton new],[AKGamepadButton new]];
        for (NSInteger i=0; i<2; i++) {
            AKGamepadButton *button = _clicks[i];
            button.tag = i;
            button.accessibilityIdentifier = i ? @"apb.rightClick" : @"apb.leftClick";
            [button setTitle:i ? @"Right" : @"Left" forState:UIControlStateNormal];
            [self addSubview:button];
        }
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect box = UIEdgeInsetsInsetRect(self.bounds,self.safeAreaInsets);
    CGFloat side = MAX(88,MIN(272,MIN(box.size.width*.44,box.size.height-74)));
    CGFloat y = CGRectGetMaxY(box)-14;
    _surface.frame = CGRectMake(CGRectGetMaxX(box)-side-14,y-side,side,side);
    CGFloat width = MIN(108, (box.size.width-side-48)/2);
    for (NSInteger i=0; i<2; i++)
        _clicks[i].frame = CGRectMake(CGRectGetMinX(box)+14+i*(width+10),y-72,width,72);
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
- (void)releaseClicks {
    for (AKGamepadButton *button in _clicks) [button releaseInput];
}
@end

@implementation AKTouchGamepad {
    APBPerformance *_performance;
    NSTimer *_performanceClock;
    AKTrackpad *_trackpad;
    AKGamepadButton *_lb, *_rb;
    BOOL _pairEnabled, _paired, _unlocking, _candidate;
    NSTimeInterval _pairTime;
    __weak UIView *_host;
    GCVirtualController *_virtualController;
    AKGamepadOverlay *_overlay;
    AKTouchHaptics *_haptics;
    BOOL _active, _connecting, _cancelConnect, _failed, _invalidated;
    UIView *_apbPopup;
    BOOL _spaceDown;
    AKGamepadButton *_aimOwner;
    AKGamepadStick *_aimIndicator;
    CGFloat _aimRadius;
    NSArray<AKGamepadButton *> *_modifiers;
    BOOL _lockEnabled, _autoRelease, _modifierFeedback;
}
- (instancetype)initWithHostView:(UIView *)host {
    if ((self = [super init])) {
        _host = host; _enabled = YES;
        _haptics = [self makeHaptics];
        _overlay = [[AKGamepadOverlay alloc] initWithFrame:host.bounds];
        _overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        _overlay.layer.zPosition = 2; // Above the game Metal layer.
        [host addSubview:_overlay];
        __weak AKTouchGamepad *weakSelf = self;
        _performance = [APBPerformance new];
        _performanceClock = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
            AKTouchGamepad *pad = weakSelf;
            if (!pad) { [timer invalidate]; return; }
            [pad->_performance sample:!pad.keyboardVisible && [pad hostIsActive]];
        }];
        NSMutableArray *modifiers = [NSMutableArray new];
        NSDictionary *keys = @{@"LT":GCInputLeftTrigger, @"RT":GCInputRightTrigger,
                               @"LB":GCInputLeftShoulder, @"RB":GCInputRightShoulder};
        double sensitivity = [NSUserDefaults.standardUserDefaults doubleForKey:@"APBAimSensitivity"];
        if (!isfinite(sensitivity) || sensitivity <= 0) sensitivity = 1;
        _aimRadius = 26 / MAX(.5, MIN(2, sensitivity));
        for (NSString *key in keys) {
            AKGamepadButton *button = _overlay.buttons[keys[key]];
            NSString *mode = AKShoulderMode(key);
            if ([mode isEqualToString:@"sticky"]) [modifiers addObject:button];
            if ([mode isEqualToString:@"joystick"]) {
                button.aimMoved = ^(AKGamepadButton *source, CGPoint origin, CGPoint point) {
                    [weakSelf aimFrom:source origin:origin point:point];
                };
            }
        }
        _modifiers = modifiers.copy;
        _lb = _overlay.buttons[GCInputLeftShoulder];
        _rb = _overlay.buttons[GCInputRightShoulder];
        _pairEnabled = ![NSUserDefaults.standardUserDefaults boolForKey:@"APBNoPair"];
        _lockEnabled = AKStickyOption(@"Lock", YES);
        _autoRelease = AKStickyOption(@"Release", YES);
        _modifierFeedback = AKStickyOption(@"Haptics", YES);
        _overlay.clearModifiers = ^{ [weakSelf clearModifiers]; };
        _overlay.configurationChanged = ^{
            AKTouchGamepad *self = weakSelf;
            [self updateHaptics];
            if (self.visibilityChanged) self.visibilityChanged(self.visible);
        };
        for (AKGamepadButton *button in _overlay.buttons.allValues)
            [button addTarget:self action:@selector(buttonChanged:) forControlEvents:UIControlEventValueChanged];
        _overlay.leftStick.click = ^(BOOL down) { [weakSelf stickClick:YES down:down]; };
        _overlay.rightStick.click = ^(BOOL down) { [weakSelf stickClick:NO down:down]; };
        [_overlay.leftStick addTarget:self action:@selector(stickChanged:) forControlEvents:UIControlEventValueChanged];
        [_overlay.rightStick addTarget:self action:@selector(stickChanged:) forControlEvents:UIControlEventValueChanged];
        _active = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSString *name in @[GCControllerDidConnectNotification, GCControllerDidDisconnectNotification,
                                 UIWindowDidBecomeKeyNotification, UIWindowDidResignKeyNotification,
                                 UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeHiddenNotification])
            [center addObserver:self selector:@selector(environmentChanged:) name:name object:nil];
        [center addObserver:self selector:@selector(activate:) name:UIApplicationDidBecomeActiveNotification object:nil];
        [center addObserver:self selector:@selector(deactivate:) name:UIApplicationWillResignActiveNotification object:nil];
    }
    return self;
}
- (NSArray<GCController *> *)connectedControllers { return GCController.controllers; }
- (AKTouchHaptics *)makeHaptics { return [AKTouchHaptics new]; }
- (void)updateHaptics { _haptics.enabled = _visible && !_overlay.configuring && _overlay.preferences.hapticsEnabled; }
- (GCVirtualController *)makeController {
    GCVirtualControllerConfiguration *configuration = [GCVirtualControllerConfiguration new];
    configuration.hidden = YES;
    // The configuration still applies the standard overlay's restrictions:
    // declaring D-pad plus left stick (or Menu/Options) throws even when hidden.
    // The connected extended profile provides D-pad and Menu nonetheless;
    // the public setters for both are covered by the real-controller fixture.
    configuration.elements = [NSSet setWithArray:@[GCInputLeftThumbstick,GCInputRightThumbstick,
        GCInputButtonA,GCInputButtonB,GCInputButtonX,GCInputButtonY,
        GCInputLeftShoulder,GCInputRightShoulder,GCInputLeftTrigger,GCInputRightTrigger]];
    return [[GCVirtualController alloc] initWithConfiguration:configuration];
}
- (BOOL)hostIsActive {
    UIWindow *window = _host.window;
    return _active && window.isKeyWindow && !window.hidden && !_host.hidden;
}
- (BOOL)hasPhysicalController {
    GCController *own = _virtualController.controller;
    for (GCController *controller in [self connectedControllers]) {
        // Snapshots are app-created state, not connected hardware. Our own
        // connection notification must not cause us to disconnect ourselves.
        if (controller != own && !controller.isSnapshot &&
            (controller.extendedGamepad || controller.microGamepad)) return YES;
    }
    return NO;
}
- (BOOL)wantsController {
    return !_invalidated && _enabled && !_keyboardVisible && [self hostIsActive];
}
- (void)setVisible:(BOOL)visible {
    if (!visible) [self holdSpace:NO];
    if (_visible == visible) return;
    [self dismissPadMenu];
    _visible = visible; _overlay.controlsVisible = visible;
    [self updateHaptics];
    if (self.visibilityChanged) self.visibilityChanged(visible);
}
// With sticks only, the one button is "Saut", and it jumps with the game's own jump key,
// Space, which the game's default bindings always have. Whether its gamepad layout binds A
// to Jump was never checked: on 2026-11-05 the controller received A 48 times while the
// player ran, 20 to 179 ms each, and the character did not jump once. The key is held as long
// as the finger is (a held Space swims or flies up), and a release always goes out, even if
// the controls were hidden meanwhile. A host without the key method keeps the gamepad's A.
- (BOOL)jumpsWithSpace:(AKGamepadButton *)button {
    return [button.element isEqualToString:GCInputButtonA] && _overlay.preferences.sticksOnly &&
        [_host respondsToSelector:@selector(touchKey:characters:pressed:)];
}
- (void)holdSpace:(BOOL)down {
    if (_spaceDown == down) return;
    _spaceDown = down;
    [(id<AKTouchControlsDelegate>)_host touchKey:49 characters:@" " pressed:down];
}
- (void)unlockPair {
    if (!_paired) return;
    _paired = NO;
    for (AKGamepadButton *button in @[_lb,_rb]) {
        button.latch = AKIdle;
        [_virtualController setValue:0 forButtonElement:button.element];
    }
}
// Observe two short overlapping presses. A regular tap never waits for
// a second tap and an aiming drag cannot complete the gesture.
- (BOOL)pairEvent:(AKGamepadButton *)button {
    if (!_pairEnabled || (button != _lb && button != _rb)) return NO;
    AKGamepadButton *other = button == _lb ? _rb : _lb;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (_paired) {
        if (button.pressed) {
            [self unlockPair];
            _unlocking = YES;
            if (_modifierFeedback) [_haptics modifierChangedLocked:NO];
        }
        return YES;
    }
    if (_unlocking) {
        _unlocking = button.pressed || other.pressed;
        return YES;
    }
    if (button.pressed) {
        button.downAt = now;
        _candidate = other.pressed && now-other.downAt <= .18 && !_aimOwner;
        if (!_candidate && other.pressed) _pairTime = 0;
        return NO;
    }
    if (!_candidate || !button.tap || button == _aimOwner) {
        _candidate = NO;
        _pairTime = 0;
        return NO;
    }
    if (other.pressed) return NO;
    _candidate = NO;
    if (!_pairTime || now-_pairTime > .48) {
        _pairTime = now;
        return NO;
    }
    _pairTime = 0;
    _paired = YES;
    for (AKGamepadButton *bumper in @[_lb,_rb]) {
        bumper.latch = AKPaired;
        [_virtualController setValue:1 forButtonElement:bumper.element];
    }
    if (_modifierFeedback) [_haptics modifierChangedLocked:YES];
    return YES;
}
- (void)clearModifiers {
    _candidate = _unlocking = NO;
    _pairTime = 0;
    [self unlockPair];
    for (AKGamepadButton *button in _modifiers) {
        if (button.latch != AKIdle) {
            button.latch = AKIdle;
            [_virtualController setValue:0 forButtonElement:button.element];
        }
        button.used = NO;
    }
}
- (void)modifierChanged:(AKGamepadButton *)button {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (button.pressed) {
        button.downAt = now;
        button.used = NO;
        if (button.latch == AKIdle) {
            [_virtualController setValue:1 forButtonElement:button.element];
            if (_modifierFeedback) [_haptics buttonPressed];
        }
        return;
    }
    AKLatch next = AKIdle;
    if (button.tap && !button.used) {
        if (button.latch == AKIdle) {
            next = AKArmed;
            button.armedAt = now;
        } else if (button.latch == AKArmed && _lockEnabled && button.downAt - button.armedAt <= .32) {
            next = AKLocked;
        }
    }
    if (next == AKIdle) [_virtualController setValue:0 forButtonElement:button.element];
    if (next != button.latch) {
        button.latch = next;
        if (_modifierFeedback) [_haptics modifierChangedLocked:next == AKLocked];
    }
}
// Send the action's up event before lifting its modifiers. Movement and
// targeting never consume an armed layer.
- (void)actionChanged:(AKGamepadButton *)action {
    for (AKGamepadButton *modifier in _modifiers) {
        if (action.pressed) {
            if (modifier.pressed || modifier.latch == AKArmed) modifier.used = YES;
        } else if (_autoRelease && modifier.used && modifier.latch == AKArmed && !modifier.pressed) {
            for (AKGamepadButton *other in _overlay.buttons.allValues)
                if (other.sector >= 0 && other.pressed) return;
            modifier.latch = AKIdle;
            [_virtualController setValue:0 forButtonElement:modifier.element];
            if (_modifierFeedback) [_haptics modifierChangedLocked:NO];
        }
    }
}
- (void)aimFrom:(AKGamepadButton *)source origin:(CGPoint)origin point:(CGPoint)point {
    if (_trackpad || _paired || _unlocking || !_visible || _overlay.configuring || (_aimOwner && _aimOwner != source)) return;
    CGFloat dx = point.x-origin.x, dy = point.y-origin.y;
    CGFloat distance = hypot(dx, dy), deadZone = 5;
    if (!isfinite(distance) || (!_aimOwner && distance <= deadZone)) return;
    if (!_aimOwner) {
        _candidate = NO;
        _pairTime = 0;
        _aimOwner = source;
        if (!_aimIndicator) {
            _aimIndicator = [[AKGamepadStick alloc] initWithFrame:CGRectMake(0,0,78,78)];
            _aimIndicator.accessibilityIdentifier = @"apb.aim";
            _aimIndicator.isAccessibilityElement = NO;
            _aimIndicator.userInteractionEnabled = NO;
            _aimIndicator.backgroundColor = [UIColor colorWithRed:.03 green:.22 blue:.43 alpha:.64];
            [_overlay addSubview:_aimIndicator];
        }
        _aimIndicator.center = origin;
        _aimIndicator.hidden = NO;
    }
    CGPoint value = CGPointZero;
    if (distance > deadZone) {
        // Limit the radius along this ray to the available screen space.
        CGRect bounds = _overlay.bounds;
        CGFloat ux = dx/distance, uy = dy/distance, radius = _aimRadius;
        if (ux != 0) radius = MIN(radius, ((ux > 0 ? CGRectGetMaxX(bounds) : CGRectGetMinX(bounds))-origin.x)/ux);
        if (uy != 0) radius = MIN(radius, ((uy > 0 ? CGRectGetMaxY(bounds) : CGRectGetMinY(bounds))-origin.y)/uy);
        CGFloat magnitude = MIN(1, (distance-deadZone)/MAX(1,radius-deadZone-1));
        value = CGPointMake(ux*magnitude, -uy*magnitude);
    }
    if (!CGPointEqualToPoint(value, _aimIndicator.position)) {
        [_aimIndicator updatePosition:value];
        [_virtualController setPosition:value forDirectionPadElement:GCInputRightThumbstick];
    }
}
- (void)finishAim {
    _aimOwner = nil;
    _aimIndicator.hidden = YES;
    [_aimIndicator reset];
    // Restore a separately held camera stick, otherwise send neutral.
    [_virtualController setPosition:_overlay.rightStick.position forDirectionPadElement:GCInputRightThumbstick];
}
- (void)buttonChanged:(AKGamepadButton *)button {
    if ([self jumpsWithSpace:button]) {
        if (!button.pressed) { [self holdSpace:NO]; return; }
        if (!_visible || _overlay.configuring) return;
        [_haptics buttonPressed];
        [self holdSpace:YES];
        return;
    }
    if (!_visible || _overlay.configuring) return;
    if (button.pressed && [button.element isEqualToString:GCInputButtonMenu]) [self clearModifiers];
    if ([self pairEvent:button]) return;
    if ([_modifiers containsObject:button]) { [self modifierChanged:button]; return; }
    if (button.pressed) [_haptics buttonPressed];
    if ([button.element hasPrefix:@"dpad."]) {
        CGPoint value = CGPointMake(_overlay.buttons[@"dpad.right"].pressed - _overlay.buttons[@"dpad.left"].pressed,
                                    _overlay.buttons[@"dpad.up"].pressed - _overlay.buttons[@"dpad.down"].pressed);
        [_virtualController setPosition:value forDirectionPadElement:GCInputDirectionPad];
    } else [_virtualController setValue:button.pressed ? 1 : 0 forButtonElement:button.element];
    // Release the shoulder while the direction is still present.
    if (button == _aimOwner && !button.pressed) [self finishAim];
    if (button.sector >= 0) [self actionChanged:button];
}
- (void)stickClick:(BOOL)left down:(BOOL)down {
    AKGamepadStick *stick = left ? _overlay.leftStick : _overlay.rightStick;
    if (down) {
        if (!_visible || _overlay.configuring || _trackpad) return;
        GCExtendedGamepad *pad = _virtualController.controller.extendedGamepad;
        stick.nativeClick = (left ? pad.leftThumbstickButton : pad.rightThumbstickButton) != nil;
        NSNumber *choice = [NSUserDefaults.standardUserDefaults objectForKey:left ? @"APBL3" : @"APBR3"];
        stick.fallbackKey = choice ? choice.integerValue : (left ? 13 : 14);
        if (stick.nativeClick || stick.fallbackKey) [_haptics buttonPressed];
    }
    if (stick.nativeClick) {
        [_virtualController setValue:down ? 1 : 0 forButtonElement:left ? GCInputLeftThumbstickButton : GCInputRightThumbstickButton];
    } else if (stick.fallbackKey > 0 && stick.fallbackKey <= 14 &&
               [_host respondsToSelector:@selector(touchKey:characters:pressed:)]) {
        static const unsigned short keys[] = {0,0x7a,0x78,0x63,0x76,0x60,0x61,0x62,0x64,0x65,0x6d,0x67,0x6f,0x69,0x6b};
        unichar character = 0xF703 + stick.fallbackKey;
        [(id<AKTouchControlsDelegate>)_host touchKey:keys[stick.fallbackKey]
            characters:[NSString stringWithCharacters:&character length:1] pressed:down];
    }
    if (!down) { stick.nativeClick = NO; stick.fallbackKey = 0; }
}
- (void)stickChanged:(AKGamepadStick *)stick {
    if (_trackpad || (_aimOwner && stick == _overlay.rightStick)) return;
    if (_visible && !_overlay.configuring) {
        [_haptics stickMoved:stick.position left:stick == _overlay.leftStick];
        [_virtualController setPosition:stick.position forDirectionPadElement:stick.element];
    }
}
- (void)disconnectController {
    [self closeTrackpad];
    [self holdSpace:NO];
    GCVirtualController *controller = _virtualController;
    // Explicitly release our held controls before removing the virtual device.
    // No value or handler on a physical controller is changed.
    [_overlay reset];
    _virtualController = nil;
    [controller disconnect];
    [self setVisible:NO];
}
- (void)refresh {
    NSAssert(NSThread.isMainThread, @"Touch controller lifecycle belongs on the main thread");
    if ([self hasPhysicalController] && _overlay.configuring) [_overlay finishConfiguration];
    if (_connecting) {
        // Wait for this attempt's reply before starting another one. A late
        // successful connect must not bring controls back after suspension.
        if (![self wantsController]) { _cancelConnect = YES; [_virtualController disconnect]; }
        return;
    }
    if (![self wantsController] || [self hasPhysicalController]) {
        [self disconnectController]; return;
    }
    if (_virtualController || _failed) return;
    _virtualController = [self makeController];
    _connecting = YES; _cancelConnect = NO;
    GCVirtualController *connecting = _virtualController;
    __weak AKTouchGamepad *weakSelf = self;
    [connecting connectWithReplyHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            AKTouchGamepad *self = weakSelf;
            if (!self) { [connecting disconnect]; return; }
            self->_connecting = NO;
            BOOL cancelled = self->_cancelConnect;
            self->_cancelConnect = NO;
            if (error || cancelled || ![self wantsController] || [self hasPhysicalController]) {
                if (error) NSLog(@"[TouchGamepad] Connection failed: %@ (%ld)",error.domain,(long)error.code);
                self->_failed = error != nil;
                [self disconnectController];
                if (cancelled && !error) [self refresh];
                return;
            }
            [self setVisible:YES];
        });
    }];
}
- (void)environmentChanged:(NSNotification *)note {
    (void)note;
    // GC notifications can precede connect's reply or arrive off-main. Defer
    // enumeration until the system finishes the connection transaction.
    __weak AKTouchGamepad *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf refresh]; });
}
- (void)activate:(NSNotification *)note {
    (void)note; _active = YES; _failed = NO; [self refresh];
}
- (void)deactivate:(NSNotification *)note {
    (void)note; [self dismissPadMenu]; [_overlay finishConfiguration]; _active = NO; [self refresh];
}
- (void)setEnabled:(BOOL)enabled {
    _enabled = enabled; _failed = NO; [self refresh];
}
- (void)setKeyboardVisible:(BOOL)visible {
    [self dismissPadMenu];
    _keyboardVisible = visible; [self refresh];
}
- (BOOL)configuring { return _overlay.configuring; }
- (void)dismissPadMenu {
    [_apbPopup removeFromSuperview];
    _apbPopup = nil;
}
- (void)clickChanged:(AKGamepadButton *)button {
    if (self.mouseButton) self.mouseButton(button.tag,button.pressed);
}
- (void)closeTrackpad {
    if (!_trackpad) return;
    [_trackpad releaseClicks];
    _trackpad.surface.motion = nil;
    [_trackpad removeFromSuperview];
    _trackpad = nil;
    _overlay.hidden = !_visible;
    if (self.trackpadChanged) self.trackpadChanged(NO);
}
- (void)openTrackpad {
    if (!_visible || _overlay.configuring || _trackpad) return;
    [_overlay reset];
    _overlay.hidden = YES;
    _trackpad = [[AKTrackpad alloc] initWithFrame:_host.bounds];
    _trackpad.surface.motion = self.mouseMotion;
    for (AKGamepadButton *button in _trackpad.clicks)
        [button addTarget:self action:@selector(clickChanged:) forControlEvents:UIControlEventValueChanged];
    [_host addSubview:_trackpad];
    if (self.trackpadChanged) self.trackpadChanged(YES);
}
- (void)showStatsOn:(UILabel *)badge qualityStep:(void (^)(BOOL))step {
    _performance.badge = badge;
    _performance.qualityStep = step;
    [_performance render];
}
- (void)cycleStickKey:(UIButton *)sender {
    BOOL left = sender.tag == 20;
    NSString *key = left ? @"APBL3" : @"APBR3";
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSNumber *saved = [d objectForKey:key];
    int current = saved ? saved.intValue : (left ? 13 : 14);
    [d setInteger:(current+1)%15 forKey:key];
    [self updateStickKey:sender];
}
- (void)updateStickKey:(UIButton *)button {
    BOOL left = button.tag == 20;
    NSNumber *saved = [NSUserDefaults.standardUserDefaults objectForKey:left ? @"APBL3" : @"APBR3"];
    int key = saved ? saved.intValue : (left ? 13 : 14);
    GCExtendedGamepad *pad = _virtualController.controller.extendedGamepad;
    BOOL native = (left ? pad.leftThumbstickButton : pad.rightThumbstickButton) != nil;
    NSString *binding = native ? @"Native" : key ? [NSString stringWithFormat:@"F%d",key] : @"Off";
    [button setTitle:[NSString stringWithFormat:@"%@  ·  %@",left ? @"L3" : @"R3",binding] forState:0];
    button.enabled = !native;
}
- (void)showStickSettings {
    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(0,0,MIN(430,_host.bounds.size.width-30),212)];
    panel.center = CGPointMake(CGRectGetMidX(_host.bounds),CGRectGetMidY(_host.bounds));
    panel.backgroundColor = [UIColor colorWithRed:.06 green:.08 blue:.13 alpha:.98];
    panel.layer.cornerRadius = 16;
    [_apbPopup addSubview:panel];
    CGFloat width = panel.bounds.size.width;
    UILabel *help = [[UILabel alloc] initWithFrame:CGRectMake(10,6,width-20,82)];
    help.text = @"Double-tap a stick center. Hold the second tap to hold the click. Tap below to cycle fallback keys, then bind them in WoW.";
    help.numberOfLines = 4;
    help.font = [UIFont systemFontOfSize:15];
    help.textAlignment = NSTextAlignmentCenter;
    help.textColor = UIColor.whiteColor;
    [panel addSubview:help];
    for (int i=0;i<3;i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.tag = 20+i;
        b.layer.cornerRadius = 10;
        b.backgroundColor = i==2 ? UIColor.systemBlueColor : [UIColor colorWithWhite:.22 alpha:1];
        b.frame = i==2 ? CGRectMake(12,151,width-24,48) :
                          CGRectMake(12+i*(width-16)/2,93,(width-32)/2,48);
        b.accessibilityIdentifier = @[@"apb.l3",@"apb.r3",@"apb.stickDone"][i];
        [b setTitle:@"Done" forState:0];
        if (i!=2) [self updateStickKey:b];
        [b addTarget:self action:i==2 ? @selector(dismissPadMenu) : @selector(cycleStickKey:)
            forControlEvents:UIControlEventTouchUpInside];
        [panel addSubview:b];
    }
}
- (void)padChoice:(UIButton *)sender {
    if (sender.tag == 14 || sender.tag == 15) {
        for (UIView *child in _apbPopup.subviews) if (child.tag >= 10) [child removeFromSuperview];
        if (sender.tag == 14) [_performance showIn:_apbPopup owner:self done:@selector(dismissPadMenu)];
        else [self showStickSettings];
        return;
    }
    [self dismissPadMenu];
    if (sender.tag == 10) {
        self.enabled = !self.enabled;
        [NSUserDefaults.standardUserDefaults setBool:!self.enabled forKey:@"APBPadOff"];
    } else if (sender.tag == 11) {
        if (self.visible) [self toggleSettings];
    } else if (sender.tag == 13) {
        if (_trackpad) [self closeTrackpad]; else [self openTrackpad];
    } else if (self.chatRequested) {
        [self closeTrackpad];
        self.chatRequested();
    }
}
- (void)showMenuFromButton:(UIButton *)button {
    // Avoid presenting a UIKit context menu on the game's main thread.
    if (_invalidated || self.configuring || _keyboardVisible || !_host) return;
    [self dismissPadMenu];
    [_overlay reset];
    [_trackpad releaseClicks];
    _apbPopup = [UIView new];
    _apbPopup.frame = _host.bounds;
    _apbPopup.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _apbPopup.layer.zPosition = 4;
    UIButton *outside = [UIButton buttonWithType:UIButtonTypeCustom];
    outside.frame = _apbPopup.bounds;
    outside.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_apbPopup addSubview:outside];
    [outside addTarget:self action:@selector(dismissPadMenu) forControlEvents:UIControlEventTouchUpInside];
    [_host addSubview:_apbPopup];
    NSArray *titles = @[self.enabled ? @"Disable Touch Controls" : @"Enable Touch Controls",
                        @"Customize Layout", @"Chat", _trackpad ? @"Return to Gamepad" : @"Trackpad", @"Performance & Thermals", @"Controller Settings"];
    CGFloat buttonHeight = MIN(48,(_host.bounds.size.height-CGRectGetMaxY(button.frame)-6)/titles.count);
    for (NSUInteger i = 0; i < titles.count; i++) {
        UIButton *choice = [UIButton buttonWithType:UIButtonTypeCustom];
        choice.frame = CGRectMake(CGRectGetMidX(_host.bounds)-120, CGRectGetMaxY(button.frame)+4+i*buttonHeight, 240, buttonHeight-2);
        choice.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
        choice.layer.cornerRadius = 10;
        choice.backgroundColor = [UIColor colorWithWhite:.12 alpha:.98];
        choice.tag = i+10;
        choice.accessibilityIdentifier = @[@"apb.toggle", @"apb.customize", @"apb.chat",@"apb.mouse",@"apb.performance",@"apb.controller"][i];
        choice.enabled = (i != 1 && i != 3) || self.visible;
        [choice setTitle:titles[i] forState:UIControlStateNormal];
        [choice setTitleColor:UIColor.grayColor forState:UIControlStateDisabled];
        [choice addTarget:self action:@selector(padChoice:) forControlEvents:UIControlEventTouchUpInside];
        [_apbPopup addSubview:choice];
    }
}

- (void)toggleSettings { [self closeTrackpad]; [_overlay toggleSettings]; }
- (void)invalidate {
    [_performanceClock invalidate];
    [self dismissPadMenu];
    [_overlay finishConfiguration];
    _invalidated = YES;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self refresh];
    [_overlay removeFromSuperview];
}
- (void)dealloc {
    [_performanceClock invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_virtualController disconnect];
}
@end
