#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreMotion/CoreMotion.h>
#include <sys/sysctl.h>
#include <math.h>
#import "files.h"
#import <CoreLocation/CoreLocation.h>
#import <QuartzCore/QuartzCore.h>
#include <ifaddrs.h>
#include <arpa/inet.h>

static int osVer(void) { return [[[UIDevice currentDevice] systemVersion] intValue]; }
static void alert(NSString *m) {
    [[[[UIAlertView alloc] initWithTitle:m message:nil delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil] autorelease] show];
}
static void audioMode(NSString *c) {
    [[AVAudioSession sharedInstance] setCategory:c error:NULL];
    [[AVAudioSession sharedInstance] setActive:YES error:NULL];
}
/* 1秒の正弦波 WAV */
static NSData *wav(int f, int pan) {
    int rate = 44100, bytes = rate * 4;
    NSMutableData *d = [NSMutableData dataWithLength:44 + bytes];
    unsigned char *h = [d mutableBytes];
    uint32_t v[] = {36u + bytes, 16, 0x00020001, (uint32_t)rate, (uint32_t)bytes, 0x00100004, (uint32_t)bytes};
    memcpy(h, "RIFF", 4); memcpy(h + 4, &v[0], 4); memcpy(h + 8, "WAVEfmt ", 8);
    memcpy(h + 16, &v[1], 20); memcpy(h + 36, "data", 4); memcpy(h + 40, &v[6], 4);
    int16_t *pcm = (int16_t *)(h + 44);
    for (int i = 0; i < rate; i++) {
        int16_t x = (int16_t)(12000 * sin(2 * M_PI * f * i / rate));
        pcm[i * 2] = pan <= 0 ? x : 0;
        pcm[i * 2 + 1] = pan >= 0 ? x : 0;
    }
    return d;
}

static void present(UIViewController *from, UIViewController *v) {
    if ([from respondsToSelector:@selector(presentViewController:animated:completion:)]) [from presentViewController:v animated:YES completion:nil];
    else [from presentModalViewController:v animated:YES];
}
static void closeModal(UIViewController *v) {
    if ([v respondsToSelector:@selector(dismissViewControllerAnimated:completion:)]) [v dismissViewControllerAnimated:YES completion:nil];
    else [v dismissModalViewControllerAnimated:YES];
}
static BOOL has(id o, NSString *s) { return [o respondsToSelector:NSSelectorFromString(s)]; }

/* ---------- 画面の色テスト ---------- */
@interface ColorVC : UIViewController { int n; }
@end
@implementation ColorVC
- (void)viewDidLoad { [super viewDidLoad]; self.view.backgroundColor = [UIColor redColor]; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (void)touchesEnded:(NSSet *)t withEvent:(UIEvent *)e {
    NSArray *c = [NSArray arrayWithObjects:[UIColor redColor], [UIColor greenColor], [UIColor blueColor],
                  [UIColor whiteColor], [UIColor blackColor], nil];
    if (++n >= (int)[c count]) closeModal(self);
    else self.view.backgroundColor = [c objectAtIndex:n];
}
@end

/* ---------- タッチテスト ---------- */
@interface TouchView : UIView { NSMutableIndexSet *hit; int fingers, maxFingers; }
@end
@implementation TouchView
- (id)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        hit = [[NSMutableIndexSet alloc] init];
        self.multipleTouchEnabled = YES;
        self.backgroundColor = [UIColor whiteColor];
    }
    return self;
}
- (void)mark:(NSSet *)touches event:(UIEvent *)e {
    CGFloat w = self.bounds.size.width / 8, h = self.bounds.size.height / 14;
    for (UITouch *t in touches) {
        CGPoint p = [t locationInView:self];
        int x = p.x / w, y = p.y / h;
        if (x >= 0 && x < 8 && y >= 0 && y < 14) [hit addIndex:y * 8 + x];
    }
    fingers = (int)[[e touchesForView:self] count];
    if (fingers > maxFingers) maxFingers = fingers;
    [self setNeedsDisplay];
}
- (void)touchesBegan:(NSSet *)t withEvent:(UIEvent *)e { [self mark:t event:e]; }
- (void)touchesMoved:(NSSet *)t withEvent:(UIEvent *)e { [self mark:t event:e]; }
- (void)drawRect:(CGRect)r {
    CGFloat w = self.bounds.size.width / 8, h = self.bounds.size.height / 14;
    for (int i = 0; i < 112; i++) {
        [([hit containsIndex:i] ? [UIColor greenColor] : [UIColor lightGrayColor]) set];
        UIRectFill(CGRectMake((i % 8) * w + 1, (i / 8) * h + 1, w - 2, h - 2));
    }
    [[UIColor blackColor] set];
    NSString *s = [NSString stringWithFormat:@"%d/112  同時タッチ最大 %d", (int)[hit count], maxFingers];
    [s drawAtPoint:CGPointMake(20, self.bounds.size.height / 2 - 60) withFont:[UIFont boldSystemFontOfSize:16]];
}
- (void)dealloc { [hit release]; [super dealloc]; }
@end

