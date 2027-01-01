#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import "../../src/input/InputController.mm"
#include <cassert>
#include <cstdio>
#include <sqlite3.h>

@interface AiDraftClient : NSObject <MSIMETextClient>
@property(nonatomic, copy) NSString *document;
@property(nonatomic, copy) NSString *marked;
@property(nonatomic) NSRange markedRangeValue;
@property(nonatomic) NSRange selection;
@property(nonatomic, strong) NSMutableArray<NSString *> *commits;
@end

@implementation AiDraftClient
- (instancetype)init {
    if ((self = [super init])) {
        _document = @"";
        _commits = [NSMutableArray array];
        _markedRangeValue = NSMakeRange(NSNotFound, 0);
    }
    return self;
}
- (NSRange)selectedRange { return self.selection; }
- (NSRange)markedRange { return self.markedRangeValue; }
- (NSAttributedString *)attributedSubstringFromRange:(NSRange)range {
    if (range.location == NSNotFound || range.length > self.document.length ||
        range.location > self.document.length - range.length) return nil;
    return [[NSAttributedString alloc] initWithString:[self.document substringWithRange:range]];
}
- (NSDictionary *)attributesForCharacterIndex:(NSUInteger)index lineHeightRectangle:(NSRect *)rect {
    (void)index;
    if (rect) *rect = NSMakeRect(120, 120, 2, 18);
    return @{};
}
- (void)setMarkedText:(id)text selectionRange:(NSRange)selection replacementRange:(NSRange)replacement {
    (void)replacement;
    NSString *plain = [text isKindOfClass:NSAttributedString.class] ? [text string] : ([text isKindOfClass:NSString.class] ? text : @"");
    NSUInteger location = self.markedRangeValue.location != NSNotFound ? self.markedRangeValue.location
        : (self.selection.location != NSNotFound ? self.selection.location : self.document.length);
    if (self.markedRangeValue.location != NSNotFound) {
        const NSRange old = self.markedRangeValue;
        if (NSMaxRange(old) <= self.document.length)
            self.document = [self.document stringByReplacingCharactersInRange:old withString:@""];
        location = MIN(location, self.document.length);
    }
    self.document = [self.document stringByReplacingCharactersInRange:NSMakeRange(location, 0) withString:plain];
    self.marked = plain;
    self.markedRangeValue = plain.length ? NSMakeRange(location, plain.length) : NSMakeRange(NSNotFound, 0);
    self.selection = NSMakeRange(location + selection.location, 0);
}
- (void)insertText:(id)text replacementRange:(NSRange)range {
    NSString *value = [text isKindOfClass:NSString.class] ? text : @"";
    if (self.markedRangeValue.location != NSNotFound) {
        const NSRange old = self.markedRangeValue;
        if (NSMaxRange(old) <= self.document.length)
            self.document = [self.document stringByReplacingCharactersInRange:old withString:value];
        self.selection = NSMakeRange(old.location + value.length, 0);
    } else {
        NSRange target = range.location == NSNotFound ? self.selection : range;
        if (target.location == NSNotFound || target.location > self.document.length) target = NSMakeRange(self.document.length, 0);
        target.length = MIN(target.length, self.document.length - target.location);
        self.document = [self.document stringByReplacingCharactersInRange:target withString:value];
        self.selection = NSMakeRange(target.location + value.length, 0);
    }
    self.marked = @"";
    self.markedRangeValue = NSMakeRange(NSNotFound, 0);
    [self.commits addObject:value];
}
@end

@interface AiControllerTransport : NSObject <MSIMEAiTranslateTransport>
@property(nonatomic, copy) void (^completion)(NSDictionary<NSString *, NSString *> *, NSString *);
@property(nonatomic) NSUInteger requests;
@property(nonatomic, copy) NSArray<NSString *> *languages;
@property(nonatomic, copy) NSString *text;
@end
@implementation AiControllerTransport
- (void)translateText:(NSString *)text languages:(NSArray<NSString *> *)languages config:(NSDictionary *)config
           completion:(void (^)(NSDictionary<NSString *, NSString *> *, NSString *))completion {
    (void)config;
    ++_requests; _text = [text copy]; _languages = [languages copy]; _completion = [completion copy];
}
- (void)cancel { _completion = nil; }
- (void)finish {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *language in self.languages) values[language] = [@"translated-" stringByAppendingString:language];
    void (^done)(NSDictionary *, NSString *) = self.completion;
    self.completion = nil;
    if (done) done([values copy], nil);
}
@end

