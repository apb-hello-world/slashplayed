#import "AKHostLocalization.h"
NSString *AKHostLocalized(NSString *key) {
    static NSDictionary *labels;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        labels = @{
            @"common.done": @"Done",
            @"touch.gamepad.automatic": @"Automatic touch controller",
            @"touch.gamepad.hint": @"Show touch controls when no physical controller is connected. Tap to turn off or restore automatic controls.",
            @"touch.gamepad.value.active": @"Active",
            @"touch.gamepad.value.automatic": @"Automatic",
            @"touch.gamepad.value.off": @"Off",
            @"touch.gamepad.button": @"Controller %@",
            @"touch.gamepad.leftStick": @"Controller left stick",
            @"touch.gamepad.rightStick": @"Controller right stick",
            @"touch.gamepad.jump": @"Jump",
            @"touch.gamepad.doneEditing": @"Done editing",
            @"touch.gamepad.dragHint": @"Drag controls to move them",
            @"touch.settings.title": @"Touch controls",
            @"touch.settings.transparency": @"Transparency",
            @"touch.settings.transparency.value": @"Transparency · %.0f%%",
            @"touch.settings.shoulderSize": @"Shoulder button size",
            @"touch.settings.shoulderSize.value": @"Shoulder button size · %.0f%%",
            @"touch.settings.stickSize": @"Sticks and face button size",
            @"touch.settings.stickSize.value": @"Sticks and face button size · %.0f%%",
            @"touch.settings.outerTriggers": @"Triggers on the outside",
            @"touch.settings.sticksOnly": @"Sticks and jump only (hide the other buttons)",
            @"touch.settings.haptics": @"Haptic feedback",
            @"touch.settings.overlay": @"Performance overlay",
            @"touch.settings.overlay.detail": @"Performance overlay (FPS & Thermals)",
            @"touch.settings.edit": @"Edit layout",
            @"touch.settings.edit.detail": @"Move each shoulder button, +, or a stick with its ring. Changes are saved on this device.",
            @"touch.settings.reset": @"Reset to defaults",
        };
    });
    return labels[key] ?: key;
}
NSString *AKHostLocalizedFormat(NSString *key, ...) {
    va_list args;
    va_start(args, key);
    NSString *value = [[NSString alloc] initWithFormat:AKHostLocalized(key) arguments:args];
    va_end(args);
    return value;
}
