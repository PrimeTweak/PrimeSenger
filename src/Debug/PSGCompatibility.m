#import "PSGCompatibility.h"

#if PRIMESENGER_DEBUG

#import "PRMDebug.h"
#import "PSGCheckList.h"
#import "PSGProofs.h"
#import "PSGSettings.h"
#import "PSGTour.h"

static const CGFloat kPSGCardInset = 20.0;
static const CGFloat kPSGDiscSize = 60.0;
static const CGFloat kPSGMeterHeight = 8.0;
static const CGFloat kPSGButtonHeight = 44.0;

static UIColor *PSGBlue(void) {
    return [UIColor colorWithRed:0.031 green:0.400 blue:1.0 alpha:1.0];
}

static NSString *PSGProblems(NSUInteger count) {
    return [NSString stringWithFormat:@"%lu problem%@", (unsigned long)count, count == 1 ? @"" : @"s"];
}

#pragma mark - Status

NSString *PSGCompatStatusText(void) {
    NSArray<PSGCheckResult *> *results = PSGCheckResults();
    NSUInteger broken = PSGCheckCount(results, PSGVerdictBroken);
    NSUInteger waiting = PSGCheckCount(results, PSGVerdictNotTested);
    if (broken > 0) return PSGProblems(broken);
    if (PSGProofCheckIsDue()) return @"Not checked yet";
    return waiting > 0 ? [NSString stringWithFormat:@"%lu not tested", (unsigned long)waiting] : @"Compatible";
}

UIColor *PSGCompatStatusColor(void) {
    NSArray<PSGCheckResult *> *results = PSGCheckResults();
    if (PSGCheckCount(results, PSGVerdictBroken) > 0) return [UIColor systemRedColor];
    if (PSGProofCheckIsDue()) return [UIColor systemOrangeColor];
    return PSGCheckCount(results, PSGVerdictNotTested) > 0 ? [UIColor secondaryLabelColor]
                                                           : [UIColor systemGreenColor];
}

// "today", or the day as "Oct 23".
static NSString *PSGDay(NSDate *date) {
    if ([[NSCalendar currentCalendar] isDateInToday:date]) return @"today";
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US"];
    [formatter setLocalizedDateFormatFromTemplate:@"MMMd"];
    return [formatter stringFromDate:date];
}

static NSString *PSGHistory(void) {
    NSString *version = PSGDay(PSGProofSince(NO));
    NSString *build = PSGDay(PSGProofSince(YES));
    if ([version isEqualToString:build]) return [NSString stringWithFormat:@"Counting since %@.", version];
    return [NSString stringWithFormat:@"Counting since %@ \u00b7 this build since %@.", version, build];
}

#pragma mark - Head of the page

static UILabel *PSGLine(NSString *text, UIFont *font, UIColor *color) {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = font;
    label.textColor = color;
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    return label;
}

// What the page is for, then a card with the verdict, how many options were seen
// working, and the button that checks the others.
@interface PSGVerdictHead : UIView
@property (nonatomic, readonly) UIButton *check;
@end

@implementation PSGVerdictHead {
    UILabel *_intro;
    UIView *_card;
    UIView *_disc;
    UIImageView *_mark;
    UILabel *_verdict;
    UILabel *_subline;
    UIView *_meter;
    NSArray<UIView *> *_parts;
    NSArray<NSNumber *> *_shares;
    UILabel *_caption;
}