@interface TouchVC : UIViewController
@end
@implementation TouchVC
- (BOOL)prefersStatusBarHidden { return YES; }
- (void)viewDidLoad {
    [super viewDidLoad];
    CGRect b = self.view.bounds;
    TouchView *v = [[[TouchView alloc] initWithFrame:b] autorelease];
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:v];
    UIButton *x = [UIButton buttonWithType:UIButtonTypeRoundedRect];
    x.frame = CGRectMake(b.size.width / 2 - 60, b.size.height / 2, 120, 44);
    x.backgroundColor = [UIColor whiteColor];
    [x setTitle:@"閉じる" forState:UIControlStateNormal];
    [x addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:x];
}
- (void)close { closeModal(self); }
@end

/* ---------- 各ツール ---------- */
@interface TextVC : UIViewController <UIAccelerometerDelegate> {
    double ax, ay, az; UILabel *label; UIView *dot; NSString *name; NSTimer *timer;
    CMMotionManager *motion; CLLocationManager *loc; AVAudioRecorder *rec; AVAudioPlayer *player;
    float freq; double start, total;
}
- (id)initWithName:(NSString *)n;
@end
@implementation TextVC
- (id)initWithName:(NSString *)n { if ((self = [super init])) { name = [n copy]; freq = 440; self.title = n; } return self; }
- (BOOL)is:(NSString *)n { return [name isEqualToString:n]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    if ([self respondsToSelector:NSSelectorFromString(@"edgesForExtendedLayout")])
        [self setValue:[NSNumber numberWithInt:0] forKey:@"edgesForExtendedLayout"];
    self.view.backgroundColor = [UIColor whiteColor];
    CGSize s = self.view.bounds.size;
    label = [[UILabel alloc] initWithFrame:CGRectMake(10, 20, s.width - 20, 260)];
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    label.backgroundColor = [UIColor clearColor];
    label.textColor = [UIColor blackColor];
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    [self.view addSubview:label];
    if ([self is:@"周波数発生"] || [self is:@"画面の明るさ"]) {
        UISlider *sl = [[[UISlider alloc] initWithFrame:CGRectMake(20, 300, s.width - 40, 30)] autorelease];
        sl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        if ([self is:@"周波数発生"]) { sl.minimumValue = 50; sl.maximumValue = 18000; sl.value = freq; }
        else if (has([UIScreen mainScreen], @"brightness")) sl.value = [UIScreen mainScreen].brightness;
        else sl.enabled = NO;
        sl.continuous = ![self is:@"周波数発生"];
        [sl addTarget:self action:@selector(slide:) forControlEvents:UIControlEventValueChanged];
        [self.view addSubview:sl];
    }
    if ([self is:@"ストップウォッチ"]) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeRoundedRect];
        b.frame = CGRectMake(20, 300, s.width - 40, 50);
        b.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [b setTitle:@"スタート / ストップ" forState:UIControlStateNormal];
        [b addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchDown];
        [self.view addSubview:b];
    }
    if ([self is:@"水平器"]) {
        dot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 30, 30)];
        dot.backgroundColor = [UIColor redColor];
        [self.view addSubview:dot];
    }
}
- (void)slide:(UISlider *)sl {
    if ([self is:@"画面の明るさ"]) { [UIScreen mainScreen].brightness = sl.value; return; }
    freq = sl.value;
    [self tone];
}
- (void)tone {
    [player release];
    player = [[AVAudioPlayer alloc] initWithData:wav((int)freq, 0) error:NULL];
    player.numberOfLoops = -1;
    [player play];
}
- (void)toggle {
    if (start > 0) { total += CACurrentMediaTime() - start; start = 0; }
    else start = CACurrentMediaTime();
}
- (void)viewWillAppear:(BOOL)a {
    [super viewWillAppear:a];
    if ([self is:@"端末情報"]) [UIDevice currentDevice].batteryMonitoringEnabled = YES;
    if ([self is:@"加速度"] || [self is:@"水平器"] || [self is:@"ジャイロ"] || [self is:@"磁気"]) {
        motion = [[NSClassFromString(@"CMMotionManager") alloc] init];
        if (!motion) [UIAccelerometer sharedAccelerometer].delegate = self;
        [motion startAccelerometerUpdates]; [motion startGyroUpdates]; [motion startMagnetometerUpdates];
    }
    if ([self is:@"GPS・コンパス"]) {
        loc = [[CLLocationManager alloc] init];
        SEL q = NSSelectorFromString(@"requestWhenInUseAuthorization");
        if ([loc respondsToSelector:q]) [loc performSelector:q];
        [loc startUpdatingLocation]; [loc startUpdatingHeading];
    }
    if ([self is:@"近接センサー"]) [UIDevice currentDevice].proximityMonitoringEnabled = YES;
    if ([self is:@"周波数発生"]) { audioMode(AVAudioSessionCategoryPlayback); [self tone]; }
    if ([self is:@"マイク音量"]) {
        audioMode(AVAudioSessionCategoryPlayAndRecord);
        NSDictionary *set = [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithInt:kAudioFormatAppleIMA4], AVFormatIDKey,
            [NSNumber numberWithInt:44100], AVSampleRateKey,
            [NSNumber numberWithInt:1], AVNumberOfChannelsKey, nil];
        NSURL *u = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"m.caf"]];
        rec = [[AVAudioRecorder alloc] initWithURL:u settings:set error:NULL];
        rec.meteringEnabled = YES;
        [rec record];
    }
    if ([self is:@"CPU速度"]) label.text = @"計測中…";
    else [self tick];
    timer = [NSTimer scheduledTimerWithTimeInterval:0.05 target:self selector:@selector(tick) userInfo:nil repeats:![self is:@"CPU速度"]];
}
- (void)accelerometer:(UIAccelerometer *)x didAccelerate:(UIAcceleration *)v { ax = v.x; ay = v.y; az = v.z; }
- (void)tick {
    if ([self is:@"端末情報"]) {
        UIDevice *d = [UIDevice currentDevice];
        char m[64] = {0}; size_t len = sizeof(m) - 1;
        sysctlbyname("hw.machine", m, &len, NULL, 0);
        NSDictionary *fs = [[NSFileManager defaultManager] attributesOfFileSystemForPath:NSHomeDirectory() error:NULL];
        CGSize s = [[UIScreen mainScreen] bounds].size;
        CGFloat k = has([UIScreen mainScreen], @"scale") ? [[UIScreen mainScreen] scale] : 1;
        NSString *ip = @"なし";
        struct ifaddrs *list = NULL;
        if (getifaddrs(&list) == 0) {
            for (struct ifaddrs *i = list; i; i = i->ifa_next)
                if (i->ifa_addr && i->ifa_addr->sa_family == AF_INET && !strcmp(i->ifa_name, "en0"))
                    ip = [NSString stringWithUTF8String:inet_ntoa(((struct sockaddr_in *)i->ifa_addr)->sin_addr)];
            freeifaddrs(list);
        }
        label.text = [NSString stringWithFormat:@"機種: %s\niOS: %@\nCPU: %d bit / %d コア\n画面: %.0f x %.0f\nRAM: %llu MB\n空き容量: %.1f GB\nバッテリー: %.0f%%\nWi-Fi IP: %@\n起動から: %.1f 時間",
            m, d.systemVersion, (int)sizeof(void *) * 8, (int)[[NSProcessInfo processInfo] processorCount], s.width * k, s.height * k,
            [[NSProcessInfo processInfo] physicalMemory] / 1048576, [[fs objectForKey:NSFileSystemFreeSize] doubleValue] / 1e9,
            d.batteryLevel * 100, ip, (has([NSProcessInfo processInfo], @"systemUptime") ? [[NSProcessInfo processInfo] systemUptime] / 3600 : 0.0)];
    } else if ([self is:@"加速度"] || [self is:@"水平器"]) {
        CMAcceleration a = { ax, ay, az };
        if (motion) a = motion.accelerometerData.acceleration;
        if (dot) {
            label.text = [NSString stringWithFormat:@"左右 %+.1f°\n前後 %+.1f°", asin(fmax(-1, fmin(1, a.x))) * 180 / M_PI, asin(fmax(-1, fmin(1, a.y))) * 180 / M_PI];
            dot.center = CGPointMake(self.view.bounds.size.width / 2 + a.x * 140, 300 - a.y * 140);
        } else label.text = [NSString stringWithFormat:@"X %+.2f\nY %+.2f\nZ %+.2f", a.x, a.y, a.z];
    } else if (([self is:@"ジャイロ"] || [self is:@"磁気"]) && !motion) { label.text = @"このiOSでは使えません";
    } else if ([self is:@"ジャイロ"]) {
        CMRotationRate r = motion.gyroData.rotationRate;
        label.text = [NSString stringWithFormat:@"回転 (rad/s)\nX %+.2f\nY %+.2f\nZ %+.2f", r.x, r.y, r.z];
    } else if ([self is:@"磁気"]) {
        CMMagneticField f = motion.magnetometerData.magneticField;
        label.text = [NSString stringWithFormat:@"磁気 (µT)\nX %.0f\nY %.0f\nZ %.0f\n\n強さ %.0f", f.x, f.y, f.z, sqrt(f.x * f.x + f.y * f.y + f.z * f.z)];
    } else if ([self is:@"GPS・コンパス"]) {
        CLLocation *l = loc.location;
        NSString *pos = l ? [NSString stringWithFormat:@"緯度 %.5f\n経度 %.5f\n高度 %.0f m\n誤差 %.0f m\n速度 %.1f km/h",
            l.coordinate.latitude, l.coordinate.longitude, l.altitude, l.horizontalAccuracy, fmax(0, l.speed) * 3.6] : @"位置を取得中…";
        label.text = [NSString stringWithFormat:@"%@\n\n方位 %.0f°", pos, has(loc, @"heading") ? loc.heading.magneticHeading : 0.0];
    } else if ([self is:@"マイク音量"]) {
        [rec updateMeters];
        float db = [rec averagePowerForChannel:0];
        int n = (int)fmax(0, (db + 60) / 3);
        label.text = [NSString stringWithFormat:@"%.1f dB\n%@", db, [@"" stringByPaddingToLength:n withString:@"■" startingAtIndex:0]];
    } else if ([self is:@"周波数発生"]) label.text = [NSString stringWithFormat:@"%.0f Hz", freq];
    else if ([self is:@"ストップウォッチ"]) label.text = [NSString stringWithFormat:@"%.2f 秒", total + (start > 0 ? CACurrentMediaTime() - start : 0)];
    else if ([self is:@"画面の明るさ"]) label.text = has([UIScreen mainScreen], @"brightness") ? [NSString stringWithFormat:@"%.0f%%", [UIScreen mainScreen].brightness * 100] : @"iOS 5 以降で使えます";
    else if ([self is:@"近接センサー"]) label.text = @"画面上部を手で覆って\n画面が消えればOK";
    else if ([self is:@"CPU速度"]) {
        double t = CACurrentMediaTime(); volatile uint32_t x = 1;
        for (int i = 0; i < 50000000; i++) x = x * 1664525u + 1013904223u;
        label.text = [NSString stringWithFormat:@"整数演算 5000万回\n%.3f 秒\n(短いほど速い)", CACurrentMediaTime() - t];
        timer = nil;
    }
}
- (void)viewWillDisappear:(BOOL)a {
    [super viewWillDisappear:a];
    [timer invalidate]; timer = nil;
    [motion stopAccelerometerUpdates]; [motion stopGyroUpdates]; [motion stopMagnetometerUpdates]; [motion release]; motion = nil;
    if ([UIAccelerometer sharedAccelerometer].delegate == self) [UIAccelerometer sharedAccelerometer].delegate = nil;
    [loc stopUpdatingLocation]; [loc stopUpdatingHeading]; [loc release]; loc = nil;
    [rec stop]; [rec release]; rec = nil;
    [player stop]; [player release]; player = nil;
    [UIDevice currentDevice].proximityMonitoringEnabled = NO;
}
- (void)dealloc { [label release]; [dot release]; [name release]; [super dealloc]; }
@end

