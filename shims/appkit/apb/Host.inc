// Included in SPInputView. The game sees a regular Apple controller. Only
// the compact layout's Jump button needs the keyboard path.
- (void)touchKey:(unsigned short)code characters:(NSString *)chars pressed:(BOOL)pressed {
    SPEvent *e = sp_event(pressed ? SPKeyDown : SPKeyUp);
    e->keyCode = code;
    e->characters = e->charactersIgnoringModifiers = chars;
    sp_post(e);
}

- (void)apbKeyboard:(BOOL)visible {
    _apbPad.keyboardVisible = visible;
    _apbButton.hidden = visible || _apbPad.configuring;
}

- (void)apbMenu {
    _apbButton.hidden = _apbPad.configuring || _apbPad.keyboardVisible;
}
- (void)showPadMenu {
    [_apbPad showMenuFromButton:_apbButton];
}

- (void)apbAttach {
    if (!self.window) {
        if (_apbHeatObserver) [NSNotificationCenter.defaultCenter removeObserver:_apbHeatObserver];
        _apbHeatObserver = nil;
        [_apbHeat removeFromSuperview]; _apbHeat = nil;
        [_apbPad invalidate];
        _apbPad = nil;
        [_apbButton removeFromSuperview];
        _apbButton = nil;
        return;
    }
    if (_apbPad || !getenv("SP_SYSTEM_FLAVOR") || strcmp(getenv("SP_SYSTEM_FLAVOR"), "_forever_")) return;
    _apbPad = [[AKTouchGamepad alloc] initWithHostView:self];
    _apbButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _apbButton.accessibilityLabel = @"Touch Controls";
    [_apbButton setImage:[UIImage systemImageNamed:@"gamecontroller.fill"] forState:UIControlStateNormal];
    _apbButton.tintColor = UIColor.whiteColor;
    _apbButton.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    _apbButton.layer.cornerRadius = 20;
    _apbButton.layer.zPosition = 3;
    [_apbButton addTarget:self action:@selector(showPadMenu) forControlEvents:UIControlEventTouchUpInside];
    _apbButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_apbButton];
    [NSLayoutConstraint activateConstraints:@[
        [_apbButton.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.topAnchor constant:4],
        [_apbButton.centerXAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.centerXAnchor],
        [_apbButton.widthAnchor constraintEqualToConstant:48],
        [_apbButton.heightAnchor constraintEqualToConstant:44]
    ]];
    __weak SPInputView *host = self;
    [self.window.rootViewController setNeedsUpdateOfHomeIndicatorAutoHidden];
    [self.window.rootViewController setNeedsUpdateOfScreenEdgesDeferringSystemGestures];
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"APBThermalBadge"]) {
        _apbHeat = [[UILabel alloc] initWithFrame:CGRectMake(51,10,62,24)];
        _apbHeat.layer.cornerRadius = 8; _apbHeat.clipsToBounds = YES;
        _apbHeat.textAlignment = NSTextAlignmentCenter;
        _apbHeat.font = [UIFont boldSystemFontOfSize:12];
        _apbHeat.backgroundColor = [UIColor colorWithWhite:0 alpha:.75];
        [_apbButton addSubview:_apbHeat];
        __weak UILabel *badge = _apbHeat;
        void (^update)(NSNotification *) = ^(NSNotification *note) {
            NSInteger index = MIN(3,MAX(0,NSProcessInfo.processInfo.thermalState));
            badge.text = @[@"Normal",@"Warm",@"Hot",@"Critical"][index];
            badge.textColor = @[UIColor.systemGreenColor, UIColor.systemYellowColor,
                                UIColor.systemOrangeColor, UIColor.systemRedColor][index];
        };
        update(nil);
        _apbHeatObserver = [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoThermalStateDidChangeNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:update];
    }
    _apbPad.trackpadChanged = ^(BOOL active) {
        SPInputView *view = host;
        if (!view) return;
        if (active) {
            view->_apbWasInside = sp_pointer_inside;
            if (CGPointEqualToPoint(sp_mouse, CGPointZero)) {
                CGSize bounds = sp_game_rect().size;
                sp_mouse_moved_to(CGPointMake(bounds.width/2,bounds.height/2), SPMouseMoved, NO);
            }
        }
        [apb_track_cursor removeFromSuperview];
        apb_track_cursor = nil;
        if (active) {
            // Provide a precise location even when the game hides its cursor.
            apb_track_cursor = [[UIView alloc] initWithFrame:CGRectMake(0,0,14,14)];
            apb_track_cursor.userInteractionEnabled = NO;
            apb_track_cursor.layer.cornerRadius = 7;
            apb_track_cursor.layer.borderColor = UIColor.blackColor.CGColor;
            apb_track_cursor.layer.borderWidth = 2;
            apb_track_cursor.layer.zPosition = 2000;
            apb_track_cursor.backgroundColor = UIColor.whiteColor;
            [view addSubview:apb_track_cursor];
        }
        sp_pointer_inside = active || view->_apbWasInside;
        sp_cursor_update();
        [view->_apbButton setImage:[UIImage systemImageNamed:active ? @"computermouse.fill" : @"gamecontroller.fill"]
                          forState:UIControlStateNormal];
    };
    _apbPad.mouseMotion = ^(CGPoint delta) {
        sp_pointer_inside = YES;
        CGPoint next = CGPointMake(sp_mouse.x + delta.x, sp_mouse.y - delta.y);
        if (sp_mouse_frozen) sp_post_motion(sp_motion_type(), delta.x, delta.y);
        else sp_mouse_moved_to(sp_clamp_to_window(next), sp_motion_type(), NO);
    };
    _apbPad.mouseButton = ^(NSInteger button, BOOL down) {
        SPInputView *view = host;
        if (!view) return;
        NSUInteger bit = 1u << button;
        if (down) {
            if (sp_mouse_buttons & bit) return;
            view->_apbHeldMouse |= bit;
        } else {
            if (!(view->_apbHeldMouse & bit)) return;
            view->_apbHeldMouse &= ~bit;
        }
        sp_mouse_button(button, down, sp_pointer);
    };
    _apbPad.chatRequested = ^{
        if ([NSUserDefaults.standardUserDefaults boolForKey:@"APBMobile"]) {
            sp_kb_press(0x6F, @"\uF70F", NO); // F12 opens WolkaraRoue's selected channel.
        } else {
            sp_keyboard_menu(CGPointZero);
        }
    };
    _apbPad.visibilityChanged = ^(BOOL visible) { [host apbMenu]; };
    _apbPad.enabled = ![NSUserDefaults.standardUserDefaults boolForKey:@"APBPadOff"];
    [self apbMenu];
    [_apbPad refresh];
}
