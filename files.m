#import "files.h"
#import <QuartzCore/QuartzCore.h>
#include <fcntl.h>
#include <unistd.h>

#define MB (1024 * 1024)
/* 64MB を書いて読み直し、速度と内容の一致を調べる */
static NSString *storageTest(void) {
    NSString *p = [NSTemporaryDirectory() stringByAppendingPathComponent:@"speed.bin"];
    uint32_t *buf = malloc(MB), *back = malloc(MB);
    NSString *result = @"書き込みに失敗しました";
    int fd = open([p fileSystemRepresentation], O_CREAT | O_TRUNC | O_RDWR, 0600);
    if (fd >= 0 && buf && back) {
        fcntl(fd, F_NOCACHE, 1);
        double wt = 0, rt = 0; int ok = 1, bad = 0;
        for (int i = 0; i < 64 && ok; i++) {
            for (int j = 0; j < MB / 4; j++) buf[j] = (i * MB + j) * 2654435761u;
            double t = CACurrentMediaTime();
            ok = write(fd, buf, MB) == MB;
            wt += CACurrentMediaTime() - t;
        }
        double t = CACurrentMediaTime(); fsync(fd); wt += CACurrentMediaTime() - t;
        lseek(fd, 0, SEEK_SET);
        for (int i = 0; i < 64 && ok; i++) {
            t = CACurrentMediaTime();
            ok = read(fd, back, MB) == MB;
            rt += CACurrentMediaTime() - t;
            for (int j = 0; j < MB / 4; j++) if (back[j] != (i * MB + j) * 2654435761u) bad++;
        }
        if (ok) result = [NSString stringWithFormat:@"書き込み %.1f MB/s\n読み込み %.1f MB/s\nデータ不一致 %d", 64 / wt, 64 / rt, bad];
    }
    if (fd >= 0) close(fd);
    unlink([p fileSystemRepresentation]);
    free(buf); free(back);
    return result;
}

@implementation StorageVC
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"容量・速度";
    if ([self respondsToSelector:NSSelectorFromString(@"edgesForExtendedLayout")])
        [self setValue:[NSNumber numberWithInt:0] forKey:@"edgesForExtendedLayout"];
    self.view.backgroundColor = [UIColor whiteColor];
    CGFloat w = self.view.bounds.size.width;
    label = [[UILabel alloc] initWithFrame:CGRectMake(10, 10, w - 20, 220)];
    label.numberOfLines = 0; label.textAlignment = NSTextAlignmentCenter;
    label.backgroundColor = [UIColor clearColor]; label.textColor = [UIColor blackColor];
    bar = [[UIProgressView alloc] initWithFrame:CGRectMake(20, 240, w - 40, 10)];
    btn = [[UIButton buttonWithType:UIButtonTypeRoundedRect] retain];
    btn.frame = CGRectMake(20, 270, w - 40, 50);
    [btn setTitle:@"速度と書き込みチェック (64MB)" forState:UIControlStateNormal];
    [btn addTarget:self action:@selector(run) forControlEvents:UIControlEventTouchUpInside];
    for (UIView *v in [NSArray arrayWithObjects:label, bar, btn, nil]) {
        v.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [self.view addSubview:v];
    }
    [self show:@""];
}
- (void)show:(NSString *)extra {
    NSDictionary *a = [[NSFileManager defaultManager] attributesOfFileSystemForPath:NSHomeDirectory() error:NULL];
    double all = [[a objectForKey:NSFileSystemSize] doubleValue], fr = [[a objectForKey:NSFileSystemFreeSize] doubleValue];
    bar.progress = all > 0 ? (all - fr) / all : 0;
    label.text = [NSString stringWithFormat:@"全体 %.2f GB\n使用 %.2f GB (%.0f%%)\n空き %.2f GB\n\n%@",
        all / 1e9, (all - fr) / 1e9, bar.progress * 100, fr / 1e9, extra];
}
- (void)run {
    NSDictionary *a = [[NSFileManager defaultManager] attributesOfFileSystemForPath:NSHomeDirectory() error:NULL];
    if ([[a objectForKey:NSFileSystemFreeSize] doubleValue] < 200 * MB) { [self show:@"空き容量が足りません"]; return; }
    btn.enabled = NO;
    [self show:@"計測中…"];
    [self performSelectorInBackground:@selector(work) withObject:nil];
}
- (void)work {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [self performSelectorOnMainThread:@selector(done:) withObject:storageTest() waitUntilDone:NO];
    [pool release];
}
- (void)done:(NSString *)r { [self show:r]; btn.enabled = YES; }
- (void)dealloc { [label release]; [bar release]; [btn release]; [super dealloc]; }
@end

