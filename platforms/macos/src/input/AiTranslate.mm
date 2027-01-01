#import "AiTranslate.h"
#import <QuartzCore/QuartzCore.h>
#import "../cloud/CloudCandidateRequest.h"
#import "MSIMEClientSession.h"
#import "../../../../shared/apple/TextClient.h"

static NSArray<NSString *> *MSIMEAiSupportedLanguages(void) {
    return @[@"en", @"zh", @"fr", @"ru", @"de", @"ja", @"ko", @"es", @"it", @"pt", @"th", @"vi"];
}

static NSArray<NSString *> *MSIMEAiDefaultLanguages(void) {
    return @[@"en", @"fr", @"ru", @"de", @"ja", @"ko"];
}

static NSString *MSIMEAiLanguageName(NSString *code) {
    static NSDictionary<NSString *, NSString *> *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @{@"en": @"English", @"zh": @"中文", @"fr": @"Français", @"ru": @"Русский",
                  @"de": @"Deutsch", @"ja": @"日本語", @"ko": @"한국어", @"es": @"Español",
                  @"it": @"Italiano", @"pt": @"Português", @"th": @"ไทย", @"vi": @"Tiếng Việt"};
    });
    NSString *name = names[code];
    return name ? [NSString stringWithFormat:@"%@ (%@)", name, code] : code;
}

static BOOL MSIMEAiValidDraftText(NSString *text) {
    if (![text isKindOfClass:NSString.class] || !text.length) return NO;
    for (NSUInteger i = 0; i < text.length; ++i) {
        const unichar c = [text characterAtIndex:i];
        if (c < 0x20 || c == 0x7F || c == 0x2028 || c == 0x2029) return NO;
    }
    return YES;
}

@implementation MSIMEAiTranslateCloudTransport {
    MSIMECloudCandidateRequest *_request;
    NSURLSessionConfiguration *_configuration;
}

- (instancetype)init {
    if ((self = [super init])) _configuration = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    return self;
}

- (void)translateText:(NSString *)text languages:(NSArray<NSString *> *)languages config:(NSDictionary *)config
           completion:(void (^)(NSDictionary<NSString *, NSString *> *, NSString *))completion {
    [self cancel];
    NSDictionary *request = @{@"config": config, @"input": @{@"text": text, @"source_language": @"auto",
                                                              @"target_languages": languages}};
    NSDictionary *descriptor = [MSIMEClientSession aiRealtimeTranslationHTTPRequest:request error:nil];
    if (!descriptor) {
        if (completion) completion(nil, @"云端翻译尚未配置或接口地址无效");
        return;
    }
    __weak MSIMEAiTranslateCloudTransport *weakSelf = self;
    _request = [[MSIMECloudCandidateRequest alloc] initWithAITranslationDescriptor:descriptor
                                                                      configuration:_configuration
                                                                         completion:^(NSData *body) {
        MSIMEAiTranslateCloudTransport *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf->_request = nil;
        NSDictionary<NSString *, NSString *> *translations = body
            ? [MSIMEClientSession parseAIRealtimeTranslationResponse:body error:nil] : nil;
        if (![translations isKindOfClass:NSDictionary.class] || !translations.count) {
            if (completion) completion(nil, @"云端翻译没有返回有效译文");
            return;
        }
        NSMutableDictionary<NSString *, NSString *> *ordered = [NSMutableDictionary dictionary];
        for (NSString *language in languages) {
            NSString *value = translations[language];
            if (![value isKindOfClass:NSString.class] || !value.length) {
                if (completion) completion(nil, @"云端翻译缺少部分目标语言");
                return;
            }
            ordered[language] = value;
        }
        if (completion) completion([ordered copy], nil);
    }];
    [_request start];
}

- (void)cancel {
    [_request cancel];
    _request = nil;
}

- (void)dealloc { [_request cancel]; }
@end

@interface MSIMEAiTranslateRowView : NSView
@property(nonatomic, copy) NSString *languageName;
@property(nonatomic, copy) NSString *detailText;
@property(nonatomic, assign) BOOL selectedRow;
@property(nonatomic, assign) BOOL pendingState;
@property(nonatomic, assign) BOOL errorState;
@property(nonatomic, copy) void (^clickHandler)(void);
- (void)refreshAppearance;
@end

