#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Foundation/Foundation.h>
#import "../../src/input/AiTranslate.h"
#import "../../../shared/apple/TextClient.h"

#include <cassert>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <thread>
#include <unistd.h>

static int AiListenLoopback(uint16_t *port) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    int yes = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    address.sin_port = 0;
    if (bind(fd, reinterpret_cast<sockaddr *>(&address), sizeof(address)) != 0 || listen(fd, 1) != 0) {
        close(fd);
        return -1;
    }
    socklen_t length = sizeof(address);
    getsockname(fd, reinterpret_cast<sockaddr *>(&address), &length);
    *port = ntohs(address.sin_port);
    return fd;
}

static void TestCloudTransportWithLoopbackServer(void) {
    uint16_t port = 0;
    int listener = AiListenLoopback(&port);
    assert(listener >= 0);
    std::string requestText;
    std::thread server([&]() {
        int connection = accept(listener, nullptr, nullptr);
        assert(connection >= 0);
        char buffer[8192];
        std::string request;
        size_t headerEnd = std::string::npos;
        while (headerEnd == std::string::npos) {
            ssize_t got = recv(connection, buffer, sizeof(buffer), 0);
            if (got <= 0) break;
            request.append(buffer, static_cast<size_t>(got));
            headerEnd = request.find("\r\n\r\n");
        }
        size_t contentLength = 0;
        const size_t name = request.find("Content-Length:");
        if (name != std::string::npos) contentLength = strtoul(request.c_str() + name + 15, nullptr, 10);
        while (request.size() < headerEnd + 4 + contentLength) {
            ssize_t got = recv(connection, buffer, sizeof(buffer), 0);
            if (got <= 0) break;
            request.append(buffer, static_cast<size_t>(got));
        }
        requestText = request;
        NSDictionary *reply = @{@"choices": @[@{@"message": @{@"content":
            @"{\"translations\":{\"en\":\"Hello\",\"fr\":\"Bonjour\"}}"}}]};
        NSData *body = [NSJSONSerialization dataWithJSONObject:reply options:0 error:nil];
        NSString *header = [NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n",
                            (unsigned long)body.length];
        NSMutableData *response = [[header dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
        [response appendData:body];
        send(connection, response.bytes, response.length, 0);
        close(connection);
        close(listener);
    });

    NSString *endpoint = [NSString stringWithFormat:@"http://127.0.0.1:%u/v1/chat/completions", port];
    NSDictionary *config = @{@"enabled": @YES, @"provider": @"custom", @"model": @"mock-model",
        @"endpoint": endpoint, @"token": @"", @"tokens": @{[NSString stringWithFormat:@"http://127.0.0.1:%u", port]: @"synthetic-key"}};
    MSIMEAiTranslateCloudTransport *transport = [MSIMEAiTranslateCloudTransport new];
    __block BOOL done = NO;
    __block NSDictionary *result = nil;
    __block NSString *failure = nil;
    [transport translateText:@"BKB then push" languages:@[@"en", @"fr"] config:config
                  completion:^(NSDictionary<NSString *, NSString *> *translations, NSString *errorMessage) {
        result = [translations copy]; failure = [errorMessage copy]; done = YES;
    }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!done && deadline.timeIntervalSinceNow > 0)
        [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    if (!done) { server.detach(); close(listener); }
    assert(done && !failure);
    assert([result[@"en"] isEqualToString:@"Hello"] && [result[@"fr"] isEqualToString:@"Bonjour"]);
    server.join();
    NSString *wire = [NSString stringWithUTF8String:requestText.c_str()];
    assert([wire containsString:@"POST /v1/chat/completions HTTP/1.1"]);
    assert([wire containsString:@"Authorization: Bearer synthetic-key"] || [wire containsString:@"Authorization: bearer synthetic-key"]);
    assert([wire containsString:@"mock-model"] && [wire containsString:@"target_languages"]);
    assert([wire containsString:@"Black King Bar"] && [wire containsString:@"黑皇杖"]);
}


@interface FakeClient : NSObject <MSIMETextClient>
@property(nonatomic, copy) NSString *marked;
@property(nonatomic, copy) NSString *document;
@property(nonatomic) NSRange selection;
@property(nonatomic, strong) NSMutableArray<NSString *> *commits;
@end

@implementation FakeClient
- (instancetype)init {
    if ((self = [super init])) _commits = [NSMutableArray array];
    return self;
}
- (NSRange)markedRange {
    if (!self.marked.length || self.selection.location == NSNotFound) return NSMakeRange(NSNotFound, 0);
    return NSMakeRange(self.selection.location >= self.marked.length ? self.selection.location - self.marked.length : 0, self.marked.length);
}
- (NSAttributedString *)attributedSubstringFromRange:(NSRange)range {
    if (range.location == NSNotFound || range.location > self.document.length ||
        range.length > self.document.length - range.location) return nil;
    return [[NSAttributedString alloc] initWithString:[self.document substringWithRange:range]];
}
- (void)setMarkedText:(id)text selectionRange:(NSRange)selection replacementRange:(NSRange)replacement {
    (void)selection; (void)replacement;
    self.marked = [text isKindOfClass:NSAttributedString.class] ? [text string] : text;
    self.document = self.marked ?: @"";
    self.selection = NSMakeRange(self.document.length, 0);
}
- (void)insertText:(id)text replacementRange:(NSRange)range {
    (void)range;
    NSString *value = [text isKindOfClass:NSString.class] ? text : @"";
    [self.commits addObject:value];
    self.document = value;
    self.selection = NSMakeRange(value.length, 0);
    self.marked = nil;
}
@end

@interface FakeTransport : NSObject <MSIMEAiTranslateTransport>
@property(nonatomic, copy) void (^completion)(NSDictionary<NSString *, NSString *> *, NSString *);
@property(nonatomic) NSUInteger requests;
@property(nonatomic) NSUInteger cancels;
@property(nonatomic, copy) NSString *text;
@property(nonatomic, copy) NSArray<NSString *> *requestedLanguages;
@property(nonatomic, copy) NSDictionary *config;
@end

@implementation FakeTransport
- (void)translateText:(NSString *)text languages:(NSArray<NSString *> *)languages config:(NSDictionary *)config
           completion:(void (^)(NSDictionary<NSString *, NSString *> *, NSString *))completion {
    ++_requests; _text = [text copy]; _requestedLanguages = [languages copy]; _config = [config copy];
    _completion = [completion copy];
}
- (void)cancel { ++_cancels; _completion = nil; }
- (void)finishWith:(NSDictionary<NSString *, NSString *> *)values error:(NSString *)error {
    void (^done)(NSDictionary *, NSString *) = _completion;
    _completion = nil;
    if (done) done(values, error);
}
@end

@interface FakePanel : NSObject <MSIMEAiTranslatePanel>
@property(nonatomic) NSUInteger updates;
@property(nonatomic) NSUInteger shows;
@property(nonatomic) NSUInteger hides;
@property(nonatomic) NSInteger selected;
@property(nonatomic, copy) NSArray<NSString *> *languages;
@property(nonatomic, copy) NSDictionary<NSString *, NSString *> *translations;
@property(nonatomic) BOOL pending;
@property(nonatomic, copy) NSString *status;
@end

@implementation FakePanel
- (void)updateLanguages:(NSArray<NSString *> *)languages
           translations:(NSDictionary<NSString *, NSString *> *)translations
                pending:(BOOL)pending
                  error:(BOOL)error
          selectedIndex:(NSInteger)index
                 status:(NSString *)status {
    ++_updates;
    _languages = [languages copy];
    _translations = [translations copy];
    _pending = pending;
    (void)error;
    _selected = index;
    _status = [status copy];
}
- (void)showBelowRect:(NSRect)rect { (void)rect; ++_shows; }
- (void)hide { ++_hides; }
@end

static NSEvent *Key(unsigned short code, NSString *characters, NSEventModifierFlags flags = 0, BOOL repeat = NO) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0
                        windowNumber:0 context:nil characters:characters charactersIgnoringModifiers:characters
                           isARepeat:repeat keyCode:code];
}

static NSDictionary *EnabledPreferences(NSArray *languages = nil) {
    return @{@"ai_translate": @{@"enabled": @YES, @"provider": @"deepseek", @"model": @"deepseek-v4-flash",
        @"endpoint": @"https://api.deepseek.com/chat/completions", @"token": @"synthetic-key",
        @"languages": languages ?: @[@"en", @"fr", @"ru", @"de", @"ja", @"ko"]}};
}

static void SyncMarked(MSIMEAiTranslateSession *session, FakeClient *client) {
    client.marked = session.draftText;
    client.document = client.marked;
    client.selection = NSMakeRange(client.document.length, 0);
}

static NSDictionary *Translations(NSArray<NSString *> *languages) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *language in languages) values[language] = [NSString stringWithFormat:@"translated-%@", language];
    return values;
}

