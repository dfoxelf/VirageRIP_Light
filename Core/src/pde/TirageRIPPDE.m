/*
 * TirageRIPPDE.m — the TirageRIP pane of the macOS print dialog.
 *
 * A Cocoa print dialog extension (PDEPlugIn / PDEPanel, PrintCore). Every
 * TirageRIP PPD names this bundle in *APDialogExtension; the print system
 * loads it when the dialog opens and hands it the printer's PPD and the
 * print settings. The pane takes over every option of the PPD group
 * "Tirage" (Paper Feed, Print Mode, Profile, Resolution, Extra Passes, Head
 * Direction, Dot Pattern), so the generic Printer Features pane only shows
 * the Advanced group.
 *
 * The Profile popup is rebuilt from the queue's profile folder every time
 * the pane is shown, so a profile installed a moment ago is offered without
 * relaunching the application. A profile the PPD lists is sent as that
 * choice; one the folder has but the PPD does not list yet goes out as the
 * custom value Custom.<keyword>, which the PPD declares and rastertotirage
 * accepts. A file the driver refused when it last checked the folder, and
 * that has not changed since, is listed dimmed with the reason. The chosen
 * profile is also remembered in the print settings, so presets and "last
 * used settings" bring it back.
 */

#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#import <cups/ppd.h>
#import <ctype.h>
#import <string.h>
#import <sys/stat.h>

static NSString *const kPanelKind      = @"com.richardboutwell.tiragerip.pde.panel";
static NSString *const kProfileSetting = @"com.richardboutwell.tiragerip.profile";
static NSString *const kProfileOption  = @"TirageCurveSet";
static NSString *const kNoneChoice     = @"None";
static NSString *const kDefaultRoot    = @"/Library/Printers/TirageRIP/Curves";
static NSString *const kSkippedList    = @".profiles-skipped";   /* TIRAGE_PROFILES_SKIPPED, tirage-ppd.h */
static const char *const kTirageGroup  = "Tirage";

#import <os/log.h>

/* Readable in Console and `log show` (NSLog arguments are redacted as
   <private>), filter on "TirageRIPPDE". */
static os_log_t TRLogHandle(void)
{
  static os_log_t handle;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ handle = os_log_create("com.richardboutwell.tiragerip", "pde"); });
  return handle;
}
#define TRLog(...) os_log_with_type(TRLogHandle(), OS_LOG_TYPE_DEFAULT, "TirageRIPPDE: %{public}s", \
				    [NSString stringWithFormat:__VA_ARGS__].UTF8String)

/* The driver's order of precedence for one base name with several extensions. */
static NSArray<NSString *> *ProfileExtensions(void)
{
  return @[ @"tcp", @"tiragecurves", @"quad" ];
}

static NSString *Str(const char *s)
{
  NSString *r = (s && *s) ? [NSString stringWithUTF8String:s] : nil;
  return r ?: @"";
}

/* The keyword the driver gives a profile file: tirage_curveset_sanitize_name
   in libtirage, byte for byte. A letter first (otherwise P is prepended),
   letters, digits, - and _ are kept, anything else becomes _, 40 at most. */
static NSString *KeywordForBaseName(NSString *base)
{
  const unsigned char *s = (const unsigned char *) [base UTF8String];
  char out[48];
  size_t n = 0;
  if (!s)
    s = (const unsigned char *) "";
  if (!isalpha(*s))
    out[n++] = 'P';
  for (; *s && n < 40; s++)
    out[n++] = (isalnum(*s) || *s == '-' || *s == '_') ? (char) *s : '_';
  out[n] = '\0';
  return Str(out);
}

/* A file's modification time as the skipped list records it (st_mtimespec,
   seconds.nanoseconds), or nil. */
static NSString *ModificationStamp(NSString *path)
{
  struct stat st;
  if (stat(path.fileSystemRepresentation, &st) != 0)
    return nil;
  return [NSString stringWithFormat:@"%lld.%09ld", (long long) st.st_mtimespec.tv_sec, (long) st.st_mtimespec.tv_nsec];
}

@interface TRProfileEntry : NSObject
@property (nonatomic, copy) NSString *keyword;   /* PPD choice / job option value */
@property (nonatomic, copy) NSString *text;      /* file base name, what the user sees */
@property (nonatomic, copy) NSString *file;      /* the folder's file for it, when the folder was read */
@property (nonatomic, copy) NSString *refusal;   /* why the driver refuses that file, or nil */
@property (nonatomic) BOOL listedInPPD;
@end
@implementation TRProfileEntry
@end