/* ---------- メニュー ---------- */
@interface MenuVC : UITableViewController <UIImagePickerControllerDelegate, UINavigationControllerDelegate> { AVAudioPlayer *player; NSArray *groups; }
@end
@implementation MenuVC
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"マルチテスト";
    NSString *g[] = {@"端末情報,CPU速度", @"容量・速度,アプリ内ファイル,本体ファイル(閲覧)", @"画面の色,タッチ,画面の明るさ", @"スピーカー左,スピーカー右,周波数発生,マイク音量,バイブ",
                     @"加速度,水平器,ジャイロ,磁気,GPS・コンパス,近接センサー", @"カメラ,ライト,ストップウォッチ"};
    NSMutableArray *a = [NSMutableArray array];
    for (int i = 0; i < 6; i++) [a addObject:[g[i] componentsSeparatedByString:@","]];
    groups = [a copy];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return [groups count]; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return [[groups objectAtIndex:s] count]; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    return [[@"本体,ストレージ,画面,音,センサー,その他" componentsSeparatedByString:@","] objectAtIndex:s];
}
- (UIImage *)dot:(int)i {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(29, 29), NO, 0);
    [[UIColor colorWithHue:i / 6.0 saturation:0.7 brightness:0.9 alpha:1] set];
    [[NSClassFromString(@"UIBezierPath") bezierPathWithRoundedRect:CGRectMake(0, 0, 29, 29) cornerRadius:7] fill];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"c"];
    if (!c) {
        c = [[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"c"] autorelease];
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    c.textLabel.text = [[groups objectAtIndex:p.section] objectAtIndex:p.row];
    c.imageView.image = osVer() >= 7 ? [self dot:(int)p.section] : nil;
    return c;
}
- (void)beep:(float)pan {
    audioMode(AVAudioSessionCategoryPlayback);
    [player release];
    player = [[AVAudioPlayer alloc] initWithData:wav(440, (int)pan) error:NULL];
    [player play];
}
- (void)torch {
    AVCaptureDevice *d = [NSClassFromString(@"AVCaptureDevice") defaultDeviceWithMediaType:@"vide"];
    if (![d hasTorch] || ![d lockForConfiguration:NULL]) { alert(@"ライトは使えません"); return; }
    d.torchMode = d.torchMode == AVCaptureTorchModeOn ? AVCaptureTorchModeOff : AVCaptureTorchModeOn;
    [d unlockForConfiguration];
}
- (void)camera {
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) { alert(@"カメラは使えません"); return; }
    UIImagePickerController *pc = [[[UIImagePickerController alloc] init] autorelease];
    pc.sourceType = UIImagePickerControllerSourceTypeCamera;
    pc.delegate = self;
    present(self, pc);
}
- (void)imagePickerController:(UIImagePickerController *)pc didFinishPickingMediaWithInfo:(NSDictionary *)i { closeModal(self); }
- (void)imagePickerControllerDidCancel:(UIImagePickerController *)pc { closeModal(self); }
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    NSString *n = [[groups objectAtIndex:p.section] objectAtIndex:p.row];
    if ([n isEqualToString:@"画面の色"]) present(self, [[[ColorVC alloc] init] autorelease]);
    else if ([n isEqualToString:@"タッチ"]) present(self, [[[TouchVC alloc] init] autorelease]);
    else if ([n isEqualToString:@"スピーカー左"]) [self beep:-1];
    else if ([n isEqualToString:@"スピーカー右"]) [self beep:1];
    else if ([n isEqualToString:@"バイブ"]) AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
    else if ([n isEqualToString:@"ライト"]) [self torch];
    else if ([n isEqualToString:@"カメラ"]) [self camera];
    else if ([n isEqualToString:@"容量・速度"]) [self.navigationController pushViewController:[[[StorageVC alloc] init] autorelease] animated:YES];
    else if ([n isEqualToString:@"アプリ内ファイル"]) {
        NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/MultiTestFiles"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        [self.navigationController pushViewController:[[[FileVC alloc] initWithPath:dir writable:YES] autorelease] animated:YES];
    } else if ([n isEqualToString:@"本体ファイル(閲覧)"]) [self.navigationController pushViewController:[[[FileVC alloc] initWithPath:@"/" writable:NO] autorelease] animated:YES];
    else [self.navigationController pushViewController:[[[TextVC alloc] initWithName:n] autorelease] animated:YES];
}
- (void)dealloc { [player release]; [groups release]; [super dealloc]; }
@end