- (instancetype)initWithResults:(NSArray<PSGCheckResult *> *)results {
    self = [super initWithFrame:CGRectZero];
    if (self == nil) return nil;
    NSUInteger broken = PSGCheckCount(results, PSGVerdictBroken);
    NSUInteger working = PSGCheckCount(results, PSGVerdictWorking);
    NSUInteger waiting = PSGCheckCount(results, PSGVerdictNotTested);
    NSString *version = PSGMessengerVersion();

    UIColor *tone = [UIColor systemGreenColor];
    NSString *symbol = @"checkmark";
    NSString *verdict = [@"Compatible with Messenger " stringByAppendingString:version];
    if (broken > 0) {
        tone = [UIColor systemRedColor];
        symbol = @"xmark";
        verdict = [NSString stringWithFormat:@"%@ with Messenger %@", PSGProblems(broken), version];
    } else if (PSGProofCheckIsDue()) {
        tone = [UIColor systemOrangeColor];
        symbol = @"exclamationmark";
        verdict = [NSString stringWithFormat:@"Messenger %@ not checked yet", version];
    }

    UIColor *gray = [UIColor secondaryLabelColor];
    _intro = PSGLine(@"Check every option still works after a Messenger update.", [UIFont systemFontOfSize:15.0], gray);
    _intro.textAlignment = NSTextAlignmentNatural;
    _card = [[UIView alloc] init];
    _card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    _card.layer.cornerRadius = 14.0;
    _card.layer.cornerCurve = kCACornerCurveContinuous;

    _disc = [[UIView alloc] init];
    _disc.backgroundColor = [tone colorWithAlphaComponent:0.14];
    _disc.layer.cornerRadius = kPSGDiscSize / 2.0;
    UIImageSymbolConfiguration *size =
        [UIImageSymbolConfiguration configurationWithPointSize:26.0 weight:UIImageSymbolWeightBold];
    _mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:size]];
    _mark.contentMode = UIViewContentModeCenter;
    _mark.tintColor = tone;
    [_disc addSubview:_mark];

    UIFont *small = [UIFont systemFontOfSize:13.0];
    _verdict = PSGLine(verdict, [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold], [UIColor labelColor]);
    _subline = PSGLine([NSString stringWithFormat:@"iOS %@ \u00b7 %lu options",
                        [UIDevice currentDevice].systemVersion, (unsigned long)results.count], small, gray);

    // Seen working, not tested yet, broken.
    _meter = [[UIView alloc] init];
    _shares = @[@(working), @(waiting), @(broken)];
    NSMutableArray<UIView *> *parts = [NSMutableArray array];
    for (UIColor *color in @[[UIColor systemGreenColor], [UIColor systemGray4Color], [UIColor systemRedColor]]) {
        UIView *part = [[UIView alloc] init];
        part.backgroundColor = color;
        part.layer.cornerRadius = kPSGMeterHeight / 2.0;
        [_meter addSubview:part];
        [parts addObject:part];
    }
    _parts = parts;
    NSMutableString *caption = [NSMutableString stringWithFormat:@"%lu of %lu seen working",
                                (unsigned long)working, (unsigned long)results.count];
    if (broken > 0) [caption appendFormat:@" \u00b7 %lu broken", (unsigned long)broken];
    if (waiting > 0) [caption appendFormat:@" \u00b7 %lu to check", (unsigned long)waiting];
    _caption = PSGLine(caption, small, gray);

    _check = [UIButton buttonWithType:UIButtonTypeSystem];
    _check.backgroundColor = PSGBlue();
    _check.tintColor = [UIColor whiteColor];
    _check.layer.cornerRadius = 12.0;
    _check.layer.cornerCurve = kCACornerCurveContinuous;
    _check.titleLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
    [_check setTitle:@"Check options" forState:UIControlStateNormal];

    for (UIView *part in @[_disc, _verdict, _subline, _meter, _caption, _check]) [_card addSubview:part];
    [self addSubview:_intro];
    [self addSubview:_card];
    return self;
}

static CGFloat PSGPlaceLine(UILabel *line, CGFloat top, CGFloat room) {
    CGFloat height = ceil([line sizeThatFits:CGSizeMake(room, CGFLOAT_MAX)].height);
    line.frame = CGRectMake(kPSGCardInset, top, room, height);
    return top + height;
}