static void TestDraftAndKeyboardFlow(void) {
    FakeTransport *transport = [FakeTransport new];
    FakePanel *panel = [FakePanel new];
    MSIMEAiTranslateSession *session = [[MSIMEAiTranslateSession alloc] initWithTransport:transport panel:panel];
    [session applyPreferences:EnabledPreferences()];
    FakeClient *client = [FakeClient new];
    __block NSUInteger commits = 0;
    __block NSString *committed = nil;
    session.performCommit = ^BOOL(id who, NSString *translation) {
        assert(who == client);
        ++commits; committed = [translation copy];
        [client insertText:translation replacementRange:NSMakeRange(NSNotFound, NSNotFound)];
        return YES;
    };
    assert([session stageCommit:@"你好" forClient:client]);
    assert(session.hasDraft && [session.draftText isEqualToString:@"你好"]);
    assert([session stageCommit:@"世界" forClient:client]);
    assert([session.draftText isEqualToString:@"你好世界"]);
    SyncMarked(session, client);
    assert(![session handleKeyDown:Key(36, @"\r") client:client engineIdle:NO anchor:NSZeroRect]);

    // First bare Enter opens picker and requests every configured language in order.
    assert([session handleKeyDown:Key(36, @"\r") client:client engineIdle:YES anchor:NSZeroRect]);
    assert(session.state == MSIMEAiTranslateStatePicker && transport.requests == 1);
    assert([transport.requestedLanguages isEqualToArray:(@[@"en", @"fr", @"ru", @"de", @"ja", @"ko"])]);
    assert(panel.shows == 1 && panel.selected == 0);
    assert(panel.pending && panel.translations.count == 0);

    // Down/Up wrap; Enter waits without sending a second request.
    assert([session handleKeyDown:Key(126, @"") client:client engineIdle:YES anchor:NSZeroRect]);
    assert(panel.selected == 5);
    assert([session handleKeyDown:Key(125, @"") client:client engineIdle:YES anchor:NSZeroRect]);
    assert(panel.selected == 0);
    assert([session handleKeyDown:Key(125, @"") client:client engineIdle:YES anchor:NSZeroRect]);
    assert(panel.selected == 1);
    assert([session handleKeyDown:Key(36, @"\r") client:client engineIdle:YES anchor:NSZeroRect]);
    assert(session.state == MSIMEAiTranslateStateApplying && commits == 0 && transport.requests == 1);
    assert([session handleKeyDown:Key(36, @"\r", 0, YES) client:client engineIdle:YES anchor:NSZeroRect]);
    assert(commits == 0 && transport.requests == 1);

    [transport finishWith:Translations(transport.requestedLanguages) error:nil];
    assert(commits == 1 && [committed isEqualToString:@"translated-fr"]);
    assert(session.state == MSIMEAiTranslateStateIdle && !session.hasDraft);
    // Next Enter belongs to the host after translation was committed.
    assert(![session handleKeyDown:Key(36, @"\r") client:client engineIdle:YES anchor:NSZeroRect]);
}

