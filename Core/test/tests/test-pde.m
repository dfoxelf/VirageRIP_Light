/* test-pde.m — loads the TirageRIP print dialog extension the way the print
   system does, with a stand-in host, against a PPD generated for a temporary
   profile folder, and checks the Profile popup, the PPD marks, the remembered
   setting and the dimming of the files the driver refuses (the skipped list
   tirage-genppd --skipped writes as tirage-queue does). Usage:
   test-pde PLUGIN.plugin tirage-genppd FIXTURES */

#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#import <cups/ppd.h>
#import <sys/stat.h>

static int fails = 0;
#define CHECK(cond, ...) do { if (!(cond)) { fails++; fprintf(stderr, "FAIL %s:%d: ", __FILE__, __LINE__); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); } } while (0)

@interface StandInHost : NSObject <PDEPlugInCallbackProtocol>
@property (nonatomic) ppd_file_t *ppd;
@property (nonatomic) PMPrintSettings settings;
@property (nonatomic, strong) NSMutableArray<NSString *> *changes;
@end

@implementation StandInHost
- (PMPrintSession)printSession { return NULL; }
- (PMPrintSettings)printSettings { return _settings; }
- (PMPageFormat)pageFormat { return NULL; }
- (PMPrinter)PMPrinter { return NULL; }
- (struct ppd_file_s *)ppdFile { return _ppd; }
- (BOOL)willChangePPDOptionKeyValue:(NSString *)option ppdChoice:(NSString *)choice
{
  [_changes addObject:[NSString stringWithFormat:@"%@=%@", option, choice]];
  return YES;
}
@end

static NSView *FindView(NSView *view, NSString *ident, Class cls)
{
  if ([view isKindOfClass:cls] && [view.identifier isEqualToString:ident])
    return view;
  for (NSView *sub in view.subviews)
    {
      NSView *v = FindView(sub, ident, cls);
      if (v)
	return v;
    }
  return nil;
}

static NSPopUpButton *FindPopup(NSView *view, NSString *ident)
{
  return (NSPopUpButton *) FindView(view, ident, [NSPopUpButton class]);
}

static void Choose(NSPopUpButton *popup, NSString *title)
{
  [popup selectItemWithTitle:title];
  [NSApp sendAction:popup.action to:popup.target from:popup];
}

static NSString *Marked(ppd_file_t *ppd, const char *keyword)
{
  ppd_choice_t *c = ppdFindMarkedChoice(ppd, keyword);
  return c ? [NSString stringWithUTF8String:c->choice] : @"(none)";
}

/* st_mtimespec as seconds.nanoseconds, the skipped list's time field. */
static NSString *Stamp(NSString *path)
{
  struct stat st;
  if (stat(path.fileSystemRepresentation, &st) != 0)
    return @"(no file)";
  return [NSString stringWithFormat:@"%lld.%09ld", (long long) st.st_mtimespec.tv_sec, (long) st.st_mtimespec.tv_nsec];
}

/* The skipped list as file name -> its three fields. */
static NSDictionary<NSString *, NSArray<NSString *> *> *ReadSkipped(NSString *path)
{
  NSMutableDictionary<NSString *, NSArray<NSString *> *> *list = [NSMutableDictionary dictionary];
  NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
  for (NSString *line in [text componentsSeparatedByString:@"\n"])
    {
      NSArray<NSString *> *f = [line componentsSeparatedByString:@"\t"];
      if (line.length)
	list[f[0]] = f;
    }
  return list;
}

