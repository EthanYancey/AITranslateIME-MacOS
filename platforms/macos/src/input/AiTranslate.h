#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@protocol MSIMEAiTranslateTransport <NSObject>
- (void)translateText:(NSString *)text
            languages:(NSArray<NSString *> *)languages
               config:(NSDictionary *)config
           completion:(void (^)(NSDictionary<NSString *, NSString *> *_Nullable translations, NSString *_Nullable errorMessage))completion;
- (void)cancel;
@end

@protocol MSIMEAiTranslatePanel <NSObject>
- (void)updateLanguages:(NSArray<NSString *> *)languages
           translations:(nullable NSDictionary<NSString *, NSString *> *)translations
                pending:(BOOL)pending
                  error:(BOOL)error
          selectedIndex:(NSInteger)index
                 status:(NSString *)status;
- (void)showBelowRect:(NSRect)rect;
- (void)hide;
@end

/// OpenAI 兼容的一次多语种请求；描述器由 Rust Host API 构造并带凭据。
@interface MSIMEAiTranslateCloudTransport : NSObject <MSIMEAiTranslateTransport>
@end

/// 贴近光标的目标语言下拉。非激活面板，不抢宿主键盘焦点。
@interface MSIMEAiTranslateLanguagePanel : NSPanel <MSIMEAiTranslatePanel>
- (instancetype)initWithRowHandler:(void (^)(NSInteger index))rowHandler;
@end

typedef NS_ENUM(NSInteger, MSIMEAiTranslateState) {
    MSIMEAiTranslateStateIdle = 0,
    MSIMEAiTranslateStateDraft = 1,
    MSIMEAiTranslateStatePicker = 2,
    MSIMEAiTranslateStateApplying = 3,
};

/// AITranslateIME 的草稿、语种下拉、异步译文与失效校验。只在主线程使用。
@interface MSIMEAiTranslateSession : NSObject
@property(nonatomic, readonly) BOOL enabled;
@property(nonatomic, readonly) BOOL hasDraft;
@property(nonatomic, readonly, copy) NSString *draftText;
@property(nonatomic, readonly) MSIMEAiTranslateState state;
@property(nonatomic, readonly, copy) NSArray<NSString *> *languages;
@property(nonatomic, copy) BOOL (^performCommit)(id client, NSString *translation);
@property(nonatomic, copy) void (^markedTextWritten)(id client);
@property(nonatomic, copy) void (^markedTextCleared)(id client);
- (instancetype)initWithTransport:(id<MSIMEAiTranslateTransport>)transport
                             panel:(nullable id<MSIMEAiTranslatePanel>)panel;
- (void)applyPreferences:(NSDictionary *)preferences;
- (void)selectLanguageAtIndex:(NSInteger)index;
/// 返回 YES 表示原文已被草稿接管，不写宿主；NO 表示调用方按原路径提交。
- (BOOL)stageCommit:(NSString *)text forClient:(id)client;
/// 处理当前按键；返回 YES 表示已消费，不走普通输入路径。
- (BOOL)handleKeyDown:(NSEvent *)event client:(id)client engineIdle:(BOOL)engineIdle anchor:(NSRect)anchor;
/// 普通路径未消费字符时，把它追加到同一草稿；返回 NO 表示草稿已失效或被拒绝。
- (BOOL)appendDirectText:(NSString *)text forClient:(id)client;
/// 焦点、客户端或取消动作使未确认草稿作废；clearMarked 只在本输入法仍持有该客户端时清理预编辑。
- (void)cancelDraftForClient:(id _Nullable)client clearMarked:(BOOL)clearMarked;
@end

NS_ASSUME_NONNULL_END