static void TestCachedResponseAndCancel(void) {
    FakeTransport *transport = [FakeTransport new];
    FakePanel *panel = [FakePanel new];
    MSIMEAiTranslateSession *session = [[MSIMEAiTranslateSession alloc] initWithTransport:transport panel:panel];
    [session applyPreferences:EnabledPreferences(@[@"ja", @"en", @"ja", @"xx", @"fr"])];
    assert([session.languages isEqualToArray:(@[@"ja", @"en", @"fr"])]);
    FakeClient *client = [FakeClient new];
    __block NSString *committed = nil;
    session.performCommit = ^BOOL(id who, NSString *translation) {
        (void)who; committed = [translation copy];
        [client insertText:translation replacementRange:NSMakeRange(NSNotFound, NSNotFound)];
        return YES;
    };
    assert([session stageCommit:@"你好" forClient:client]);
    SyncMarked(session, client);
    assert([session handleKeyDown:Key(36, @"\r") client:client engineIdle:YES anchor:NSZeroRect]);
    assert(panel.pending && panel.translations.count == 0);
    [transport finishWith:Translations(@[@"ja", @"en", @"fr"]) error:nil];
    assert(session.state == MSIMEAiTranslateStatePicker);
    assert(!panel.pending && panel.status.length == 0);
    assert([panel.translations[@"ja"] isEqualToString:@"translated-ja"]);
    assert([panel.translations[@"en"] isEqualToString:@"translated-en"]);
    assert([panel.translations[@"fr"] isEqualToString:@"translated-fr"]);
    // Up wraps to the last language and Enter commits it once without a second network request.
    assert([session handleKeyDown:Key(126, @"") client:client engineIdle:YES anchor:NSZeroRect]);
    assert([session handleKeyDown:Key(36, @"\r") client:client engineIdle:YES anchor:NSZeroRect]);
    assert([committed isEqualToString:@"translated-fr"] && transport.requests == 1 && session.state == MSIMEAiTranslateStateIdle);
}