// Lays everything out at that width, in line with the cards of the table, and
// returns the height it takes.
- (CGFloat)fitWidth:(CGFloat)width margin:(CGFloat)margin {
    CGFloat inner = width - 2.0 * margin;
    CGFloat room = inner - 2.0 * kPSGCardInset;
    CGFloat introHeight = ceil([_intro sizeThatFits:CGSizeMake(room, CGFLOAT_MAX)].height);
    _intro.frame = CGRectMake(margin + kPSGCardInset, 8.0, room, introHeight);

    _disc.frame = CGRectMake((inner - kPSGDiscSize) / 2.0, 22.0, kPSGDiscSize, kPSGDiscSize);
    _mark.frame = _disc.bounds;
    CGFloat next = PSGPlaceLine(_verdict, CGRectGetMaxY(_disc.frame) + 12.0, room);
    next = PSGPlaceLine(_subline, next + 3.0, room);
    _meter.frame = CGRectMake(kPSGCardInset, next + 16.0, room, kPSGMeterHeight);
    [self fillMeter];
    next = PSGPlaceLine(_caption, CGRectGetMaxY(_meter.frame) + 8.0, room);
    _check.frame = CGRectMake(kPSGCardInset, next + 16.0, room, kPSGButtonHeight);
    CGFloat height = CGRectGetMaxY(_check.frame) + kPSGCardInset;
    _card.frame = CGRectMake(margin, CGRectGetMaxY(_intro.frame) + 14.0, inner, height);
    return CGRectGetMaxY(_card.frame);
}

// The shares side by side, 2 points apart.
- (void)fillMeter {
    CGFloat total = 0.0, shown = 0.0;
    for (NSNumber *share in _shares) {
        total += share.doubleValue;
        shown += share.doubleValue > 0.0 ? 1.0 : 0.0;
    }
    CGFloat room = _meter.bounds.size.width - 2.0 * MAX(shown - 1.0, 0.0);
    CGFloat left = 0.0;
    for (NSUInteger index = 0; index < _parts.count; index++) {
        CGFloat share = _shares[index].doubleValue;
        CGFloat length = total > 0.0 ? floor(room * share / total) : 0.0;
        _parts[index].hidden = share <= 0.0;
        _parts[index].frame = CGRectMake(left, 0.0, length, kPSGMeterHeight);
        if (share > 0.0) left += length + 2.0;
    }
}

@end

#pragma mark - The options of one verdict

@interface PSGVerdictListViewController : UITableViewController
@property (nonatomic) PSGVerdict verdict;
@end

@implementation PSGVerdictListViewController {
    NSArray<NSString *> *_sections;
    NSArray<PSGCheckResult *> *_results;
}

static NSString *PSGVerdictName(PSGVerdict verdict) {
    switch (verdict) {
        case PSGVerdictWorking: return @"Working";
        case PSGVerdictBroken: return @"Broken";
        default: return @"Not tested";
    }
}

- (NSString *)note {
    NSString *version = PSGMessengerVersion();
    switch (self.verdict) {
        case PSGVerdictWorking:
            return [NSString stringWithFormat:@"Options seen working on Messenger %@.", version];
        case PSGVerdictBroken:
            return [NSString stringWithFormat:@"Options that stopped working on Messenger %@.", version];
        default:
            return [NSString stringWithFormat:@"Options not seen yet on Messenger %@. "
                                               "The check proves them, or normal use.", version];
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = PSGVerdictName(self.verdict);
    self.tableView.separatorInset = UIEdgeInsetsMake(0.0, 18.0, 0.0, 0.0);
    PSGVerdict wanted = self.verdict;
    _results = [PSGCheckResults() filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:
        ^BOOL(PSGCheckResult *result, NSDictionary *bindings) { return result.verdict == wanted; }]];
    // In the order of the settings.
    NSMutableOrderedSet<NSString *> *sections = [NSMutableOrderedSet orderedSet];
    for (PSGCheckResult *result in _results) [sections addObject:result.section];
    _sections = sections.array;
}