@interface AiControllerPanel : NSObject <MSIMEAiTranslatePanel>
@property(nonatomic) NSUInteger shows, hides;
@property(nonatomic) NSInteger selected;
@property(nonatomic, copy) NSDictionary<NSString *, NSString *> *translations;
@property(nonatomic) BOOL pending;
@property(nonatomic, copy) NSString *status;
@end
@implementation AiControllerPanel
- (void)updateLanguages:(NSArray<NSString *> *)languages
           translations:(NSDictionary<NSString *, NSString *> *)translations
                pending:(BOOL)pending
                  error:(BOOL)error
          selectedIndex:(NSInteger)index
                 status:(NSString *)status {
    (void)languages;
    _translations = [translations copy];
    _pending = pending;
    (void)error;
    _selected = index;
    _status = [status copy];
}
- (void)showBelowRect:(NSRect)rect { (void)rect; ++_shows; }
- (void)hide { ++_hides; }
@end

@interface HiddenAiCandidatePanel : MSIMECandidatePanel
@property(nonatomic) BOOL requestedVisible;
@end
@implementation HiddenAiCandidatePanel
- (BOOL)isVisible { return self.requestedVisible; }
- (void)orderFrontRegardless { self.requestedVisible = YES; }
- (void)orderOut:(id)sender { (void)sender; self.requestedVisible = NO; }
@end

@interface AiControllerFixture : MSIMEInputController
@end
@implementation AiControllerFixture
- (void)ensureAppearance {}
@end

static NSEvent *KeyEvent(unsigned short code, NSString *characters, NSEventModifierFlags flags = 0) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0
                        windowNumber:0 context:nil characters:characters charactersIgnoringModifiers:characters
                           isARepeat:NO keyCode:code];
}