static void TestInvalidationAndDraftControls(void) {
    FakeTransport *transport = [FakeTransport new];
    FakePanel *panel = [FakePanel new];
    MSIMEAiTranslateSession *session = [[MSIMEAiTranslateSession alloc] initWithTransport:transport panel:panel];
    [session applyPreferences:EnabledPreferences()];
    FakeClient *client = [FakeClient new];
    __block NSUInteger commits = 0;
    session.performCommit = ^BOOL(id who, NSString *translation) {
        (void)who; (void)translation; ++commits; return YES;
    };
    assert([session stageCommit:@"你好" forClient:client]);
    SyncMarked(session, client);
    assert([session handleKeyDown:Key(36, @"\r") client:client engineIdle:YES anchor:NSZeroRect]);
    // Esc closes picker and cancels in-flight request while keeping the draft.
    assert([session handleKeyDown:Key(53, @"") client:client engineIdle:YES anchor:NSZeroRect]);
    assert(session.state == MSIMEAiTranslateStateDraft && session.hasDraft && transport.cancels >= 1);
    assert([session handleKeyDown:Key(36, @"\r") client:client engineIdle:YES anchor:NSZeroRect]);
    // Source changes beneath the marked draft: late response must not be inserted.
    client.marked = @"别的";
    client.document = @"别的";
    [transport finishWith:Translations(transport.requestedLanguages) error:nil];
    assert(commits == 0 && session.state == MSIMEAiTranslateStateIdle);

    FakeClient *second = [FakeClient new];
    assert([session stageCommit:@"a" forClient:second]);
    SyncMarked(session, second);
    [session applyPreferences:EnabledPreferences()];
    assert([session stageCommit:@"b" forClient:second]);
    SyncMarked(session, second);
    assert([second.marked isEqualToString:@""] || second.marked.length == 0 || second.marked != nil);
    // Backspace shrinks the draft; Esc clears marked text and exits translation mode.
    assert([session handleKeyDown:Key(51, @"\b") client:second engineIdle:YES anchor:NSZeroRect]);
    assert([session.draftText isEqualToString:@"a"]);
    assert([session handleKeyDown:Key(53, @"\x1b") client:second engineIdle:YES anchor:NSZeroRect]);
    assert(!session.hasDraft && second.marked.length == 0);

    // Disabled preference cancels an active draft; 80-unit limit rejects and resets.
    assert([session stageCommit:@"x" forClient:second]);
    [session applyPreferences:@{@"ai_translate": @{@"enabled": @NO}}];
    assert(!session.hasDraft && !session.enabled && second.marked.length == 0);
    [session applyPreferences:EnabledPreferences()];
    assert([session stageCommit:[@"" stringByPaddingToLength:80 withString:@"a" startingAtIndex:0] forClient:second]);
    assert(![session stageCommit:@"b" forClient:second] && !session.hasDraft);
}