@interface TROptionRow : NSObject
@property (nonatomic, copy) NSString *keyword;   /* PPD option keyword, e.g. ColorModel */
@property (nonatomic, copy) NSString *text;      /* PPD option text, e.g. Print Mode */
@property (nonatomic, strong) NSPopUpButton *popup;
@end
@implementation TROptionRow
@end

@interface TirageRIPPDEPanel : NSObject <PDEPanel>
- (instancetype)initWithHost:(id<PDEPlugInCallbackProtocol>)host bundle:(NSBundle *)bundle;
@end

@implementation TirageRIPPDEPanel
{
  id<PDEPlugInCallbackProtocol> _host;
  NSBundle *_bundle;
  NSView *_view;
  NSMutableArray<TROptionRow *> *_rows;
  TROptionRow *_profileRow;
  NSTextField *_profileNote;
  NSArray<TRProfileEntry *> *_profiles;
  NSString *_profileDir;
  BOOL _folderReadable;
}

- (instancetype)initWithHost:(id<PDEPlugInCallbackProtocol>)host bundle:(NSBundle *)bundle
{
  if ((self = [super init]))
    {
      _host = host;
      _bundle = bundle;
      _rows = [NSMutableArray array];
      _profiles = @[];
    }
  return self;
}

- (ppd_file_t *)ppd
{
  return [_host ppdFile];
}

/* The options of the PPD group the driver writes for its own pane. */
- (NSArray<NSValue *> *)groupOptions
{
  NSMutableArray<NSValue *> *list = [NSMutableArray array];
  ppd_file_t *ppd = [self ppd];
  if (!ppd)
    return list;
  for (int g = 0; g < ppd->num_groups; g++)
    {
      ppd_group_t *grp = ppd->groups + g;
      if (strcmp(grp->name, kTirageGroup) != 0)
	continue;
      for (int i = 0; i < grp->num_options; i++)
	[list addObject:[NSValue valueWithPointer:grp->options + i]];
    }
  return list;
}

#pragma mark - Identity

- (NSString *)panelName
{
  return @"TirageRIP";
}

- (NSString *)panelKind
{
  return kPanelKind;
}

- (NSArray<NSString *> *)supportedPPDOptionKeys
{
  NSMutableArray<NSString *> *keys = [NSMutableArray array];
  for (NSValue *v in [self groupOptions])
    [keys addObject:Str(((ppd_option_t *) v.pointerValue)->keyword)];
  if (!keys.count)   /* no PPD in hand yet: the options every TirageRIP PPD puts in the group */
    [keys addObjectsFromArray:@[ @"InputSlot", @"ColorModel", kProfileOption, @"Resolution",
				 @"StpBandEnhancement", @"StpPrintingDirection", @"StpDitherAlgorithm", @"TirageStreaming" ]];
  if (![keys containsObject:kProfileOption])
    [keys addObject:kProfileOption];
  TRLog(@"claims %@", [keys componentsJoinedByString:@" "]);
  return keys;
}

#pragma mark - View

- (NSView *)panelView
{
  if (!_view)
    [self buildView];
  return _view;
}