@implementation MSIMEAiTranslateRowView {
    NSTextField *_languageLabel;
    NSTextField *_detailLabel;
    NSProgressIndicator *_spinner;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    if ((self = [super initWithFrame:frameRect])) {
        self.wantsLayer = YES;
        self.layer.cornerRadius = 7;
        _languageLabel = [NSTextField labelWithString:@""];
        _languageLabel.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
        _languageLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _languageLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _detailLabel = [NSTextField labelWithString:@""];
        _detailLabel.font = [NSFont systemFontOfSize:12];
        _detailLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _detailLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _detailLabel.wantsLayer = YES;
        _spinner = [[NSProgressIndicator alloc] initWithFrame:NSZeroRect];
        _spinner.style = NSProgressIndicatorStyleSpinning;
        _spinner.controlSize = NSControlSizeSmall;
        _spinner.indeterminate = YES;
        _spinner.displayedWhenStopped = NO;
        _spinner.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_languageLabel];
        [self addSubview:_spinner];
        [self addSubview:_detailLabel];
        [NSLayoutConstraint activateConstraints:@[
            [_languageLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:12],
            [_languageLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12],
            [_languageLabel.topAnchor constraintEqualToAnchor:self.topAnchor constant:6],
            [_languageLabel.heightAnchor constraintEqualToConstant:17],
            [_detailLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:26],
            [_detailLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12],
            [_detailLabel.topAnchor constraintEqualToAnchor:_languageLabel.bottomAnchor constant:2],
            [_detailLabel.heightAnchor constraintEqualToConstant:17],
            [_spinner.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:11],
            [_spinner.centerYAnchor constraintEqualToAnchor:_detailLabel.centerYAnchor],
            [_spinner.widthAnchor constraintEqualToConstant:12],
            [_spinner.heightAnchor constraintEqualToConstant:12],
        ]];
    }
    return self;
}

- (void)mouseDown:(NSEvent *)event {
    (void)event;
    if (self.clickHandler) self.clickHandler();
}

- (void)refreshAppearance {
    _languageLabel.stringValue = self.languageName ?: @"";
    _detailLabel.stringValue = self.detailText ?: @"";
    const BOOL selected = self.selectedRow;
    self.layer.backgroundColor = selected ? NSColor.controlAccentColor.CGColor : NSColor.clearColor.CGColor;
    _languageLabel.textColor = selected ? NSColor.whiteColor : NSColor.labelColor;
    _detailLabel.textColor = selected ? [NSColor.whiteColor colorWithAlphaComponent:0.92]
        : (self.errorState ? NSColor.systemRedColor : NSColor.secondaryLabelColor);
    [_detailLabel.layer removeAnimationForKey:@"ai-translate-pulse"];
    if (self.pendingState) {
        _spinner.hidden = NO;
        [_spinner startAnimation:nil];
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
        pulse.fromValue = @1.0;
        pulse.toValue = @0.35;
        pulse.duration = 0.75;
        pulse.autoreverses = YES;
        pulse.repeatCount = HUGE_VALF;
        [_detailLabel.layer addAnimation:pulse forKey:@"ai-translate-pulse"];
    } else {
        [_spinner stopAnimation:nil];
        _spinner.hidden = YES;
        _detailLabel.layer.opacity = 1.0;
    }
}
@end

@interface MSIMEAiTranslateLanguagePanel () {
    NSStackView *_stack;
    NSStackView *_rowsStack;
    NSTextField *_titleLabel;
    NSTextField *_statusLabel;
}
@end

@implementation MSIMEAiTranslateLanguagePanel {
    void (^_rowHandler)(NSInteger);
    NSArray<NSString *> *_codes;
}

