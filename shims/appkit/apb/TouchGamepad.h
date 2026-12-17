#import <UIKit/UIKit.h>
#import <GameController/GameController.h>

NS_ASSUME_NONNULL_BEGIN
// Radial analog mapping with a small dead zone and clamped magnitude.
CGPoint AKTouchGamepadStickPosition(CGPoint point, CGSize size);
// Owns only our virtual device. Physical controllers and their handlers stay
// with GameController/the guest. No game events or memory are inspected.
@interface AKTouchGamepad : NSObject
- (instancetype)initWithHostView:(UIView *)host;
@property(nonatomic) BOOL enabled;
@property(nonatomic) BOOL keyboardVisible;
@property(nonatomic, readonly) BOOL visible;
@property(nonatomic, readonly) BOOL configuring;
@property(nonatomic, copy, nullable) void (^visibilityChanged)(BOOL visible);
@property(nonatomic, copy, nullable) void (^chatRequested)(void);
@property(nonatomic, copy, nullable) void (^mouseMotion)(CGPoint delta);
@property(nonatomic, copy, nullable) void (^mouseButton)(NSInteger button, BOOL down);
@property(nonatomic, copy, nullable) void (^trackpadChanged)(BOOL active);
- (void)showStatsOn:(UILabel *)badge qualityStep:(void (^)(BOOL up))step;
- (void)showMenuFromButton:(UIButton *)button;
- (void)refresh;
- (void)toggleSettings;
- (void)invalidate;
@end
NS_ASSUME_NONNULL_END