- (void)buildView
{
  NSGridView *grid = [NSGridView gridViewWithNumberOfColumns:2 rows:0];
  grid.rowSpacing = 8;
  grid.columnSpacing = 10;
  grid.rowAlignment = NSGridRowAlignmentFirstBaseline;
  [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
  [grid columnAtIndex:1].xPlacement = NSGridCellPlacementLeading;

  [_rows removeAllObjects];
  _profileRow = nil;
  for (NSValue *v in [self groupOptions])
    {
      ppd_option_t *opt = (ppd_option_t *) v.pointerValue;
      TROptionRow *row = [TROptionRow new];
      row.keyword = Str(opt->keyword);
      row.text = opt->text[0] ? Str(opt->text) : row.keyword;
      NSTextField *label = [NSTextField labelWithString:[row.text stringByAppendingString:@":"]];
      NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 300, 25) pullsDown:NO];
      popup.identifier = row.keyword;
      popup.target = self;
      popup.action = @selector(popupChanged:);
      popup.translatesAutoresizingMaskIntoConstraints = NO;
      [popup.widthAnchor constraintEqualToConstant:300].active = YES;
      row.popup = popup;
      [_rows addObject:row];
      [grid addRowWithViews:@[ label, popup ]];
      if ([row.keyword isEqualToString:kProfileOption])
	{
	  _profileRow = row;
	  popup.autoenablesItems = NO;   /* the pane dims the profiles the driver refuses */
	  _profileNote = [NSTextField wrappingLabelWithString:@""];
	  _profileNote.identifier = @"TirageProfileNote";
	  _profileNote.font = [NSFont systemFontOfSize:[NSFont smallSystemFontSize]];
	  _profileNote.textColor = [NSColor secondaryLabelColor];
	  /* The pane's height is set when it is built; a note that grows after
	     that is cut short at three lines rather than squeezing the popups. */
	  _profileNote.maximumNumberOfLines = 3;
	  _profileNote.cell.truncatesLastVisibleLine = YES;
	  [_profileNote setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
						  forOrientation:NSLayoutConstraintOrientationVertical];
	  _profileNote.translatesAutoresizingMaskIntoConstraints = NO;
	  [_profileNote.widthAnchor constraintEqualToConstant:300].active = YES;
	  [grid addRowWithViews:@[ [NSGridCell emptyContentView], _profileNote ]];
	}
    }
  [self reloadProfiles];
  [self populateRows];

  NSSize fit = grid.fittingSize;
  CGFloat width = MAX(fit.width, 440) + 40, height = fit.height + 32;
  NSView *container = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, height)];
  grid.frame = NSMakeRect(20, 16, width - 40, fit.height);
  grid.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
  [container addSubview:grid];
  _view = container;
  TRLog(@"view %@ with %lu rows", NSStringFromRect(container.frame), (unsigned long) _rows.count);
}

- (void)populateRows
{
  ppd_file_t *ppd = [self ppd];
  for (TROptionRow *row in _rows)
    {
      if (row == _profileRow)
	{
	  [self populateProfileRow];
	  continue;
	}
      ppd_option_t *opt = ppd ? ppdFindOption(ppd, row.keyword.UTF8String) : NULL;
      [row.popup removeAllItems];
      if (!opt)
	continue;
      for (int i = 0; i < opt->num_choices; i++)
	{
	  ppd_choice_t *c = opt->choices + i;
	  NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:(c->text[0] ? Str(c->text) : Str(c->choice))
							action:NULL keyEquivalent:@""];
	  item.representedObject = Str(c->choice);
	  [row.popup.menu addItem:item];
	}
      [self syncRow:row];
    }
}

- (BOOL)selectKeyword:(NSString *)keyword inPopup:(NSPopUpButton *)popup
{
  if (!keyword)
    return NO;
  NSInteger n = popup.numberOfItems;
  for (NSInteger i = 0; i < n; i++)
    if ([[popup itemAtIndex:i].representedObject isEqual:keyword])
      {
	[popup selectItemAtIndex:i];
	return YES;
      }
  return NO;
}

- (void)syncRow:(TROptionRow *)row
{
  ppd_file_t *ppd = [self ppd];
  ppd_choice_t *m = ppd ? ppdFindMarkedChoice(ppd, row.keyword.UTF8String) : NULL;
  ppd_option_t *opt = ppd ? ppdFindOption(ppd, row.keyword.UTF8String) : NULL;
  NSString *want = m ? Str(m->choice) : (opt ? Str(opt->defchoice) : nil);
  [self selectKeyword:want inPopup:row.popup];
}

#pragma mark - Profiles