- (instancetype)initWithRowHandler:(void (^)(NSInteger))rowHandler {
    if ((self = [super initWithContentRect:NSMakeRect(0, 0, 360, 80)
                                  styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                    backing:NSBackingStoreBuffered defer:NO])) {
        _rowHandler = [rowHandler copy];
        self.opaque = NO;
        self.backgroundColor = NSColor.clearColor;
        self.hasShadow = YES;
        self.level = NSPopUpMenuWindowLevel;
        self.hidesOnDeactivate = NO;
        self.becomesKeyOnlyIfNeeded = YES;
        self.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                                  NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorTransient;
        self.releasedWhenClosed = NO;
        NSVisualEffectView *background = [[NSVisualEffectView alloc] initWithFrame:self.contentView.bounds];
        background.material = NSVisualEffectMaterialPopover;
        background.blendingMode = NSVisualEffectBlendingModeBehindWindow;
        background.state = NSVisualEffectStateActive;
        background.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        background.wantsLayer = YES;
        background.layer.cornerRadius = 10;
        background.layer.masksToBounds = YES;
        [self.contentView addSubview:background];
        _titleLabel = [NSTextField labelWithString:@"选择翻译目标语言"];
        _titleLabel.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
        _titleLabel.textColor = NSColor.secondaryLabelColor;
        _rowsStack = [[NSStackView alloc] initWithFrame:NSZeroRect];
        _rowsStack.orientation = NSUserInterfaceLayoutOrientationVertical;
        _rowsStack.alignment = NSLayoutAttributeLeading;
        _rowsStack.spacing = 4;
        _rowsStack.translatesAutoresizingMaskIntoConstraints = NO;
        _statusLabel = [NSTextField labelWithString:@""];
        _statusLabel.font = [NSFont systemFontOfSize:11];
        _statusLabel.textColor = NSColor.secondaryLabelColor;
        _statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _stack = [NSStackView stackViewWithViews:@[_titleLabel, _rowsStack, _statusLabel]];
        _stack.orientation = NSUserInterfaceLayoutOrientationVertical;
        _stack.alignment = NSLayoutAttributeLeading;
        _stack.spacing = 4;
        _stack.translatesAutoresizingMaskIntoConstraints = NO;
        [background addSubview:_stack];
        [NSLayoutConstraint activateConstraints:@[
            [_stack.leadingAnchor constraintEqualToAnchor:background.leadingAnchor constant:12],
            [_stack.trailingAnchor constraintEqualToAnchor:background.trailingAnchor constant:-12],
            [_stack.topAnchor constraintEqualToAnchor:background.topAnchor constant:9],
            [_stack.bottomAnchor constraintEqualToAnchor:background.bottomAnchor constant:-9],
        ]];
    }
    return self;
}

- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }

