# Changelog

All notable changes to this project are documented in this file.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed
- Android: the Material 3 input handlers (`EntryHandler2`, `EditorHandler2`, `SearchBarHandler2`, `PickerHandler2`, `DatePickerHandler2`, `TimePickerHandler2`), public since MAUI 11, are referenced directly instead of looked up by name through reflection. The two trimmer suppressions on that path are gone, so trimming and NativeAOT keep the styling of those controls; before, a failed lookup only logged a warning and skipped it. The warning and the debug line listing the installed hooks are gone with it.
- CI builds the device tests for Android, so a change to them no longer waits for a device run to show a compile error.

### Added
- CI runs the device tests (Device tests workflow): on an iPhone simulator of the `xcode-27` image and on an Android emulator of the Linux image, for every pull request and push to `develop` and `main`. The TRX files are uploaded as artifacts.

### Fixed
- Sample: crashed at every normal launch on iOS 27.2, where UIKit passes no URL contexts (null) to the scene when the app is opened without a URL.
- `scripts/visual-check.py` (iOS): the wait for the opened page only accepts lines of the app process, so a crashed app is reported instead of being captured as the home screen.

## [0.13.0-preview.1] - 2026-12-16

The .NET 11 release: the library moves to .NET 11 and MAUI 11, and drops .NET 10 and Android versions below 7.0. Published as a prerelease, like the 0.12.1 previews: the library is 0.x (the styling defaults still change between minor versions and it depends on MAUI internals). Apps on .NET 10 stay on 0.12.1-preview.3.

### Changed
- **.NET 11.** The library targets `net11.0`, `net11.0-android` and `net11.0-ios` and builds against Microsoft.Maui.Controls 11.0.20; apps need the .NET 11 SDK and MAUI 11. Building for iOS takes Xcode 27.2, which the .NET 11 iOS workload requires.
- **Android 7.0 (API 24) is the minimum**, was 5.0 (API 21): .NET for Android 37 rejects a lower `SupportedOSPlatformVersion` (XA4216). iOS stays at 15.0.
- iOS: three call sites handle the `UIFont?` that the iOS 27 bindings return from `UIFont.SystemFontOfSize` and `UIFont.FromDescriptor` (the weight helper keeps the original font when the descriptor yields none).
- Sample and device tests: the iOS apps use the UIScene lifecycle (a `SceneDelegate` and `UIApplicationSceneManifest`, as in the .NET 11 MAUI template); an app built with the iOS 27 SDK and no scene delegate is terminated at launch. The sample's `nativestyles://` links arrive through the scene events.
- CI: builds on the `xcode-27` runner image with the .NET 11 SDK; the pinned workloads are those of workload set 11.101.1 (iOS 27.2.11078, Android 37.2.65, MAUI 11.0.0).