- (void)reloadProfiles
{
  ppd_file_t *ppd = [self ppd];
  ppd_attr_t *rootAttr = ppd ? ppdFindAttr(ppd, "TirageCurvesRoot", NULL) : NULL;
  ppd_attr_t *queueAttr = ppd ? ppdFindAttr(ppd, "TirageQueue", NULL) : NULL;
  NSString *root = (rootAttr && rootAttr->value[0]) ? Str(rootAttr->value) : kDefaultRoot;
  NSString *queue = (queueAttr && queueAttr->value[0]) ? Str(queueAttr->value) : nil;
  if (!queue)
    {
      PMPrinter printer = [_host PMPrinter];
      CFStringRef pid = printer ? PMPrinterGetID(printer) : NULL;
      if (pid)
	queue = (__bridge NSString *) pid;
    }
  _profileDir = queue ? [root stringByAppendingPathComponent:queue] : nil;

  NSMutableDictionary<NSString *, TRProfileEntry *> *byKeyword = [NSMutableDictionary dictionary];
  ppd_option_t *opt = ppd ? ppdFindOption(ppd, kProfileOption.UTF8String) : NULL;
  if (opt)
    for (int i = 0; i < opt->num_choices; i++)
      {
	ppd_choice_t *c = opt->choices + i;
	if (!strcmp(c->choice, "None") || !strcmp(c->choice, "Custom"))
	  continue;
	TRProfileEntry *e = [TRProfileEntry new];
	e.keyword = Str(c->choice);
	e.text = c->text[0] ? Str(c->text) : e.keyword;
	e.listedInPPD = YES;
	byKeyword[e.keyword] = e;
      }

  /* The folder is the truth: files the PPD does not list yet are offered
     (sent as Custom.<keyword>), files that are gone are dropped. When the
     folder cannot be read, the PPD's list stands. */
  _folderReadable = NO;
  if (_profileDir)
    {
      NSError *err = nil;
      NSArray<NSString *> *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:_profileDir error:&err];
      if (names)
	{
	  NSArray<NSString *> *exts = ProfileExtensions();
	  NSMutableDictionary<NSString *, NSNumber *> *rank = [NSMutableDictionary dictionary];
	  _folderReadable = YES;
	  for (NSString *name in names)
	    {
	      if ([name hasPrefix:@"."])
		continue;
	      NSUInteger x = [exts indexOfObjectPassingTest:^BOOL(NSString *ext, NSUInteger i, BOOL *stop) {
		return [name.pathExtension caseInsensitiveCompare:ext] == NSOrderedSame;
	      }];
	      if (x == NSNotFound)
		continue;
	      /* Several files can share a keyword. The one that counts is the
		 one the driver loads for it (tirage_profile_locate): a file
		 named exactly like the keyword first, then .tcp, .tiragecurves,
		 .quad. */
	      NSString *base = name.stringByDeletingPathExtension;
	      NSString *kw = KeywordForBaseName(base);
	      NSUInteger r = ([base isEqualToString:kw] ? 0 : exts.count) + x;
	      if (rank[kw] && rank[kw].unsignedIntegerValue <= r)
		continue;
	      rank[kw] = @(r);
	      TRProfileEntry *e = byKeyword[kw];
	      if (!e)
		{
		  e = [TRProfileEntry new];
		  e.keyword = kw;
		  e.listedInPPD = NO;
		  byKeyword[kw] = e;
		}
	      e.text = base;
	      e.file = name;
	    }
	  for (NSString *kw in byKeyword.allKeys)
	    if (!rank[kw])
	      [byKeyword removeObjectForKey:kw];
	  [self applyRefusals:byKeyword.allValues];
	}
      else
	TRLog(@"cannot list %@: %@", _profileDir, err.localizedDescription);
    }
  _profiles = [byKeyword.allValues sortedArrayUsingComparator:^NSComparisonResult(TRProfileEntry *a, TRProfileEntry *b) {
    return [a.text localizedCaseInsensitiveCompare:b.text];
  }];
  TRLog(@"%lu profiles for the popup, folder %@ %@", (unsigned long) _profiles.count, _profileDir ?: @"(none)",
	_folderReadable ? @"read" : @"not read (PPD list used)");
}

/* The driver's verdicts from the last refresh of the queue's PPD: tirage-queue
   lists the files it left out, each with its modification time then and the
   reason. A file that still has that time is one the driver refuses; one
   added or changed since has not been checked yet and is offered, since the
   filter checks it again when it prints. No list (a folder no refresh of this
   version has seen) refuses nothing. */
