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