/* テキスト表示と編集 */
@interface ViewerVC : UIViewController { NSString *path; UITextView *tv; BOOL editable; }
@end
@implementation ViewerVC
- (id)initWithPath:(NSString *)p writable:(BOOL)w {
    if ((self = [super init])) { path = [p copy]; editable = w; self.title = [p lastPathComponent]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    tv = [[UITextView alloc] initWithFrame:self.view.bounds];
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:tv];
    NSFileHandle *h = [NSFileHandle fileHandleForReadingAtPath:path];
    NSData *d = [h readDataOfLength:65536];
    BOOL whole = [h seekToEndOfFile] <= 65536;
    NSString *s = nil;
    if ([path hasSuffix:@".plist"]) { s = [[NSDictionary dictionaryWithContentsOfFile:path] description]; if (s) editable = NO; }
    if (!s) s = [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] autorelease];
    if (!s) {
        NSMutableString *hex = [NSMutableString string];
        const unsigned char *b = [d bytes];
        for (NSUInteger i = 0; i < [d length] && i < 4096; i++) [hex appendFormat:@"%02X%@", b[i], i % 8 == 7 ? @"\n" : @" "];
        s = hex; editable = NO;
    }
    if (!h) { s = @"開けません"; editable = NO; }
    if (!whole) editable = NO;
    tv.text = s;
    tv.editable = editable;
    if (editable) self.navigationItem.rightBarButtonItem = [[[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemSave target:self action:@selector(save)] autorelease];
}
- (void)save {
    BOOL ok = [tv.text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [tv resignFirstResponder];
    self.title = ok ? @"保存しました" : @"保存に失敗";
}
- (void)dealloc { [path release]; [tv release]; [super dealloc]; }
@end

@implementation FileVC
- (id)initWithPath:(NSString *)p writable:(BOOL)w {
    if ((self = [super initWithStyle:UITableViewStylePlain])) { path = [p copy]; writable = w; self.title = [p lastPathComponent]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    if (writable) self.navigationItem.rightBarButtonItem = [[[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(add)] autorelease];
}
- (void)reload {
    NSError *e = nil;
    NSArray *a = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:&e];
    [list release];
    list = [[a sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)] mutableCopy];
    self.navigationItem.prompt = e ? @"権限がなく開けません" : nil;
    [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self reload]; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return [list count]; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"f"];
    if (!c) c = [[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"f"] autorelease];
    NSString *n = [list objectAtIndex:p.row], *full = [path stringByAppendingPathComponent:n];
    BOOL dir = NO;
    [[NSFileManager defaultManager] fileExistsAtPath:full isDirectory:&dir];
    NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:full error:NULL];
    c.textLabel.text = n;
    c.detailTextLabel.text = dir ? @"フォルダ" : [NSString stringWithFormat:@"%llu バイト", [a fileSize]];
    c.accessoryType = dir ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    NSString *full = [path stringByAppendingPathComponent:[list objectAtIndex:p.row]];
    BOOL dir = NO;
    [[NSFileManager defaultManager] fileExistsAtPath:full isDirectory:&dir];
    NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:full error:NULL];
    /* デバイスファイルなどは開くと固まるので除く */
    NSString *type = [[[NSFileManager defaultManager] attributesOfItemAtPath:[full stringByResolvingSymlinksInPath] error:NULL] fileType];
    if (!dir && a && ![type isEqualToString:NSFileTypeRegular]) return;
    id v = dir ? (id)[[FileVC alloc] initWithPath:full writable:writable] : (id)[[ViewerVC alloc] initWithPath:full writable:writable];
    [self.navigationController pushViewController:v animated:YES];
    [v release];
}
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p { return writable; }
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)s forRowAtIndexPath:(NSIndexPath *)p {
    if (!writable) return;
    [[NSFileManager defaultManager] removeItemAtPath:[path stringByAppendingPathComponent:[list objectAtIndex:p.row]] error:NULL];
    [self reload];
}
- (void)add {
    if (![UIAlertView instancesRespondToSelector:NSSelectorFromString(@"setAlertViewStyle:")]) {
        /* iOS 4 以前は入力欄が無いので自動で名前を付ける */
        NSString *n = [NSString stringWithFormat:@"new%u.txt", (unsigned)CACurrentMediaTime()];
        [[NSFileManager defaultManager] createFileAtPath:[path stringByAppendingPathComponent:n] contents:[NSData data] attributes:nil];
        [self reload];
        return;
    }
    UIAlertView *a = [[[UIAlertView alloc] initWithTitle:@"新規作成" message:nil delegate:self
        cancelButtonTitle:@"キャンセル" otherButtonTitles:@"ファイル", @"フォルダ", nil] autorelease];
    a.alertViewStyle = UIAlertViewStylePlainTextInput;
    [a show];
}
- (void)alertView:(UIAlertView *)a clickedButtonAtIndex:(NSInteger)i {
    NSString *n = [a textFieldAtIndex:0].text;
    if (i == a.cancelButtonIndex || ![n length] || [n rangeOfString:@"/"].length || [n hasPrefix:@"."]) return;
    NSString *full = [path stringByAppendingPathComponent:n];
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:full]) return;
    if (i == 1) [fm createFileAtPath:full contents:[NSData data] attributes:nil];
    else [fm createDirectoryAtPath:full withIntermediateDirectories:NO attributes:nil error:NULL];
    [self reload];
}
- (void)dealloc { [path release]; [list release]; [super dealloc]; }
@end