int main(int argc, char **argv)
{
  if (argc < 4)
    {
      fputs("usage: test-pde PLUGIN.plugin tirage-genppd FIXTURES\n", stderr);
      return 2;
    }
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *plugin = [NSString stringWithUTF8String:argv[1]];
      NSString *genppd = [NSString stringWithUTF8String:argv[2]];
      NSString *fixtures = [NSString stringWithUTF8String:argv[3]];
      NSFileManager *fm = [NSFileManager defaultManager];
      NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"tirage-pde-%d", getpid()]];
      NSString *dir = [tmp stringByAppendingPathComponent:@"TestQ"];
      NSString *gray = [fixtures stringByAppendingPathComponent:@"v2-gray.tcp"];
      NSString *newCurve = [dir stringByAppendingPathComponent:@"New Curve.quad"];
      NSString *twinTcp = [dir stringByAppendingPathComponent:@"Twin Name.tcp"];
      NSString *twinQuad = [dir stringByAppendingPathComponent:@"Twin_Name.quad"];
      NSString *skippedPath = [dir stringByAppendingPathComponent:@".profiles-skipped"];
      [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
      CHECK([fm copyItemAtPath:gray toPath:[dir stringByAppendingPathComponent:@"Fixture Gray.tcp"] error:NULL], "copy fixture");
      [@"not a quad\n" writeToFile:newCurve atomically:YES encoding:NSUTF8StringEncoding error:NULL];
      /* Two files with one keyword, Twin_Name: the driver loads the one named
         exactly like it, the broken .quad, not the good .tcp. */
      CHECK([fm copyItemAtPath:gray toPath:twinTcp error:NULL], "copy fixture");
      [@"not a quad either\n" writeToFile:twinQuad atomically:YES encoding:NSUTF8StringEncoding error:NULL];

      NSString *ppdPath = [tmp stringByAppendingPathComponent:@"TestQ.ppd"];
      NSString *cmd = [NSString stringWithFormat:@"'%@' --driver escp2-p800 --queue TestQ --curves-root '%@' --pde '%@' --output '%@' --skipped '%@' 2>/dev/null",
		       genppd, tmp, plugin, ppdPath, skippedPath];
      CHECK(system(cmd.UTF8String) == 0, "tirage-genppd failed");
      ppd_file_t *ppd = ppdOpenFile(ppdPath.UTF8String);
      CHECK(ppd != NULL, "PPD did not open");
      if (!ppd)
	return 1;
      ppdMarkDefaults(ppd);
      ppd_attr_t *ext = ppdFindAttr(ppd, "APDialogExtension", NULL);
      CHECK(ext && !strcmp(ext->value, plugin.UTF8String), "APDialogExtension names the plugin: %s", ext ? ext->value : "(missing)");
      ppd_option_t *opt = ppdFindOption(ppd, "TirageCurveSet");
      CHECK(opt && ppdFindChoice(opt, "Fixture_Gray"), "the linted fixture is a PPD choice");
      CHECK(opt && !ppdFindChoice(opt, "New_Curve"), "the unlintable file is not a PPD choice");
      CHECK(opt && !ppdFindChoice(opt, "Twin_Name"), "a good .tcp does not stand in for the refused file the driver loads");

      /* the skipped list names each refused file with its time and the reason */
      NSDictionary<NSString *, NSArray<NSString *> *> *skipped = ReadSkipped(skippedPath);
      NSArray<NSString *> *entry = skipped[@"New Curve.quad"];
      CHECK(skipped.count == 2, "two files in the skipped list (%s)", [skipped.allKeys componentsJoinedByString:@"|"].UTF8String);
      CHECK(entry.count == 3 && [entry[1] isEqualToString:Stamp(newCurve)] && [entry[2] containsString:@"not a .quad curve file"],
	    "New Curve.quad listed with its time and the reason (%s)", [entry componentsJoinedByString:@"|"].UTF8String);
      CHECK(skipped[@"Twin_Name.quad"] && !skipped[@"Twin Name.tcp"], "the file listed for Twin_Name is the one the driver loads");

      StandInHost *host = [StandInHost new];
      host.ppd = ppd;
      host.changes = [NSMutableArray array];
      PMPrintSettings settings = NULL;
      CHECK(PMCreatePrintSettings(&settings) == noErr && settings, "print settings");
      host.settings = settings;

      NSBundle *bundle = [NSBundle bundleWithPath:plugin];
      CHECK(bundle && [bundle load], "plugin bundle loads");
      Class cls = bundle.principalClass;
      CHECK(cls != Nil, "principal class");
      id<PDEPlugIn> plug = [[cls alloc] initWithBundle:bundle];
      CHECK(plug != nil, "initWithBundle:");
      NSArray *pageSetup = [plug PDEPanelsForType:(__bridge NSString *) kGeneralPageSetupDialogTypeIDStr withHostInfo:host];
      CHECK(pageSetup.count == 0, "no pane in page setup");
      NSArray<id<PDEPanel>> *panels = [plug PDEPanelsForType:(__bridge NSString *) kGeneralPrintDialogTypeIDStr withHostInfo:host];
      CHECK(panels.count == 1, "one pane in the print dialog (got %lu)", (unsigned long) panels.count);
      if (panels.count != 1)
	return 1;
      id<PDEPanel> panel = panels[0];
      CHECK([[panel panelName] isEqualToString:@"TirageRIP"], "panel name");
      NSArray *keys = [panel supportedPPDOptionKeys];
      CHECK([keys containsObject:@"TirageCurveSet"] && [keys containsObject:@"ColorModel"] && [keys containsObject:@"Resolution"],
	    "claims the TirageRIP group's options (%s)", [keys componentsJoinedByString:@","].UTF8String);
      CHECK(![keys containsObject:@"StpPlatenGap"], "leaves the Advanced group alone");

      NSView *view = [panel panelView];
      CHECK(view != nil && view.frame.size.height > 100, "view built (%g x %g)", view.frame.size.width, view.frame.size.height);
      [panel willShow];
      NSError *err = nil;
      CHECK([panel restoreValuesAndReturnError:&err], "restoreValues");
      NSPopUpButton *profile = FindPopup(view, @"TirageCurveSet");
      NSPopUpButton *mode = FindPopup(view, @"ColorModel");
      NSTextField *note = (NSTextField *) FindView(view, @"TirageProfileNote", [NSTextField class]);
      CHECK(profile != nil && mode != nil && note != nil, "popups and note found");
      if (!profile || !mode || !note)
	return 1;
      NSArray *titles = profile.itemTitles;
      CHECK([titles containsObject:@"None"] && [titles containsObject:@"Fixture Gray"] && [titles containsObject:@"New Curve"],
	    "profile popup lists None, the PPD profile and the refused file (%s)", [titles componentsJoinedByString:@"|"].UTF8String);
      NSMenuItem *dimmed = [profile itemWithTitle:@"New Curve"];
      CHECK(dimmed && !dimmed.enabled && [dimmed.toolTip containsString:@"not a .quad curve file"],
	    "the refused file is dimmed with the reason as its tooltip (enabled %d, tooltip %s)", dimmed.enabled, dimmed.toolTip.UTF8String);
      CHECK([profile itemWithTitle:@"None"].enabled && [profile itemWithTitle:@"Fixture Gray"].enabled, "the other profiles can be chosen");
      CHECK([titles containsObject:@"Twin_Name"] && ![titles containsObject:@"Twin Name"] && ![profile itemWithTitle:@"Twin_Name"].enabled,
	    "one entry per keyword, for the file the driver loads, dimmed (%s)", [titles componentsJoinedByString:@"|"].UTF8String);
      CHECK([note.stringValue containsString:@"The driver refuses 2 of them"], "the note counts the dimmed profiles (%s)", note.stringValue.UTF8String);

      /* with one refused file the note gives its reason */
      [fm removeItemAtPath:twinTcp error:NULL];
      [fm removeItemAtPath:twinQuad error:NULL];
      [panel willShow];
      profile = FindPopup(view, @"TirageCurveSet");
      CHECK([note.stringValue containsString:@"The driver refuses New Curve: not a .quad curve file"], "the note gives the reason (%s)",
	    note.stringValue.UTF8String);

      Choose(profile, @"Fixture Gray");
      CHECK([Marked(ppd, "TirageCurveSet") isEqualToString:@"Fixture_Gray"], "listed profile marked as its choice (%s)", Marked(ppd, "TirageCurveSet").UTF8String);
      CHECK([host.changes containsObject:@"TirageCurveSet=Fixture_Gray"], "host told about the change");

      /* a dimmed profile cannot be applied: nothing reaches the host, the popup goes back */
      [host.changes removeAllObjects];
      Choose(profile, @"New Curve");
      CHECK(host.changes.count == 0, "nothing sent for the refused file (%s)", [host.changes componentsJoinedByString:@","].UTF8String);
      CHECK([Marked(ppd, "TirageCurveSet") isEqualToString:@"Fixture_Gray"], "mark unchanged (%s)", Marked(ppd, "TirageCurveSet").UTF8String);
      CHECK([profile.selectedItem.title isEqualToString:@"Fixture Gray"], "popup back on the previous profile (%s)", profile.selectedItem.title.UTF8String);
      CHECK([note.stringValue hasPrefix:@"The driver refuses New Curve:"], "the note says why (%s)", note.stringValue.UTF8String);

      /* changed since the driver checked it: not checked yet, so offered and sent as a custom value */
      [@"not a quad, edited\n" writeToFile:newCurve atomically:NO encoding:NSUTF8StringEncoding error:NULL];
      [fm setAttributes:@{ NSFileModificationDate : [NSDate dateWithTimeIntervalSinceNow:5] } ofItemAtPath:newCurve error:NULL];
      [panel willShow];
      profile = FindPopup(view, @"TirageCurveSet");
      CHECK([profile itemWithTitle:@"New Curve"].enabled, "a file changed since the check is offered");
      CHECK([note.stringValue hasPrefix:@"2 profiles in "] && ![note.stringValue containsString:@"refuses"], "nothing refused in the note (%s)",
	    note.stringValue.UTF8String);

      Choose(profile, @"New Curve");
      CHECK([Marked(ppd, "TirageCurveSet") isEqualToString:@"Custom"], "folder-only profile marked as the custom choice (%s)", Marked(ppd, "TirageCurveSet").UTF8String);
      ppd_coption_t *co = ppdFindCustomOption(ppd, "TirageCurveSet");
      ppd_cparam_t *cp = co ? ppdFirstCustomParam(co) : NULL;
      CHECK(cp && cp->current.custom_string && !strcmp(cp->current.custom_string, "New_Curve"),
	    "custom value is the keyword (%s)", cp && cp->current.custom_string ? cp->current.custom_string : "(none)");
      CHECK([host.changes containsObject:@"TirageCurveSet=Custom.New_Curve"], "host told about the custom value");
      CFTypeRef remembered = NULL;
      CHECK(PMPrintSettingsGetValue(settings, CFSTR("com.richardboutwell.tiragerip.profile"), &remembered) == noErr && remembered
	    && CFGetTypeID(remembered) == CFStringGetTypeID() && [(__bridge NSString *) remembered isEqualToString:@"New_Curve"],
	    "profile remembered in the print settings");
      NSDictionary *summary = [panel summaryInfo];
      CHECK([summary[@"Profile"] isEqualToString:@"New Curve"], "summary shows the profile (%s)", [summary[@"Profile"] UTF8String]);
      CHECK([panel saveValuesAndReturnError:&err], "saveValues");
      CHECK([Marked(ppd, "TirageCurveSet") isEqualToString:@"Custom"], "save keeps the custom mark");

      /* another option of the group, and a change made from outside */
      NSInteger gray8 = -1;
      for (NSInteger i = 0; i < mode.numberOfItems; i++)
	if ([[mode itemAtIndex:i].representedObject isEqual:@"TirageGray8"])
	  gray8 = i;
      CHECK(gray8 >= 0, "Print Mode popup carries the PPD choices");
      [mode selectItemAtIndex:gray8];
      [NSApp sendAction:mode.action to:mode.target from:mode];
      CHECK([Marked(ppd, "ColorModel") isEqualToString:@"TirageGray8"], "Print Mode marked (%s)", Marked(ppd, "ColorModel").UTF8String);
      [panel PPDOptionKeyValueDidChange:@"ColorModel" ppdChoice:@"TirageCMYK16"];
      CHECK([mode.selectedItem.representedObject isEqual:@"TirageCMYK16"], "external change reflected in the popup");

      /* a file that arrives while the dialog is open shows on the next willShow,
         and the remembered profile survives the rebuild */
      [fm copyItemAtPath:gray toPath:[dir stringByAppendingPathComponent:@"Later.tcp"] error:NULL];
      [panel willShow];
      profile = FindPopup(view, @"TirageCurveSet");
      CHECK([profile.itemTitles containsObject:@"Later"] && [profile itemWithTitle:@"Later"].enabled, "new file listed on the next show");
      CHECK([profile.selectedItem.title isEqualToString:@"New Curve"], "selection kept across the rebuild (%s)", profile.selectedItem.title.UTF8String);

      /* the folder is checked again and the driver still refuses the remembered
         profile: it stays selected, dimmed, and the note says it will not print */
      CHECK(system(cmd.UTF8String) == 0, "tirage-genppd again");
      [panel willShow];
      profile = FindPopup(view, @"TirageCurveSet");
      CHECK([profile.selectedItem.title isEqualToString:@"New Curve"] && !profile.selectedItem.enabled,
	    "a refused remembered profile stays selected, dimmed (%s)", profile.selectedItem.title.UTF8String);
      CHECK([note.stringValue hasPrefix:@"The driver refuses New Curve:"] && [note.stringValue hasSuffix:@"Choose another profile."],
	    "the note says the selected profile will not print (%s)", note.stringValue.UTF8String);
      CHECK([profile itemWithTitle:@"Later"].enabled, "a profile the driver accepts stays selectable");

      /* no list (a folder no refresh of this version has checked): nothing is dimmed */
      [fm removeItemAtPath:skippedPath error:NULL];
      [panel willShow];
      profile = FindPopup(view, @"TirageCurveSet");
      CHECK([profile itemWithTitle:@"New Curve"].enabled, "without a skipped list every file is offered");

      /* a deleted file leaves the popup; its remembered name falls back to None */
      [fm removeItemAtPath:newCurve error:NULL];
      [panel willShow];
      profile = FindPopup(view, @"TirageCurveSet");
      CHECK(![profile.itemTitles containsObject:@"New Curve"], "deleted file dropped");
      CHECK([profile.selectedItem.title isEqualToString:@"None"] || [profile.selectedItem.title isEqualToString:@"Fixture Gray"],
	    "selection after deletion is sane (%s)", profile.selectedItem.title.UTF8String);

      ppdClose(ppd);
      PMRelease(settings);
      [fm removeItemAtPath:tmp error:NULL];
    }
  if (fails)
    fprintf(stderr, "test-pde: %d check(s) failed\n", fails);
  else
    puts("test-pde: OK");
  return fails ? 1 : 0;
}