- (void)updateLanguages:(NSArray<NSString *> *)languages
           translations:(NSDictionary<NSString *, NSString *> *)translations
                pending:(BOOL)pending
                  error:(BOOL)error
          selectedIndex:(NSInteger)index
                 status:(NSString *)status {
    _codes = [languages copy];
    for (NSView *view in [_rowsStack.arrangedSubviews copy]) {
        [_rowsStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    for (NSUInteger i = 0; i < languages.count; ++i) {
        NSString *code = languages[i];
        NSString *translation = translations[code];
        const BOOL waiting = pending && !translation.length;
        const BOOL failed = !pending && !translation.length && error;
        MSIMEAiTranslateRowView *row = [[MSIMEAiTranslateRowView alloc] initWithFrame:NSZeroRect];
        row.translatesAutoresizingMaskIntoConstraints = NO;
        row.languageName = MSIMEAiLanguageName(code);
        row.selectedRow = (NSInteger)i == index;
        row.pendingState = waiting;
        row.errorState = failed;
        row.detailText = waiting ? @"译文生成中…" : (translation.length ? translation
            : (failed ? @"翻译失败，按回车重试" : @"等待译文…"));
        const NSInteger rowIndex = (NSInteger)i;
        __weak MSIMEAiTranslateLanguagePanel *weakSelf = self;
        row.clickHandler = ^{ MSIMEAiTranslateLanguagePanel *strongSelf = weakSelf; if (strongSelf->_rowHandler) strongSelf->_rowHandler(rowIndex); };
        [row.heightAnchor constraintEqualToConstant:50].active = YES;
        [row.widthAnchor constraintEqualToConstant:336].active = YES;
        [_rowsStack addArrangedSubview:row];
        [row refreshAppearance];
    }
    _statusLabel.stringValue = status ?: @"";
    _statusLabel.hidden = !status.length;
    [self layoutIfNeeded];
    NSSize size = [_stack fittingSize];
    [self setContentSize:NSMakeSize(MAX(360, size.width + 24), size.height + 18)];
}

- (void)showBelowRect:(NSRect)rect {
    NSScreen *screen = [self screenForRect:rect];
    NSRect visible = screen ? screen.visibleFrame : NSMakeRect(0, 0, 1440, 900);
    NSSize size = self.frame.size;
    CGFloat x = rect.origin.x;
    CGFloat y = rect.origin.y - size.height - 6;
    if (y < NSMinY(visible) + 6) y = rect.origin.y + rect.size.height + 6;
    x = MAX(NSMinX(visible) + 6, MIN(x, NSMaxX(visible) - size.width - 6));
    y = MAX(NSMinY(visible) + 6, MIN(y, NSMaxY(visible) - size.height - 6));
    [self setFrameOrigin:NSMakePoint(x, y)];
    [self orderFrontRegardless];
}

- (NSScreen *)screenForRect:(NSRect)rect {
    for (NSScreen *screen in NSScreen.screens) if (NSIntersectsRect(rect, screen.visibleFrame)) return screen;
    return NSScreen.mainScreen ?: NSScreen.screens.firstObject;
}

- (void)hide { [self orderOut:nil]; }
@end

@implementation MSIMEAiTranslateSession {
    id<MSIMEAiTranslateTransport> _transport;
    id<MSIMEAiTranslatePanel> _panel;
    __weak id _client;
    BOOL _enabled;
    NSDictionary *_config;
    NSArray<NSString *> *_languages;
    MSIMEAiTranslateState _state;
    NSString *_draft;
    NSInteger _selectedIndex;
    uint64_t _requestGeneration;
    BOOL _pending;
    NSString *_cachedSource;
    NSDictionary<NSString *, NSString *> *_translations;
    NSString *_errorMessage;
}

- (instancetype)initWithTransport:(id<MSIMEAiTranslateTransport>)transport panel:(id<MSIMEAiTranslatePanel>)panel {
    if ((self = [super init])) {
        _transport = transport;
        _panel = panel;
        _languages = MSIMEAiDefaultLanguages();
        _config = @{};
    }
    return self;
}

- (BOOL)enabled { return _enabled; }
- (BOOL)hasDraft { return _draft.length > 0 && _state != MSIMEAiTranslateStateIdle; }
- (NSString *)draftText { return _draft ?: @""; }
- (MSIMEAiTranslateState)state { return _state; }
- (NSArray<NSString *> *)languages { return [_languages copy]; }

- (void)applyPreferences:(NSDictionary *)preferences {
    NSDictionary *raw = [preferences[@"ai_translate"] isKindOfClass:NSDictionary.class] ? preferences[@"ai_translate"] : @{};
    BOOL enabled = [raw[@"enabled"] isKindOfClass:NSNumber.class] && [raw[@"enabled"] boolValue];
    NSString *provider = [raw[@"provider"] isKindOfClass:NSString.class] && [raw[@"provider"] length] ? raw[@"provider"] : @"deepseek";
    NSString *model = [raw[@"model"] isKindOfClass:NSString.class] ? raw[@"model"] : @"deepseek-v4-flash";
    NSString *endpoint = [raw[@"endpoint"] isKindOfClass:NSString.class] && [raw[@"endpoint"] length]
        ? raw[@"endpoint"] : @"https://api.deepseek.com/chat/completions";
    NSString *token = [raw[@"token"] isKindOfClass:NSString.class] ? raw[@"token"] : @"";
    NSDictionary *tokens = [raw[@"tokens"] isKindOfClass:NSDictionary.class] ? raw[@"tokens"] : @{};
    NSMutableArray<NSString *> *languages = [NSMutableArray array];
    NSArray *configured = [raw[@"languages"] isKindOfClass:NSArray.class] ? raw[@"languages"] : MSIMEAiDefaultLanguages();
    NSArray<NSString *> *supported = MSIMEAiSupportedLanguages();
    for (id item in configured) {
        if (![item isKindOfClass:NSString.class]) continue;
        NSString *code = [item lowercaseString];
        if ([supported containsObject:code] && ![languages containsObject:code]) [languages addObject:code];
    }
    if (!languages.count) [languages addObject:@"en"];
    NSDictionary *config = @{@"enabled": @YES, @"provider": provider, @"model": model, @"endpoint": endpoint,
                             @"token": token, @"tokens": tokens};
    const BOOL changed = _enabled != enabled || ![config isEqual:_config] || ![_languages isEqual:languages];
    _enabled = enabled;
    _config = config;
    _languages = [languages copy];
    if ((!enabled || changed) && _state != MSIMEAiTranslateStateIdle) {
        [self cancelDraftForClient:_client clearMarked:YES];
    }
}

- (BOOL)sourceMatchesClient:(id)client {
    if (!_draft.length || client != _client) return NO;
    if (![client respondsToSelector:@selector(markedRange)] ||
        ![client respondsToSelector:@selector(attributedSubstringFromRange:)]) return YES;
    @try {
        NSRange marked = [(id<MSIMETextClient>)client markedRange];
        if (marked.location == NSNotFound || marked.length != _draft.length) return NO;
        NSAttributedString *actual = [(id<MSIMETextClient>)client attributedSubstringFromRange:marked];
        return [actual.string isEqualToString:_draft];
    } @catch (NSException *exception) {
        (void)exception;
        return NO;
    }
}

- (NSAttributedString *)markedDraft {
    return [[NSAttributedString alloc] initWithString:_draft attributes:@{
        NSUnderlineStyleAttributeName: @(NSUnderlineStyleSingle), NSMarkedClauseSegmentAttributeName: @0
    }];
}

- (void)writeMarkedDraftForClient:(id)client {
    if (!client || !_draft.length) return;
    @try {
        [(id<MSIMETextClient>)client setMarkedText:[self markedDraft]
                                    selectionRange:NSMakeRange(_draft.length, 0)
                                replacementRange:NSMakeRange(NSNotFound, NSNotFound)];
        if (self.markedTextWritten) self.markedTextWritten(client);
    } @catch (NSException *exception) { (void)exception; }
}

- (void)clearMarkedTextForClient:(id)client {
    if (!client) return;
    @try {
        [(id<MSIMETextClient>)client setMarkedText:@""
                                    selectionRange:NSMakeRange(0, 0)
                                replacementRange:NSMakeRange(NSNotFound, NSNotFound)];
        if (self.markedTextCleared) self.markedTextCleared(client);
    } @catch (NSException *exception) { (void)exception; }
}

- (void)resetLocalState {
    ++_requestGeneration;
    [_transport cancel];
    _pending = NO;
    _state = MSIMEAiTranslateStateIdle;
    _draft = nil;
    _client = nil;
    _selectedIndex = 0;
    _cachedSource = nil;
    _translations = nil;
    _errorMessage = nil;
    [_panel hide];
}

- (void)cancelDraftForClient:(id)client clearMarked:(BOOL)clearMarked {
    const BOOL shouldClear = clearMarked && client && client == _client && _draft.length;
    [self resetLocalState];
    if (shouldClear) [self clearMarkedTextForClient:client];
}

- (BOOL)stageCommit:(NSString *)text forClient:(id)client {
    if (!_enabled || !client || !MSIMEAiValidDraftText(text)) return NO;
    if (_client && _client != client) [self cancelDraftForClient:_client clearMarked:YES];
    if (_draft.length + text.length > 80) {
        [self resetLocalState];
        return NO;
    }
    if (!_draft.length) {
        _client = client;
        _cachedSource = nil;
        _translations = nil;
    }
    _draft = [(_draft ?: @"") stringByAppendingString:text];
    _state = MSIMEAiTranslateStateDraft;
    _selectedIndex = 0;
    _errorMessage = nil;
    [_panel hide];
    return YES;
}

- (void)selectLanguageAtIndex:(NSInteger)index {
    if (_state != MSIMEAiTranslateStatePicker || index < 0 || (NSUInteger)index >= _languages.count) return;
    _selectedIndex = index;
    [self updatePanelWithStatus:_pending ? @"正在翻译…" : (_errorMessage ?: @"")];
}

- (void)updatePanelWithStatus:(NSString *)status {
    [_panel updateLanguages:_languages
               translations:_translations
                    pending:_pending
                      error:_errorMessage.length > 0
              selectedIndex:_selectedIndex
                     status:status ?: @""];
}

- (void)moveSelection:(NSInteger)delta {
    if (!_languages.count) return;
    const NSInteger count = (NSInteger)_languages.count;
    _selectedIndex = (_selectedIndex + delta) % count;
    if (_selectedIndex < 0) _selectedIndex += count;
    [self updatePanelWithStatus:_pending ? @"正在翻译…" : (_errorMessage ?: @"")];
}

- (void)requestTranslationsForClient:(id)client {
    if (_pending) return;
    if ([_cachedSource isEqualToString:_draft] && _translations.count) return;
    _cachedSource = [_draft copy];
    _translations = nil;
    _pending = YES;
    _errorMessage = nil;
    const uint64_t generation = ++_requestGeneration;
    [self updatePanelWithStatus:@"正在翻译…"];
    __weak MSIMEAiTranslateSession *weakSelf = self;
    [_transport translateText:_draft languages:_languages config:_config
                   completion:^(NSDictionary<NSString *, NSString *> *translations, NSString *errorMessage) {
        MSIMEAiTranslateSession *strongSelf = weakSelf;
        if (!strongSelf || generation != strongSelf->_requestGeneration) return;
        if ((strongSelf->_state != MSIMEAiTranslateStatePicker && strongSelf->_state != MSIMEAiTranslateStateApplying) ||
            ![strongSelf sourceMatchesClient:client]) {
            [strongSelf cancelDraftForClient:nil clearMarked:NO];
            return;
        }
        strongSelf->_pending = NO;
        NSMutableDictionary<NSString *, NSString *> *validated = [NSMutableDictionary dictionary];
        if ([translations isKindOfClass:NSDictionary.class] && !errorMessage.length) {
            for (NSString *language in strongSelf->_languages) {
                NSString *value = translations[language];
                if (![value isKindOfClass:NSString.class] || !value.length) { validated = nil; break; }
                validated[language] = value;
            }
        } else validated = nil;
        if (!validated) {
            strongSelf->_translations = nil;
            strongSelf->_errorMessage = errorMessage.length ? errorMessage : @"翻译失败，按回车重试";
            if (strongSelf->_state == MSIMEAiTranslateStateApplying) strongSelf->_state = MSIMEAiTranslateStatePicker;
            [strongSelf updatePanelWithStatus:strongSelf->_errorMessage];
            return;
        }
        strongSelf->_translations = [validated copy];
        strongSelf->_errorMessage = nil;
        [strongSelf updatePanelWithStatus:@""];
        if (strongSelf->_state == MSIMEAiTranslateStateApplying) [strongSelf commitSelectedForClient:client];
    }];
}

- (void)openPickerForClient:(id)client anchor:(NSRect)anchor {
    _state = MSIMEAiTranslateStatePicker;
    _selectedIndex = 0;
    _errorMessage = nil;
    [self updatePanelWithStatus:_translations.count ? @"" : @"正在翻译…"];
    [_panel showBelowRect:anchor];
    [self requestTranslationsForClient:client];
}

- (void)commitSelectedForClient:(id)client {
    if (!_enabled || client != _client || ![self sourceMatchesClient:client] ||
        _selectedIndex < 0 || (NSUInteger)_selectedIndex >= _languages.count) {
        [self resetLocalState];
        return;
    }
    NSString *language = _languages[(NSUInteger)_selectedIndex];
    NSString *translation = _translations[language];
    if (![translation isKindOfClass:NSString.class] || !translation.length) {
        _errorMessage = @"该语言暂时没有译文，按回车重试";
        [self updatePanelWithStatus:_errorMessage];
        return;
    }
    BOOL (^perform)(id, NSString *) = self.performCommit;
    [self resetLocalState];
    if (perform) perform(client, translation);
}

- (void)confirmSelectionForClient:(id)client {
    if (_state != MSIMEAiTranslateStatePicker) return;
    if (![self sourceMatchesClient:client]) {
        [self cancelDraftForClient:nil clearMarked:NO];
        return;
    }
    if (_errorMessage.length && ![self translationAvailable]) {
        _errorMessage = nil;
        _translations = nil;
        _cachedSource = nil;
        _state = MSIMEAiTranslateStatePicker;
        [self requestTranslationsForClient:client];
        return;
    }
    NSString *language = (NSUInteger)_selectedIndex < _languages.count ? _languages[(NSUInteger)_selectedIndex] : nil;
    if (language && _translations[language].length) {
        [self commitSelectedForClient:client];
    } else {
        _state = MSIMEAiTranslateStateApplying;
        [self updatePanelWithStatus:@"正在翻译…"];
        [self requestTranslationsForClient:client];
    }
}

- (BOOL)translationAvailable {
    if (_selectedIndex < 0 || (NSUInteger)_selectedIndex >= _languages.count) return NO;
    NSString *value = _translations[_languages[(NSUInteger)_selectedIndex]];
    return [value isKindOfClass:NSString.class] && value.length > 0;
}

- (void)deleteLastDraftCharacterForClient:(id)client {
    if (!_draft.length) return;
    NSRange last = [_draft rangeOfComposedCharacterSequenceAtIndex:_draft.length - 1];
    _draft = [_draft substringToIndex:last.location];
    _state = MSIMEAiTranslateStateDraft;
    _translations = nil;
    _cachedSource = nil;
    _errorMessage = nil;
    if (!_draft.length) {
        [self resetLocalState];
        [self clearMarkedTextForClient:client];
    } else {
        [self writeMarkedDraftForClient:client];
    }
}

- (BOOL)appendDirectText:(NSString *)text forClient:(id)client {
    if (_state != MSIMEAiTranslateStateDraft || !_enabled || !_client || client != _client ||
        !MSIMEAiValidDraftText(text) || _draft.length + text.length > 80) return NO;
    _draft = [_draft stringByAppendingString:text];
    _translations = nil;
    _cachedSource = nil;
    _errorMessage = nil;
    [self writeMarkedDraftForClient:client];
    return YES;
}

- (BOOL)handleKeyDown:(NSEvent *)event client:(id)client engineIdle:(BOOL)engineIdle anchor:(NSRect)anchor {
    if (!_enabled || event.type != NSEventTypeKeyDown || !_state || !_draft.length) return NO;
    if (client != _client) { [self cancelDraftForClient:nil clearMarked:NO]; return NO; }
    const BOOL bare = (event.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagControl |
                                             NSEventModifierFlagOption | NSEventModifierFlagCommand)) == 0;
    if ((_state == MSIMEAiTranslateStatePicker || _state == MSIMEAiTranslateStateApplying) &&
        ![self sourceMatchesClient:client]) {
        [self cancelDraftForClient:nil clearMarked:NO];
        return NO;
    }
    if (_state == MSIMEAiTranslateStatePicker || _state == MSIMEAiTranslateStateApplying) {
        if (bare && (event.keyCode == 126 || event.keyCode == 125)) {
            if (_state == MSIMEAiTranslateStatePicker) [self moveSelection:event.keyCode == 126 ? -1 : 1];
            return YES;
        }
        if (bare && (event.keyCode == 36 || event.keyCode == 76)) {
            if (!event.isARepeat && _state == MSIMEAiTranslateStatePicker) [self confirmSelectionForClient:client];
            return YES;
        }
        if (bare && event.keyCode == 53) {
            if (!event.isARepeat) {
                ++_requestGeneration;
                [_transport cancel];
                _pending = NO;
                _state = MSIMEAiTranslateStateDraft;
                _errorMessage = nil;
                [_panel hide];
            }
            return YES;
        }
        ++_requestGeneration;
        [_transport cancel];
        _pending = NO;
        _state = MSIMEAiTranslateStateDraft;
        _errorMessage = nil;
        [_panel hide];
    }
    if (!engineIdle || _state != MSIMEAiTranslateStateDraft) return NO;
    if (![self sourceMatchesClient:client]) { [self cancelDraftForClient:nil clearMarked:NO]; return NO; }
    if (bare && (event.keyCode == 36 || event.keyCode == 76)) {
        if (!event.isARepeat) [self openPickerForClient:client anchor:anchor];
        return YES;
    }
    if (bare && event.keyCode == 53) {
        if (!event.isARepeat) [self cancelDraftForClient:client clearMarked:YES];
        return YES;
    }
    if (bare && event.keyCode == 51) {
        if (!event.isARepeat) [self deleteLastDraftCharacterForClient:client];
        return YES;
    }
    return NO;
}
@end
