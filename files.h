#import <UIKit/UIKit.h>
@interface StorageVC : UIViewController { UILabel *label; UIProgressView *bar; UIButton *btn; }
@end
@interface FileVC : UITableViewController <UIAlertViewDelegate> { NSString *path; NSMutableArray *list; BOOL writable; }
- (id)initWithPath:(NSString *)p writable:(BOOL)w;
@end