- (NSArray<PSGCheckResult *> *)resultsIn:(NSInteger)section {
    NSString *name = _sections[(NSUInteger)section];
    return [_results filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"section == %@", name]];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)_sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self resultsIn:section].count;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    return PSGHeader(_sections[(NSUInteger)section], nil, NULL, section);
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return PSGHeaderHeight(section, _sections[(NSUInteger)section]);
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == (NSInteger)_sections.count - 1 ? [self note] : nil;
}

// The line under an option's name. One not tested yet also says which of its paths
// were seen, once there is one.
static NSString *PSGLineFor(PSGCheckResult *result) {
    if (result.verdict != PSGVerdictNotTested || result.pathsSeen == 0) return result.detail;
    return [NSString stringWithFormat:@"%@ \u00b7 %@", result.detail, result.paths];
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    PSGCheckResult *result = [self resultsIn:indexPath.section][(NSUInteger)indexPath.row];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = result.title;
    content.textProperties.font = [UIFont systemFontOfSize:16.0];
    content.secondaryText = PSGLineFor(result);
    content.secondaryTextProperties.font = [UIFont systemFontOfSize:13.0];
    content.secondaryTextProperties.color = result.verdict == PSGVerdictBroken ? [UIColor systemRedColor]
                                                                               : [UIColor secondaryLabelColor];
    content.textToSecondaryTextVerticalPadding = 3.0;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(15.0, 18.0, 15.0, 8.0);
    cell.contentConfiguration = content;

    UILabel *state = [[UILabel alloc] init];
    state.text = result.state;
    state.font = [UIFont systemFontOfSize:15.0];
    state.textColor = [UIColor secondaryLabelColor];
    [state sizeToFit];
    cell.accessoryView = state;
    return cell;
}

- (void)tableView:(UITableView *)tableView
  willDisplayCell:(UITableViewCell *)cell
forRowAtIndexPath:(NSIndexPath *)indexPath {
    PSGApplyCard(tableView, cell, indexPath);
}

@end

#pragma mark - The page

static NSString *const kPSGCopyRow = @"Copy report";