- (void)applyRefusals:(NSArray<TRProfileEntry *> *)entries
{
  NSData *data = [NSData dataWithContentsOfFile:[_profileDir stringByAppendingPathComponent:kSkippedList]];
  NSString *list = data ? ([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
			   ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding]) : nil;
  NSMutableDictionary<NSString *, NSArray<NSString *> *> *skipped = [NSMutableDictionary dictionary];
  for (NSString *line in [list componentsSeparatedByString:@"\n"])
    {
      NSArray<NSString *> *f = [line componentsSeparatedByString:@"\t"];
      if (f.count == 3)
	skipped[f[0].precomposedStringWithCanonicalMapping] = f;
    }
  NSMutableArray<NSString *> *refused = [NSMutableArray array];
  for (TRProfileEntry *e in entries)
    {
      NSArray<NSString *> *f = e.file ? skipped[e.file.precomposedStringWithCanonicalMapping] : nil;
      NSString *now = f ? ModificationStamp([_profileDir stringByAppendingPathComponent:e.file]) : nil;
      e.refusal = [now isEqualToString:f[1]] ? (f[2].length ? f[2] : @"the driver cannot use this file") : nil;
      if (e.refusal)
	[refused addObject:e.file];
    }
  if (refused.count)
    TRLog(@"dimmed, refused by the driver: %@", [refused componentsJoinedByString:@", "]);
}

- (TRProfileEntry *)entryForKeyword:(NSString *)keyword
{
  for (TRProfileEntry *e in _profiles)
    if ([e.keyword isEqualToString:keyword])
      return e;
  return nil;
}

- (NSString *)rememberedProfileKeyword
{
  PMPrintSettings settings = [_host printSettings];
  CFTypeRef value = NULL;
  if (!settings)
    return nil;
  if (PMPrintSettingsGetValue(settings, (__bridge CFStringRef) kProfileSetting, &value) != noErr || !value)
    return nil;
  if (CFGetTypeID(value) != CFStringGetTypeID())
    return nil;
  return [(__bridge NSString *) value copy];
}

- (void)rememberProfileKeyword:(NSString *)keyword
{
  PMPrintSettings settings = [_host printSettings];
  if (settings)
    PMPrintSettingsSetValue(settings, (__bridge CFStringRef) kProfileSetting, (__bridge CFStringRef) keyword, false);
}

/* The profile to show: the remembered choice when it is still available,
   else the PPD's marked choice, else None. */
- (NSString *)currentProfileKeyword
{
  NSString *remembered = [self rememberedProfileKeyword];
  if (remembered && ([remembered isEqualToString:kNoneChoice] || [self entryForKeyword:remembered]))
    return remembered;
  ppd_file_t *ppd = [self ppd];
  ppd_choice_t *m = ppd ? ppdFindMarkedChoice(ppd, kProfileOption.UTF8String) : NULL;
  if (m && !strcmp(m->choice, "Custom"))
    {
      ppd_coption_t *co = ppdFindCustomOption(ppd, kProfileOption.UTF8String);
      ppd_cparam_t *p = co ? ppdFirstCustomParam(co) : NULL;
      if (p && p->type == PPD_CUSTOM_STRING && p->current.custom_string)
	return Str(p->current.custom_string);
    }
  else if (m)
    return Str(m->choice);
  return kNoneChoice;
}

- (void)populateProfileRow
{
  NSPopUpButton *popup = _profileRow.popup;
  if (!popup)
    return;
  [popup removeAllItems];
  NSMenuItem *none = [[NSMenuItem alloc] initWithTitle:@"None" action:NULL keyEquivalent:@""];
  none.representedObject = kNoneChoice;
  [popup.menu addItem:none];
  for (TRProfileEntry *e in _profiles)
    {
      NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:e.text action:NULL keyEquivalent:@""];
      item.representedObject = e.keyword;
      /* A refused file stays in the list, dimmed, with the reason as its
	 tooltip, so the popup still matches the folder. */
      item.enabled = !e.refusal;
      item.toolTip = e.refusal;
      [popup.menu addItem:item];
    }
  /* A refused profile can still arrive selected (remembered, or from a
     preset); it is shown as it is and the note says why it will not print,
     rather than switching silently to another profile. */
  if (![self selectKeyword:[self currentProfileKeyword] inPopup:popup])
    [popup selectItemAtIndex:0];
  [self updateProfileNote];
}