### Added
- `scripts/install-dotnet11-nightly.sh`: installs a .NET 11 nightly SDK and the maui workload into `.dotnet/` at the repository root, with a `global.json` that selects it, to try the next servicing build before it ships. A copy of [dotnet-nightly-local](https://github.com/danardelean/dotnet-nightly-local).

## [0.12.1-preview.3] - 2026-10-13

### Documentation
- README: the before / after comparison and the screenshot grid are Markdown tables instead of HTML. nuget.org does not render HTML in a package readme and showed the tags as text; the captions are now per platform.

## [0.12.1-preview.2] - 2026-10-13

First version on nuget.org, published as a prerelease: the library is 0.x (the styling defaults still change between minor versions and it depends on MAUI internals). The code is 0.12.0; .NET 10 and Microsoft.Maui.Controls 10.0.101.

### Changed
- The package id is `NativeStyles.Maui`: nuget.org rejected `Maui.NativeStyles` because the `Maui.*` prefix is reserved. The assembly (`Maui.NativeStyles`), the `NativeStyles` namespace and the repository keep their names, so `xmlns:native="clr-namespace:NativeStyles;assembly=Maui.NativeStyles"` is unchanged.
- CI: the release job fails on a rejected push instead of treating every 409 as a duplicate; a version that is already on nuget.org is skipped by checking the feed first.

## [0.12.1-preview.1] - 2026-10-13

Not on nuget.org: the push was rejected because the `Maui.NativeStyles` id falls under a reserved prefix (see 0.12.1-preview.2). The GitHub release carries the package under that id.

First version on nuget.org, published as a prerelease: the library is 0.x (the styling defaults still change between minor versions and it depends on MAUI internals). The code is 0.12.0; .NET 10 and Microsoft.Maui.Controls 10.0.101.

### Changed
- CI: the package is pushed to nuget.org through [Trusted Publishing](https://learn.microsoft.com/nuget/nuget-org/trusted-publishing) (the release job's GitHub OIDC token is exchanged for a one-hour key) instead of a stored `NUGET_API_KEY`. The workload versions and Xcode used by CI are pinned (`.github/workload-versions.json`).

## [0.12.0] - 2026-09-30

### Versioning
- The project is renumbered to 0.x: it has not reached a stable 1.0 (the styling defaults still change between minor versions and the library depends on MAUI internals), and nothing had been published on nuget.org. The development milestones tagged 1.M.P are now 0.(M+1).P (1.0.0 is 0.1.0, 1.10.1 is 0.11.1) and their tags were renamed accordingly; commit messages in the history keep the old numbers.

### Added
- `NativeShellRenderer` (iOS, Android) and `NativeStylesOptions.ReplaceShellRenderer` (on by default): the Shell chrome is styled through MAUI's Shell extension points instead of a layout listener (Android) and delayed passes after navigation (iOS). An app with its own Shell renderer derives it from `NativeShellRenderer`.
- `NativeStylesOptions.ReplaceEntryHandler` (iOS, on by default): turn it off to keep another Entry handler; the Entry mapping then shapes the text field that handler creates.
- Diagnostics through `Microsoft.Extensions.Logging` (category `Maui.NativeStyles`), so a missing MAUI internal or Material API is reported in Release builds too.
- Brand `OnAccent` is chosen by WCAG contrast (white while it reaches 3:1, otherwise black), per theme; on iOS it is the title color of `Filled` / `GlassProminent` buttons, so a light brand accent stays readable.
- Android: `SegmentedControl` and `Stepper` buttons have 48 dp touch targets with the same 40 dp visuals (new `NativeStepperHandler`), and TalkBack announces segments as radio buttons with their checked state and position.
- NuGet package icon, release notes link, symbol package (`.snupkg`) and Source Link; the library is marked trimmable and AOT compatible and builds without trim or AOT warnings.
- Tests: reflection canaries for the MAUI internals the library reaches, on-device xunit tests for the iOS and Android handler mappings (`tests/Maui.NativeStyles.DeviceTests`), and a visual regression check with committed baselines (`scripts/visual-check.py`). The sample handles `nativestyles://page/<name>?theme=light|dark` automation links.
- CI: library warnings are errors; a `v*` tag creates the GitHub release and pushes to nuget.org when `NUGET_API_KEY` is configured; a weekly canary builds against the newest MAUI service release; Dependabot. The workload versions and Xcode are pinned (`.github/workload-versions.json`), because a new iOS workload requires an Xcode the hosted runners get later.

### Changed
- `UseNativeStyles` registers its mappings, the brand and the Android activity callbacks once per process: the first call's options stay in effect and a later call with different options is ignored with a warning.
- iOS: button titles follow Dynamic Type and `FontFamily`; the button configuration is built once per connect (was 12 times) and once per property change.
- `NativeText.Weight` keeps the label's font family and italic style (and Dynamic Type on iOS). Android 9+ uses exact weights, so `Semibold` is 600 instead of Medium.
- Android: destructive `Text` / `Outlined` buttons use the brand or dynamic `Destructive` color and give the app's own colors back when `Destructive` is removed.
- Android: brand and dynamic colors are applied to MAUI activities only, not to activities started by third-party SDKs.
- Android: the activity layout listener only styles `TabbedPage`, `NavigationPage` and `FlyoutPage` chrome, returns immediately for a Shell rendered by `NativeShellRenderer` and caches theme colors; view tags use the library's own resource ids.
- The platform sources are split into one file per area.

### Fixed
- iOS: the button title transformer wrote into the attribute dictionary UIKit passes in, which can be immutable and then terminated the app.
- iOS: apps published with Native AOT crashed at startup because `{native:SystemColor}` could not create MAUI's internal `AppThemeBinding`; Shell flyout menu items lost their text.
- iOS: the `Shell.SearchHandler` placeholder could keep MAUI's black color on a page's first display.
- iOS: VoiceOver reads only the segmented control over Shell top tabs, not MAUI's hidden tab cells as well.
- Android: styling no longer throws under a theme without the Material 3 color roles; the Material 3 baseline values are used and the chrome keeps MAUI's look.

### Documentation
- README: options table, Diagnostics, Custom Shell renderer, and what an Android theme recreate preserves. CONTRIBUTING: Testing and Releasing.

## [0.11.1] - 2026-09-17

### Changed
- iOS: the dynamic colors of the `Shell.SearchHandler` field are also applied in the later post-navigation pass, because the search controller of a page shown for the first time is attached after the earlier ones.

### Documentation
- README: the iOS brand-palette screenshot was re-captured (the previous one caught a switch mid-animation); every gallery image was reviewed.

## [0.11.0] - 2026-09-17

### Added
- `BrandPalette.TintsSwitches` (iOS): draws switches in the brand color when they are on. `UISwitch` does not follow the tint color, and the Human Interface Guidelines recommend changing its color "only if necessary", so the option is off by default; a `Switch` that sets `OnColor` keeps it. The sample enables it.

## [0.10.2] - 2026-09-17

### Documentation
- README: before / after comparison of the same `dotnet new maui` app and page with the default template styles and with Maui.NativeStyles, on iOS 26 and Android. The shared page is in `docs/comparison/ComparisonPage.xaml`.

## [0.10.1] - 2026-09-17

### Documentation
- README: screenshot gallery of the sample on iOS 26 and Android (default palette, dark mode and a brand palette), referenced through absolute URLs so it also renders on nuget.org.

## [0.10.0] - 2026-09-17

### Added
- `Icon` class for `Button` (`NativeButton.TintsImage`): the button image is drawn as a template in the label color on both platforms, so monochrome icons follow the button role, the brand and dark mode. `NativeImage.TintColor` also works on `Button` for an explicit color. Off by default, as MAUI button images may be full-color artwork.

### Fixed
- iOS: a Shell flyout item displayed for the first time showed an inline title although `LargeTitleDisplay` was `Always`. MAUI applies large titles through the tab controller's selected navigation controller, which is not set yet at that point, and UIKit leaves the bar collapsed when large titles are enabled after layout. The library re-applies the mode after navigation and expands the bar the first time the page is shown (a scrolled position is never touched). Top-tab sections stay inline.

## [0.9.2] - 2026-09-17

### Fixed
- iOS: the navigation-bar search field (`Shell.SearchHandler`) kept its previous placeholder and text colors after a runtime light/dark switch (nearly invisible placeholder in dark). Unless the handler sets `TextColor` / `PlaceholderColor`, the field now uses the dynamic `label` / `placeholderText` colors.
- iOS: on Shell top-tab pages the content could slide under the still-expanded large title while scrolling, because the title does not track the nested scroll view. Top-tab pages now use an inline title, like native screens with a segmented control under the bar.

## [0.9.1] - 2026-09-17

### Fixed
- iOS: after a runtime light/dark switch the Shell top-tabs segmented control kept the previous page background, and the background behind a transparent `NavigationPage` bar could go stale; both are refreshed when the app theme changes (system appearance or `Application.UserAppTheme`).
- iOS: with a brand palette, `NavigationPage` toolbar items stayed system blue (on iOS 26 MAUI copies the bar tint to each bar button item when it creates them); the bar and its items now use the brand tint unless the page sets `IconColor`.

## [0.9.0] - 2026-09-17

### Added
- Android: **runtime theme switching**. `NativeStylesOptions.AndroidRecreateOnThemeChange` (on by default) recreates the activity when the effective app theme changes (system dark mode or `Application.UserAppTheme`), so native widgets, the navigation bar, status bar icons, dialogs and the brand scheme are re-themed; previously only `{native:SystemColor}` values updated. The page that was showing is moved to the recreated window, so navigation state, the selected tab, control values and view models survive even with the template's `new Window(new AppShell())`.
- The sample has an in-app light / dark toggle.

### Fixed
- Android: replaced root pages (for example a Shell swapped for another page) are disconnected before the recreate, and the dead appearance observer MAUI 10 leaves on a replaced Shell is cleared; it caused a `NullReferenceException` inside MAUI on the following theme change.
- Android: the `GlassView` theme handler no longer uses throwing accessors on a disconnected handler; themed contexts cached for `{native:SystemColor}` are dropped with their activity.

## [0.8.0] - 2026-09-17

### Added
- **Branding**: `NativeStylesOptions.Brand` (`BrandPalette`). One brand color serves both platforms: on iOS it becomes the window tint (with an optional dark-mode variant) and the accent roles; on Android it is the seed of a generated Material 3 scheme (light and dark, tinted surfaces included) that is resolved by every `{native:SystemColor}` role and also replaces Material's color resources for each activity (Android 11+), so native widgets, the navigation bar, tabs and dialogs are branded. Per-platform overrides (`Brand.IOS`, `Brand.Android`), per-role pins (`Brand.Set`) and `MaterialColorMatch` (exact brand color as light-theme primary).
- The shared `AccentColor` / `DestructiveColor` resources follow the brand; Android typography colors resolve through `{native:SystemColor}`.

### Fixed
- Android: dynamic color overlays are now applied from `OnActivityCreated`. Applied earlier (as `DynamicColors.ApplyToActivitiesIfAvailable` does), the overlay is discarded by MAUI's `SetTheme()` call in `OnCreate`; this was observed with the brand seed and the same path serves `AndroidDynamicColors`.

### Changed
- The sample application sets a brand palette.

## [0.7.4] - 2026-09-17

### Fixed
- Android: `TabbedPage` with top tabs kept MAUI's primary-colored strip and untinted icons. Tabs now paint their own container in the app-bar color and tint icons like the labels (`primary` when selected, `onSurfaceVariant` otherwise).

### Notes
- Documented that MAUI's `SetToolbarPlacement()` throws after the library style has set `Bottom`; use the XAML attribute or `SetValue` for top tabs. The sample gains a top-tabs `TabbedPage` demo and an `EmptyState` example.

## [0.7.3] - 2026-09-17

### Changed
- Android: the Shell flyout / `FlyoutPage` sheet follows the M3 modal navigation drawer: at most 360 dp wide leaving 56 dp of scrim, 16 dp corners on the trailing side, and a uniform `surfaceContainerLow` background (the body previously stayed `surface`).
- Android: primary tabs draw the 1 dp `outlineVariant` divider inside the tab row.
- Android: trailing toolbar icons and the overflow glyph use `onSurfaceVariant` on a themed (surface) app bar; the navigation icon stays `onSurface`.

## [0.7.2] - 2026-09-17

### Added
- `Icon` class for `ImageButton`, and `NativeImage.TintColor` now also applies to `ImageButton`: the image is drawn as a template (iOS tint color / Material `onSurfaceVariant`), so monochrome icons stay visible in dark mode.

## [0.7.1] - 2026-09-17

### Fixed
- iOS: the hairline MAUI draws under the Shell top-tabs strip is hidden (iOS 26 has no separator under the segmented control).

## [0.7.0] - 2026-09-17

### Added
- `NativeSwipeItem` (`SwipeItemView`): swipe actions drawn like the platform instead of MAUI's square color blocks. iOS 26: separated, continuously rounded actions; Android: M3 swipe-to-reveal round tonal / primary / error buttons. `SwipeRole` (`Default`, `Primary`, `Destructive`).
- `SegmentedControl`: `UISegmentedControl` on iOS, Material 3 Expressive connected button group on Android.
- `NativeImage.TintColor` attached property (template tinting of bitmap images on both platforms) and `SystemColorRole.Gray`.
- Shell flyout styling through `Shell.ItemTemplate` / `Shell.MenuItemTemplate` and the `FlyoutHeader` label class: iOS sidebar look, Android M3 navigation drawer.
- Shell top tabs: a `UISegmentedControl` replaces MAUI's underlined strip on iOS; M3 primary tabs on Android (also for `TabbedPage` top tabs).
- `TabbedPage` / `NavigationPage` styles for apps without Shell: Android bottom navigation bar with the flexible metrics, content margin kept in sync with the 64 dp bar, flat app bar in the page color; iOS transparent navigation bar in the page color, and `NativeShell.TabBarMinimizeBehavior` now works on `TabbedPage`.
- `RefreshView` style (Android) and the `EmptyState` label class for `CollectionView.EmptyView`.

### Notes
- The legacy `ListView`, `TableView` and `Frame` controls are intentionally left unstyled.

## [0.6.0] - 2026-09-17

### Added
- `CarouselView` implicit styles and the `CarouselItem` class for `Border`. iOS: leading-aligned paging (card on the 20 pt content margin, 12 pt gap, next card peeking from the trailing edge). Android: Material 3 *uncontained* carousel (16 dp leading padding, 8 dp gaps, 28 dp item corners, items bleed off the trailing edge). Carousels no longer loop. MAUI centers the current item and averages the peek insets, so the alignment uses a symmetric peek plus a negative leading margin.

### Changed
- `IndicatorView`: on iOS the native `UIPageControl` is no longer scaled (`IndicatorSize` 6) and uses `label` / `tertiaryLabel`; both platforms center it and leave 8 units above it.

## [0.5.0] - 2026-09-17

Android audit against the current Material 3 Expressive component specs on m3.material.io.

### Changed
- Android: `GroupedCell` is now the M3 Expressive **segmented list** (baseline lists are "not recommended" by the spec): transparent group with 16 dp outer corners, `ListRow` items on `surfaceBright` with 4 dp corners, 16×10 dp padding and 12 dp slot spacing; the selected item morphs to `secondaryContainer` with 16 dp corners. `Separator` (and `Gap`) render the 2 dp segment gap. `Expressive` on `Border` is kept as a no-op.
- Android: `Grouped` pages use `surfaceContainer` for the page and the app bar (including the strip behind the status bar); `SystemColorRole.GroupedBackground` → `colorSurfaceContainer`, `GroupContainer` → `colorSurfaceBright`.
- Android: Shell bottom navigation follows the **flexible navigation bar**: 64 dp, 56×32 dp active indicator, 6 dp vertical padding, `secondary` active label, `surfaceContainer` container.
- Android: buttons use the M3 Expressive paddings (16 dp default, 12 dp `Small`, 24 dp `Large`), `Large` is fully round with title-medium text, `Outlined` uses `outlineVariant` / `onSurfaceVariant`.
- Android: `GlassView` uses the floating-toolbar container color (`surfaceContainer`).

### Added
- `NativeList.ItemCornerRadius` attached property (Android: rounded item container; no-op on iOS).
- `Divider` class for `BoxView`, `Leading` class for `CheckBox`; native `RadioButton` rows are list items aligned on the 16 dp keyline.

### Fixed
- Android: `SearchBar` and `Shell.SearchHandler` render the M3 search bar (56 dp pill, `surfaceContainerHigh`) instead of an underlined field / elevated white card.
- Android: `Plain` entries inside list rows no longer inflate the row height.

## [0.4.0] - 2026-09-17

### Added
- `Expressive` class for `Entry` and `Editor` (`NativeEntry.IsContained`): on Android a borderless field in a filled `surfaceContainerHighest` container with 28 dp corners, the containment pattern of the Material 3 Expressive compose concepts. No-op on iOS, where the default field already has this shape.
- `Plain` class for `Editor`.

### Fixed
- Android: `Editor` no longer shows the Material 2 underline (MAUI renders it as a bare `TextInputEditText`); it gets the Material 3 outlined container: 4 dp corners, 1 dp `outline`, 2 dp `primary` when focused, 16 dp padding.

## [0.3.0] - 2026-09-17

### Changed
- iOS: `Entry` no longer uses the legacy `UITextBorderStyle.RoundedRect`. It renders like an iOS 26 Settings text row: borderless, 52 pt tall, filled with `secondarySystemGroupedBackground`, 26 pt continuous corners (a capsule for a single line), 20 pt text inset and a clear button while editing. `Editor` gets the same shape and insets. `Plain` keeps the bare field for grouped rows. On a non-grouped page set `BackgroundColor="{native:SystemColor Fill}"`.
- iOS: `Entry` is created by `NativeEntryHandler` (a plain `EntryHandler` subclass; `EntryHandler.Mapper` customizations keep working) so the text field can inset its text and clear button.
- iOS: `SectionHeader` follows iOS 26 (17 pt semibold, sentence case, aligned with the row text) instead of the uppercase footnote of earlier releases; `GroupedCell` margins are 20 pt and `ListRow` / `RadioButton` rows are 52 pt, as measured in Settings.
- `SectionHeader` / `SectionFooter` margins now carry the whole spacing between sections; use them in a stack with `Spacing="0"`.

### Added
- `ContentMargin` resource (`Thickness`): 20 pt on iOS, 16 dp on Android.
- Documentation and sample: navigation-bar search (`Shell.SearchHandler`) as the native search field on iOS 26.

## [0.2.3] - 2026-09-17

### Fixed
- iOS: inset grouped sections and cards use the iOS 26 corner radius (26 pt); `DatePicker`/`TimePicker` compact pills are 34 pt capsules; row separators are inset 16 pt on both sides, matching Settings.

## [0.2.2] - 2026-09-17

### Fixed
- Android: `Picker`, `DatePicker` and `TimePicker` no longer show the Material 2 underline; the value is secondary text with a trailing menu arrow, calendar or clock icon, as in Material list rows.

## [0.2.1] - 2026-09-17

### Fixed
- iOS: `Picker` renders as a pull-down value with `chevron.up.chevron.down`, `DatePicker` and `TimePicker` as the compact `tertiarySystemFill` pill, instead of bordered text fields.

## [0.2.0] - 2026-09-17

### Added
- `Expressive` class for `Border` (Android): Material 3 Expressive list group as in Android 16 Settings, `surfaceContainer` with 28 dp corners; `Gap` class for `BoxView` renders the 2 dp gap between rows (hairline separator on iOS).
- `SystemColorRole.GroupContainer` (iOS secondarySystemGroupedBackground / Android colorSurfaceContainer).

## [0.1.1] - 2026-09-17

### Changed
- Android: `GroupedCell` sections are flat, edge-to-edge Material 3 list sections instead of iOS-style inset cards; dividers use the M3 16 dp inset.

## [0.1.0] - 2026-09-17

### Added
- `Maui.NativeStyles` class library (net10.0, net10.0-android, net10.0-ios) with `NativeStyleDictionary`: iOS 26 Liquid Glass styles on iOS, Material 3 styles on Android.
- Typed attached properties: `NativeButton.Kind` / `IsDestructive` / `Size`, `NativeText.Weight`, `NativeEntry.IsPlain`, `NativeShell.TabBarMinimizeBehavior`; the shared `StyleClass` names set them.
- `{native:SystemColor}` markup extension: theme-aware colors resolved from `UIColor` system colors on iOS and Material theme attributes on Android, with a static iOS 26 / Material 3 baseline fallback.
- `UseNativeStyles(o => o.AndroidDynamicColors = true)` to opt into Material You dynamic colors on Android 12+.
- `GlassView` container: `UIGlassEffect` on iOS 26, system-material blur on iOS 15–18, elevated Material surface on Android.
- iOS 26 floating tab bar that minimizes on scroll (`NativeShell.TabBarMinimizeBehavior`).
- Android `Stepper` rendered as two Material 3 outlined icon buttons.
- Sample app with Buttons, Inputs, Selection, Feedback, Lists, Views and Typography pages.
- Unit tests and GitHub Actions workflow (build, test, pack).