static NSDictionary *AiEnabledPreferences(void) {
    return @{@"ai_translate": @{@"enabled": @YES, @"provider": @"deepseek", @"model": @"deepseek-v4-flash",
        @"endpoint": @"https://api.deepseek.com/chat/completions", @"token": @"synthetic-key",
        @"languages": @[@"en", @"fr", @"ru", @"de", @"ja", @"ko"]}};
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSMutableDictionary *options = [@{@"api_version": @1,
            @"preferences": @{@"scheme": @"quanpin", @"default_ime_mode": @"chinese", @"candidate_page_size": @5,
                              @"learning": @NO, @"chinese_punctuation": @YES}} mutableCopy];
        for (NSString *name in @[@"resources", @"user_data", @"cache", @"dictionaries"]) {
            NSString *path = [root stringByAppendingPathComponent:name];
            assert([NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil]);
            options[name] = path;
        }
        sqlite3 *database = nullptr;
        const NSString *schema = @"CREATE TABLE tbl_2_n(key TEXT,jp TEXT,value TEXT,weight INTEGER);"
            "INSERT INTO tbl_2_n VALUES('ni''hao','nh','你好',100);"
            "INSERT INTO tbl_2_n VALUES('ni','ni','你',90);";
        assert(sqlite3_open([[options[@"dictionaries"] stringByAppendingPathComponent:@"msime-pinyin.db"] fileSystemRepresentation], &database) == SQLITE_OK);
        assert(sqlite3_exec(database, schema.UTF8String, nullptr, nullptr, nullptr) == SQLITE_OK);
        assert(sqlite3_close(database) == SQLITE_OK);
        NSError *error = nil;
        MSIMEClientSession *session = [[MSIMEClientSession alloc] initWithOptions:options error:&error];
        assert(session && !error && [session setFocused:YES error:&error] && !error);

        NSString *suite = [@"msime.ai.controller." stringByAppendingString:NSUUID.UUID.UUIDString];
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        MSIMEAppearancePreferences *appearance = [[MSIMEAppearancePreferences alloc] initWithDefaults:defaults];
        appearance.smartPunctuation = NO;
        appearance.pairedPunctuation = NO;
        appearance.fullWidthInput = NO;
        appearance.candidateTranslations = NO;
        appearance.englishMode = NO;

        AiControllerFixture *controller = [AiControllerFixture alloc];
        [controller setValue:appearance forKey:@"appearance"];
        [controller setValue:session forKey:@"session"];
        [controller setValue:[[HiddenAiCandidatePanel alloc] init] forKey:@"panel"];
        [controller setValue:@{@"editing_text": @"", @"candidates": @[], @"focused": @YES} forKey:@"view"];
        AiDraftClient *client = [AiDraftClient new];
        [controller setValue:client forKey:@"activeClient"];

        MSIMEAiTranslateSession *flow = [controller valueForKey:@"aiTranslateSession"];
        AiControllerTransport *transport = [AiControllerTransport new];
        AiControllerPanel *picker = [AiControllerPanel new];
        [flow setValue:transport forKey:@"transport"];
        [flow setValue:picker forKey:@"panel"];
        [flow applyPreferences:AiEnabledPreferences()];

        for (NSArray *stroke in @[ @[@45, @"n"], @[@34, @"i"], @[@4, @"h"], @[@0, @"a"], @[@31, @"o"] ])
            assert([controller handleEvent:KeyEvent([stroke[0] unsignedShortValue], stroke[1]) client:client]);
        assert([[[controller valueForKey:@"view"] objectForKey:@"editing_text"] length] > 0);
        assert(client.commits.count == 0 && [client.document isEqualToString:@"nihao"] && [client.marked isEqualToString:@"nihao"]);

        // Candidate-confirm Enter stages Chinese in the draft without committing to the host.
        assert([controller handleEvent:KeyEvent(36, @"\r") client:client]);
        assert(flow.hasDraft && [flow.draftText isEqualToString:@"你好"]);
        assert(client.commits.count == 0 && [client.document isEqualToString:@"你好"] && [client.marked isEqualToString:@"你好"]);

        // Punctuation and Backspace edit the staged draft in place without committing it.
        assert([controller handleEvent:KeyEvent(43, @",") client:client]);
        assert([flow.draftText isEqualToString:@"你好，"]);
        assert(client.commits.count == 0 && [client.document isEqualToString:@"你好，"] && [client.marked isEqualToString:@"你好，"]);
        assert([controller handleEvent:KeyEvent(51, @"\b") client:client]);
        assert([flow.draftText isEqualToString:@"你好"]);
        assert(client.commits.count == 0 && [client.document isEqualToString:@"你好"] && [client.marked isEqualToString:@"你好"]);

        // Next bare Enter opens the language picker and requests every enabled language.
        assert([controller handleEvent:KeyEvent(36, @"\r") client:client]);
        assert(flow.state == MSIMEAiTranslateStatePicker && transport.requests == 1 && picker.shows == 1);
        assert([transport.languages isEqualToArray:(@[@"en", @"fr", @"ru", @"de", @"ja", @"ko"])]);
        assert(picker.pending && picker.translations.count == 0);

        [transport finish];
        assert(!picker.pending && [picker.translations[@"en"] isEqualToString:@"translated-en"] &&
               [picker.translations[@"fr"] isEqualToString:@"translated-fr"]);
        assert([controller handleEvent:KeyEvent(125, @"") client:client]); // Down -> French
        assert([controller handleEvent:KeyEvent(36, @"\r") client:client]);
        assert(client.commits.count == 1 && [client.commits.lastObject isEqualToString:@"translated-fr"]);
        assert([client.document isEqualToString:@"translated-fr"] && client.marked.length == 0);
        assert(flow.state == MSIMEAiTranslateStateIdle);

        // Enter after translation returns to the host (game/chat send key is not swallowed).
        assert(![controller handleEvent:KeyEvent(36, @"\r") client:client]);

        // A stale result after deactivation must not write into the old or a new window.
        for (NSArray *stroke in @[ @[@45, @"n"], @[@34, @"i"], @[@4, @"h"], @[@0, @"a"], @[@31, @"o"] ])
            assert([controller handleEvent:KeyEvent([stroke[0] unsignedShortValue], stroke[1]) client:client]);
        assert([controller handleEvent:KeyEvent(36, @"\r") client:client]);
        assert(flow.hasDraft && [client.commits.lastObject isEqualToString:@"translated-fr"]);
        [controller commitComposition:client];
        [transport finish];
        assert(flow.state == MSIMEAiTranslateStateIdle && client.commits.count == 1);

        [session closeWithError:nil];
        [NSFileManager.defaultManager removeItemAtPath:root error:nil];
        puts("AiTranslateControllerTest passed");
    }
    return 0;
}