- (void)updateProfileNote
{
  if (!_profileNote)
    return;
  unsigned long n = (unsigned long) _profiles.count;
  NSString *plural = n == 1 ? @"" : @"s";
  NSMutableArray<TRProfileEntry *> *refused = [NSMutableArray array];
  for (TRProfileEntry *e in _profiles)
    if (e.refusal)
      [refused addObject:e];
  TRProfileEntry *chosen = [self entryForKeyword:_profileRow.popup.selectedItem.representedObject];
  NSString *note = _folderReadable ? [NSString stringWithFormat:@"%lu profile%@ in %@", n, plural, _profileDir]
				   : [NSString stringWithFormat:@"%lu profile%@ (from the printer's PPD)", n, plural];
  if (chosen.refusal)
    note = [NSString stringWithFormat:@"The driver refuses %@: %@. Choose another profile.", chosen.text, chosen.refusal];
  else if (refused.count == 1)
    note = [note stringByAppendingFormat:@". The driver refuses %@: %@", refused[0].text, refused[0].refusal];
  else if (refused.count > 1)
    note = [note stringByAppendingFormat:@". The driver refuses %lu of them (dimmed); point at one to see why",
		 (unsigned long) refused.count];
  _profileNote.stringValue = note;
}

#pragma mark - Changes

- (void)popupChanged:(NSPopUpButton *)sender
{
  TROptionRow *row = nil;
  for (TROptionRow *r in _rows)
    if (r.popup == sender)
      {
	row = r;
	break;
      }
  NSString *keyword = sender.selectedItem.representedObject;
  if (!row || !keyword)
    return;
  if (row == _profileRow)
    [self applyProfile:keyword];
  else
    [self applyOption:row choice:keyword];
}

- (void)applyOption:(TROptionRow *)row choice:(NSString *)choice
{
  ppd_file_t *ppd = [self ppd];
  if (![_host willChangePPDOptionKeyValue:row.keyword ppdChoice:choice])
    {
      [self syncRow:row];
      return;
    }
  if (ppd && ppdMarkOption(ppd, row.keyword.UTF8String, choice.UTF8String))
    TRLog(@"%@=%@ conflicts with another option", row.keyword, choice);
}

/* A profile the PPD lists is a plain choice; one the folder has but the PPD
   does not list yet goes out as Custom.<keyword>. */
- (NSString *)ppdChoiceForProfile:(NSString *)keyword listed:(BOOL *)listed
{
  ppd_file_t *ppd = [self ppd];
  ppd_option_t *opt = ppd ? ppdFindOption(ppd, kProfileOption.UTF8String) : NULL;
  BOOL known = [keyword isEqualToString:kNoneChoice] || (opt && ppdFindChoice(opt, keyword.UTF8String) != NULL);
  if (listed)
    *listed = known;
  return known ? keyword : [@"Custom." stringByAppendingString:keyword];
}

- (void)applyProfile:(NSString *)keyword
{
  TRProfileEntry *refused = [self entryForKeyword:keyword];
  if (refused.refusal)
    {
      /* Its menu item is dimmed; should anything still select it, nothing
	 goes to the host and the popup goes back. */
      TRLog(@"%@=%@ not applied: the driver refuses %@", kProfileOption, keyword, refused.file);
      [self populateProfileRow];
      if (_profileNote)
	_profileNote.stringValue = [NSString stringWithFormat:@"The driver refuses %@: %@", refused.text, refused.refusal];
      return;
    }
  BOOL listed = NO;
  NSString *choice = [self ppdChoiceForProfile:keyword listed:&listed];
  BOOL ok = [_host willChangePPDOptionKeyValue:kProfileOption ppdChoice:choice];
  TRLog(@"%@=%@%@: host %@", kProfileOption, choice, listed ? @"" : @" (not in the PPD yet, offered as a custom value)",
	ok ? @"accepted" : @"declined");
  if (!ok)
    {
      /* The host keeps the option's state on the application side and did
	 not take this value; showing it selected would print something
	 else. Put the popup back and say what happened. */
      TRProfileEntry *e = [self entryForKeyword:keyword];
      [self populateProfileRow];
      if (_profileNote)
	_profileNote.stringValue = listed
	  ? [NSString stringWithFormat:@"%@ was not accepted by the print system.", e.text ?: keyword]
	  : [NSString stringWithFormat:@"%@ was added after this dialog opened. Close and reopen the dialog to use it.", e.text ?: keyword];
      return;
    }
  ppd_file_t *ppd = [self ppd];
  if (ppd)
    ppdMarkOption(ppd, kProfileOption.UTF8String, choice.UTF8String);
  [self rememberProfileKeyword:keyword];
}

#pragma mark - PDEPanel lifecycle