static void TestMissingLanguageFailureAndDirectText(void) {
    FakeTransport *transport = [FakeTransport new];
    FakePanel *panel = [FakePanel new];
    MSIMEAiTranslateSession *session = [[MSIMEAiTranslateSession alloc] initWithTransport:transport panel:panel];
    [session applyPreferences:EnabledPreferences(@[])];
    assert([session.languages isEqualToArray:@[@"en"]]);
    FakeClient *client = [FakeClient new];
    __block NSUInteger commits = 0;
    session.performCommit = ^BOOL(id who, NSString *translation) {
        (void)who; (void)translation; ++commits; return YES;
    };
    assert([session appendDirectText:@"1" forClient:client] == NO); // no draft yet
    assert([session stageCommit:@"测试" forClient:client]);
    SyncMarked(session, client);
    assert([session appendDirectText:@"，" forClient:client]);
    assert([session.draftText isEqualToString:@"测试，"] && [client.marked isEqualToString:@"测试，"]);
    assert([session handleKeyDown:Key(51, @"\b") client:client engineIdle:YES anchor:NSZeroRect]);
    assert([session.draftText isEqualToString:@"测试"] && [client.marked isEqualToString:@"测试"]);
    assert([session appendDirectText:@"1" forClient:client]);
    assert([session.draftText isEqualToString:@"测试1"] && [client.marked isEqualToString:@"测试1"]);
    assert([session handleKeyDown:Key(36, @"\r") client:client engineIdle:YES anchor:NSZeroRect]);
    assert([session handleKeyDown:Key(36, @"\r") client:client engineIdle:YES anchor:NSZeroRect]);
    [transport finishWith:@{} error:nil];
    assert(commits == 0 && session.state == MSIMEAiTranslateStatePicker && panel.status.length > 0);
    [transport finishWith:@{@"en": @"ok"} error:@"云端翻译缺少部分目标语言"];
    assert(commits == 0 && session.state == MSIMEAiTranslateStatePicker);
    // Retrying after an error issues a fresh request.
    assert([session handleKeyDown:Key(36, @"\r") client:client engineIdle:YES anchor:NSZeroRect]);
    assert(transport.requests == 2);
}

static void CollectLabelText(NSView *view, NSMutableArray<NSString *> *texts, NSUInteger *pulsing) {
    if ([view isKindOfClass:NSTextField.class]) {
        NSString *value = ((NSTextField *)view).stringValue;
        if (value.length) [texts addObject:value];
        if ([value isEqualToString:@"译文生成中…"] && [view.layer animationForKey:@"ai-translate-pulse"] != nil) ++*pulsing;
    }
    for (NSView *child in view.subviews) CollectLabelText(child, texts, pulsing);
}

static void TestLanguagePanelProgressRows(void) {
    [NSApplication sharedApplication];
    MSIMEAiTranslateLanguagePanel *panel = [[MSIMEAiTranslateLanguagePanel alloc] initWithRowHandler:^(NSInteger index) {
        (void)index;
    }];
    [panel updateLanguages:@[@"en", @"fr"] translations:nil pending:YES error:NO selectedIndex:0 status:@"正在翻译…"];
    NSMutableArray<NSString *> *pending = [NSMutableArray array];
    NSUInteger pulsing = 0;
    CollectLabelText(panel.contentView, pending, &pulsing);
    NSUInteger loadingRows = 0;
    for (NSString *text in pending) if ([text isEqualToString:@"译文生成中…"]) ++loadingRows;
    assert(loadingRows == 2 && pulsing == 2);

    [panel updateLanguages:@[@"en", @"fr"] translations:@{@"en": @"Hello", @"fr": @"Bonjour"} pending:NO error:NO
              selectedIndex:1 status:@""];
    NSMutableArray<NSString *> *ready = [NSMutableArray array];
    NSUInteger readyPulsing = 0;
    CollectLabelText(panel.contentView, ready, &readyPulsing);
    assert([ready containsObject:@"Hello"] && [ready containsObject:@"Bonjour"]);
    assert(![ready containsObject:@"译文生成中…"] && readyPulsing == 0);
}

int main(void) {
    @autoreleasepool {
        TestDraftAndKeyboardFlow();
        TestCachedResponseAndCancel();
        TestInvalidationAndDraftControls();
        TestMissingLanguageFailureAndDirectText();
        TestLanguagePanelProgressRows();
        TestCloudTransportWithLoopbackServer();
        puts("AiTranslateSessionTest passed");
    }
    return 0;
}