static void setRoot(UIWindow *w, UIViewController *v) {
    static UIViewController *keep;
    if (has(w, @"setRootViewController:")) w.rootViewController = v;
    else { keep = [v retain]; [w addSubview:v.view]; }
}
@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, retain) UIWindow *window;
@end
@implementation AppDelegate
@synthesize window = _window;
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]] autorelease];
    /* 前回落ちていたら、理由を表示する */
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSString *err = [ud stringForKey:@"crash"];
    if (err) {
        UIViewController *vc = [[[UIViewController alloc] init] autorelease];
        UITextView *tv = [[[UITextView alloc] initWithFrame:CGRectInset(vc.view.bounds, 10, 40)] autorelease];
        tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        tv.editable = NO;
        tv.text = err;
        vc.view.backgroundColor = [UIColor whiteColor];
        [vc.view addSubview:tv];
        [ud removeObjectForKey:@"crash"];
        setRoot(self.window, vc);
        [self.window makeKeyAndVisible];
        return YES;
    }
    MenuVC *m = [[[MenuVC alloc] initWithStyle:UITableViewStyleGrouped] autorelease];
    setRoot(self.window, [[[UINavigationController alloc] initWithRootViewController:m] autorelease]);
    [self.window makeKeyAndVisible];
    return YES;
}
- (void)dealloc { [_window release]; [super dealloc]; }
@end

static void onCrash(NSException *e) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setObject:[NSString stringWithFormat:@"%@\n\n%@", [e name], [e reason]] forKey:@"crash"];
    [ud synchronize];
}

int main(int argc, char *argv[]) {
    @autoreleasepool { NSSetUncaughtExceptionHandler(&onCrash); return UIApplicationMain(argc, argv, nil, @"AppDelegate"); }
}