- (void)willShow
{
  TRLog(@"willShow (ppd=%p)", [self ppd]);
  if (!_view)
    [self buildView];
  else
    {
      [self reloadProfiles];
      [self populateRows];
    }
}

- (BOOL)shouldHide
{
  return YES;
}

- (BOOL)shouldPrint
{
  return YES;
}

- (BOOL)shouldShowHelp
{
  return YES;
}

- (void)printWindowWillClose:(BOOL)userCanceled
{
  (void) userCanceled;
}

- (BOOL)restoreValuesAndReturnError:(NSError **)error
{
  (void) error;
  if (!_view)
    [self buildView];
  else
    {
      [self reloadProfiles];
      [self populateRows];
    }
  return YES;
}

- (BOOL)saveValuesAndReturnError:(NSError **)error
{
  (void) error;
  ppd_file_t *ppd = [self ppd];
  for (TROptionRow *row in _rows)
    {
      NSString *keyword = row.popup.selectedItem.representedObject;
      if (!keyword)
	continue;
      if (row == _profileRow)
	{
	  NSString *choice = [self ppdChoiceForProfile:keyword listed:NULL];
	  if (ppd)
	    ppdMarkOption(ppd, kProfileOption.UTF8String, choice.UTF8String);
	  [self rememberProfileKeyword:keyword];
	}
      else if (ppd)
	ppdMarkOption(ppd, row.keyword.UTF8String, keyword.UTF8String);
    }
  TRLog(@"saved %@", [self summaryInfo]);
  return YES;
}

- (void)PPDOptionKeyValueDidChange:(NSString *)option ppdChoice:(NSString *)choice
{
  for (TROptionRow *row in _rows)
    {
      if (![row.keyword isEqualToString:option])
	continue;
      NSString *keyword = choice;
      if (row == _profileRow && [choice hasPrefix:@"Custom."])
	keyword = [choice substringFromIndex:7];
      if (![self selectKeyword:keyword inPopup:row.popup] && row == _profileRow)
	[row.popup selectItemAtIndex:0];
      if (row == _profileRow)
	{
	  [self rememberProfileKeyword:row.popup.selectedItem.representedObject ?: kNoneChoice];
	  [self updateProfileNote];
	}
    }
}

- (NSDictionary<NSString *, NSString *> *)summaryInfo
{
  NSMutableDictionary<NSString *, NSString *> *info = [NSMutableDictionary dictionary];
  for (TROptionRow *row in _rows)
    {
      NSString *title = row.popup.selectedItem.title;
      if (title)
	info[row.text] = title;
    }
  return info;
}

@end

@interface TirageRIPPDEPlugIn : NSObject <PDEPlugIn>
@end

@implementation TirageRIPPDEPlugIn
{
  NSBundle *_bundle;
}

- (instancetype)initWithBundle:(NSBundle *)theBundle
{
  if ((self = [super init]))
    {
      _bundle = theBundle;
      TRLog(@"loaded %@ from %@ in %@", theBundle.infoDictionary[@"CFBundleShortVersionString"], theBundle.bundlePath,
	    [NSProcessInfo processInfo].processName);
    }
  return self;
}

- (NSArray<id<PDEPanel>> *)PDEPanelsForType:(NSString *)pdeType withHostInfo:(id<PDEPlugInCallbackProtocol>)host
{
  BOOL pageSetup = [pdeType isEqualToString:(__bridge NSString *) kGeneralPageSetupDialogTypeIDStr];
  ppd_file_t *ppd = [host ppdFile];
  ppd_attr_t *driver = ppd ? ppdFindAttr(ppd, "TirageDriverId", NULL) : NULL;
  ppd_attr_t *queue = ppd ? ppdFindAttr(ppd, "TirageQueue", NULL) : NULL;
  TRLog(@"PDEPanelsForType %@%@: ppd=%p driver=%s queue=%s host=%@", pdeType, pageSetup ? @" (page setup)" : @"",
	ppd, driver ? driver->value : "-", queue ? queue->value : "-", NSStringFromClass([(NSObject *) host class]));
  if (pageSetup)
    return @[];
  /* The PPD named this bundle, so this is a TirageRIP queue; a missing PPD
     pointer at this point is handled by the panel (it reads it when shown). */
  return @[ [[TirageRIPPDEPanel alloc] initWithHost:host bundle:_bundle] ];
}

@end