@implementation PSGCompatibilityViewController {
    NSArray<PSGCheckResult *> *_results;
    // The verdicts with a list of their own, broken ones only when there are.
    NSArray<NSNumber *> *_lists;
    PSGVerdictHead *_head;
    CGFloat _headWidth;
    BOOL _copied;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Compatibility";
    PSGStyleTable(self.tableView);
    if (self.navigationController.viewControllers.firstObject == self) {
        self.navigationItem.leftBarButtonItem = PSGCloseItem(self, @selector(done));
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _results = PSGCheckResults();
    BOOL broken = PSGCheckCount(_results, PSGVerdictBroken) > 0;
    _lists = broken ? @[@(PSGVerdictBroken), @(PSGVerdictNotTested), @(PSGVerdictWorking)]
                    : @[@(PSGVerdictNotTested), @(PSGVerdictWorking)];
    _head = [[PSGVerdictHead alloc] initWithResults:_results];
    _head.check.menu = [self checkMenu];
    _head.check.showsMenuAsPrimaryAction = YES;
    _headWidth = 0.0;
    [self.tableView reloadData];
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.tableView.bounds.size.width;
    if (width == _headWidth || _head == nil) return;
    _headWidth = width;
    CGFloat height = [_head fitWidth:width margin:self.tableView.layoutMargins.left];
    _head.frame = CGRectMake(0.0, 0.0, width, height);
    self.tableView.tableHeaderView = _head;
}

- (void)done {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (UIMenu *)checkMenu {
    UIAction *all = [UIAction actionWithTitle:@"All screens" image:nil identifier:nil
                                      handler:^(UIAction *action) { PSGTourStart(YES); }];
    all.subtitle = PSGTourLength(YES);
    UIAction *left = [UIAction actionWithTitle:@"Remaining screens" image:nil identifier:nil
                                       handler:^(UIAction *action) { PSGTourStart(NO); }];
    BOOL some = PSGTourScreens(NO) > 0;
    left.subtitle = some ? PSGTourLength(NO) : @"Nothing left";
    if (!some) left.attributes = UIMenuElementAttributesDisabled;
    return [UIMenu menuWithTitle:@"Check every option" children:@[all, left]];
}

#pragma mark - Rows

- (NSString *)titleFor:(NSInteger)section {
    return section == 0 ? @"Options" : @"Data";
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

// The lists, then Copy report; Clear all in a section of its own.
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? (NSInteger)_lists.count + 1 : 1;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    return PSGHeader([self titleFor:section], nil, NULL, section);
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return PSGHeaderHeight(section, [self titleFor:section]);
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == 1 ? PSGHistory() : nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    PSGSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:PSGSettingsCellIdentifier
                                                            forIndexPath:indexPath];
    if (indexPath.section == 1) {
        [cell prepareWithTitle:@"Clear all" symbol:@"trash.fill"];
        cell.label.textColor = [UIColor systemRedColor];
        cell.glyph.tintColor = [UIColor systemRedColor];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        return cell;
    }
    if (indexPath.row == (NSInteger)_lists.count) {
        [cell prepareWithTitle:kPSGCopyRow symbol:@"doc.on.doc.fill"];
        cell.value.text = _copied ? @"Copied" : nil;
        cell.value.hidden = !_copied;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        return cell;
    }

    PSGVerdict verdict = (PSGVerdict)_lists[(NSUInteger)indexPath.row].integerValue;
    NSUInteger count = PSGCheckCount(_results, verdict);
    [cell prepareWithTitle:PSGVerdictName(verdict)
                    symbol:verdict == PSGVerdictWorking ? @"checkmark.circle.fill"
                         : verdict == PSGVerdictBroken ? @"xmark.circle.fill" : @"circle.dashed"];
    if (verdict == PSGVerdictBroken) cell.glyph.tintColor = [UIColor systemRedColor];
    cell.value.text = [NSString stringWithFormat:@"%lu", (unsigned long)count];
    cell.value.hidden = NO;
    if (count > 0) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView
  willDisplayCell:(UITableViewCell *)cell
forRowAtIndexPath:(NSIndexPath *)indexPath {
    PSGApplyCard(tableView, cell, indexPath);
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 1) {
        [self askToClear];
        return;
    }
    if (indexPath.row == (NSInteger)_lists.count) {
        [self copyReport];
        return;
    }
    PSGVerdict verdict = (PSGVerdict)_lists[(NSUInteger)indexPath.row].integerValue;
    if (PSGCheckCount(_results, verdict) == 0) return;
    PSGVerdictListViewController *list =
        [[PSGVerdictListViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    list.verdict = verdict;
    [self.navigationController pushViewController:list animated:YES];
}

- (void)copyReport {
    [UIPasteboard generalPasteboard].string = PSGCheckReport();
    [self showCopied:YES];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [self showCopied:NO]; });
}

- (void)showCopied:(BOOL)copied {
    _copied = copied;
    NSIndexPath *row = [NSIndexPath indexPathForRow:(NSInteger)_lists.count inSection:0];
    [self.tableView reloadRowsAtIndexPaths:@[row] withRowAnimation:UITableViewRowAnimationNone];
}

// Some options meet Messenger only as it starts, so counting starts over there.
- (void)askToClear {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"Clear all"
                         message:@"Clears everything counted and closes Messenger. Reopen it and every option "
                                  "is checked on its own, then this page opens. Your settings are kept."
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Clear all"
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
        PSGProofClear();
        PSGTourSchedule();
        [[NSUserDefaults standardUserDefaults] synchronize];
        exit(0);
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

#pragma mark - Opened by itself

@implementation PRMDebug (PSGCompatibility)

+ (void)openCompatibilityReport {
    PSGCompatibilityViewController *page =
        [[PSGCompatibilityViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    [[PRMDebug frontController] presentViewController:
        [[UINavigationController alloc] initWithRootViewController:page] animated:YES completion:nil];
}

@end

#endif
