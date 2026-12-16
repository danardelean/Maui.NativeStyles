using Android.Graphics;
using Android.Views;
using AButton = Android.Widget.Button;
using AView = Android.Views.View;
using Google.Android.Material.Color;
using Color = Microsoft.Maui.Graphics.Color;
using Android.Graphics.Drawables;
using Google.Android.Material.TextField;
using Microsoft.Maui.Handlers;
using Microsoft.Maui.Platform;
using AContext = Android.Content.Context;
using AColor = Android.Graphics.Color;

namespace NativeStyles;

public static partial class NativeStylesExtensions
{

	static partial void RegisterPlatformHandlers(IMauiHandlersCollection handlers, NativeStylesOptions options)
	{
		handlers.AddHandler<GlassView, GlassViewHandler>();
		handlers.AddHandler<SegmentedControl, SegmentedControlHandler>();
		// Stepper: same mapper; the styled buttons get 48 dp touch targets without changing the layout.
		handlers.AddHandler<Stepper, NativeStepperHandler>();
		if (options.ReplaceShellRenderer)
			handlers.AddHandler<Shell, NativeShellRenderer>();
	}

	static partial void RegisterPlatformMappers(NativeStylesOptions options)
	{
		// Per-activity color setup happens in ShellChromeStyler.OnActivityCreated: MauiAppCompatActivity.OnCreate calls
		// SetTheme() (splash -> main theme) before base.OnCreate, which would wipe a theme overlay applied earlier, as
		// DynamicColors.ApplyToActivitiesIfAvailable does from onActivityPreCreated.
		DynamicColorsOptions? dynamicColors = null;
		if (options.Brand?.ResolveAccent() is { } accent)
		{
			// Brand seed: the Material 3 scheme generated from it replaces the baseline color resources of every MAUI
			// activity (Android 11+), so native widgets are branded too; {native:SystemColor} resolves from the same
			// scheme on every Android version. A brand wins over the wallpaper-based option.
			SystemColors.BrandSeed = accent.Light.ToPlatform().ToArgb();
		}
		else if (options.AndroidDynamicColors && OperatingSystem.IsAndroidVersionAtLeast(31))
		{
			// Material You: wallpaper-derived palette on every MAUI activity, and for {native:SystemColor}.
			SystemColors.DynamicColorsEnabled = true;
			dynamicColors = new DynamicColorsOptions.Builder().Build();
		}
		s_dynamicColors = dynamicColors;

		// Stepper: MAUI draws its own two-button LinearLayout; style them as M3 outlined icon buttons.
		StepperHandler.Mapper.AppendToMapping(MappingKey, MapStepperButtons);

		// NativeButton.TintsImage / NativeImage.TintColor: MAUI keeps button icons in their original colors (transparent
		// tint in Add mode); a Material button icon follows the label color.
		ButtonHandler.Mapper.AppendToMapping(MappingKey, MapButtonIconTint);
		ButtonHandler.Mapper.AppendToMapping(nameof(ITextStyle.TextColor), MapButtonIconTint);

		// Destructive combined with Text/Outlined: error-colored label instead of an error-filled container.
		// Everything else is expressed in MaterialStyles.xaml and by the Material 3 theme (UseMaterial3).
		ButtonHandler.Mapper.AppendToMapping(MappingKey, MapDestructiveText);

		// Label weight: the label's typeface at 500 / 600 / 700 (Android 9+; Roboto Medium or bold before).
		LabelHandler.Mapper.AppendToMapping(MappingKey, MapLabelWeight);
		LabelHandler.Mapper.AppendToMapping(nameof(ILabel.Font), MapLabelWeight);

		// Entry IsPlain: no Material box, for fields embedded in list rows.
		EntryHandler.Mapper.AppendToMapping(MappingKey, (handler, entry) =>
		{
			if (entry is BindableObject b && NativeEntry.GetIsPlain(b))
				handler.PlatformView.Background = null;
		});

		// With UseMaterial3 the input controls are served by MAUI's Material 3 handlers (*Handler2: TextInputLayout /
		// TextInputEditText), public since MAUI 11: the mappings go straight on their Mappers, no lookup by name.
		HookMaterial3<IEntry>(EntryHandler2.Mapper, (handler, entry) =>
		{
			if (entry is not BindableObject b || handler.PlatformView is not TextInputLayout layout)
				return;
			if (NativeEntry.GetIsPlain(b))
			{
				layout.BoxBackgroundMode = TextInputLayout.BoxBackgroundNone;
				layout.BoxStrokeWidth = 0;
				layout.BoxStrokeWidthFocused = 0;
				if (layout.EditText is { } editText)
				{
					// Value part of a list row: the row owns the 56 dp height and the padding
					editText.Background = null;
					editText.SetMinimumHeight(0);
					editText.SetMinHeight(0);
					editText.SetPadding(0, (int)layout.Context.ToPixels(6), 0, (int)layout.Context.ToPixels(6));
				}
			}
			else if (NativeEntry.GetIsContained(b))
			{
				// Material filled text field without the active indicator, fully rounded (56 dp tall -> 28 dp corners).
				var radius = layout.Context.ToPixels(ContainedCornerRadius);
				layout.BoxBackgroundMode = TextInputLayout.BoxBackgroundFilled;
				layout.SetBoxCornerRadii(radius, radius, radius, radius);
				layout.BoxStrokeWidth = 0;
				layout.BoxStrokeWidthFocused = 0;
				layout.BoxBackgroundColor = ThemeColor(layout, Resource.Attribute.colorSurfaceContainerHighest, 0xFFE6E0E9, 0xFF36343B);
			}
		});

		// Editor is a bare TextInputEditText under Material 3 (an M2-looking underline): give it the Material 3
		// outlined container, or the filled rounded one with NativeEntry.IsContained.
		HookMaterial3<IEditor>(EditorHandler2.Mapper, StyleEditorContainer, nameof(IView.Background));

		// SearchBar: Material 3 search bar (56 dp, fully rounded, surfaceContainerHigh) instead of an underlined field.
		HookMaterial3<ISearchBar>(SearchBarHandler2.Mapper, StyleSearchBar, nameof(IView.Background));

		// NativeImage.TintColor: single-color template rendering.
		ImageHandler.Mapper.AppendToMapping(MappingKey, MapImageTint);
		ImageButtonHandler.Mapper.AppendToMapping(MappingKey, MapImageTint);

		// Expressive segmented lists: NativeList.ItemCornerRadius draws the item container as a rounded shape.
		ViewHandler.ViewMapper.AppendToMapping(MappingKey, MapListItemShape);
		ViewHandler.ViewMapper.AppendToMapping(nameof(IView.Background), MapListItemShape);

		// Shell: flexible navigation bar metrics/colors, app bar behind the status bar and the Material 3 search bar
		// shape for Shell.SearchHandler, applied by NativeShellRenderer's trackers. TabbedPage, NavigationPage and
		// FlyoutPage (and a Shell with another renderer) have no such extension point: their chrome is (re)styled from a
		// layout listener on each activity's decor view.
		if (Android.App.Application.Context is Android.App.Application application)
			application.RegisterActivityLifecycleCallbacks(new ShellChromeStyler(options.AndroidRecreateOnThemeChange));
		else
			NativeStylesLog.Warning("ActivityCallbacks", "No Android application to register the activity callbacks with: the brand / dynamic colors and the Shell chrome styling are not applied.");
		if (options.AndroidRecreateOnThemeChange && !ShellChromeStyler.CanClearShellObservers)
			NativeStylesLog.Warning("Shell._appearanceObservers", $"Shell._appearanceObservers not found in Microsoft.Maui.Controls {MauiVersion(typeof(Shell))}: a Shell replaced as root page may throw inside MAUI on the next theme change.");
		foreach (var key in new[] { nameof(Toolbar.ToolbarItems), nameof(Toolbar.IconColor), nameof(Toolbar.BarTextColor) })
			ToolbarHandler.Mapper.AppendToMapping<IToolbar, IToolbarHandler>(key, MapToolbarTrailingIcons);

		// Pickers are bare TextInputEditTexts under Material 3 (an M2-looking underline). Material shows a selectable
		// value as plain text with a trailing affordance: menu arrow (Picker), calendar (DatePicker), clock (TimePicker).
		HookMaterial3<IPicker>(PickerHandler2.Mapper, (handler, _) => StylePickerField(handler, Resource.Drawable.mtrl_ic_arrow_drop_down), nameof(IView.Background));
		HookMaterial3<IDatePicker>(DatePickerHandler2.Mapper, (handler, _) => StylePickerField(handler, Resource.Drawable.material_ic_calendar_black_24dp), nameof(IView.Background));
		HookMaterial3<ITimePicker>(TimePickerHandler2.Mapper, (handler, _) => StylePickerField(handler, Resource.Drawable.ic_clock_black_24dp), nameof(IView.Background));
		// Same look on the classic (non-Material 3) handlers.
		PickerHandler.Mapper.AppendToMapping(MappingKey, (handler, _) => StylePickerField(handler, Resource.Drawable.mtrl_ic_arrow_drop_down));
		DatePickerHandler.Mapper.AppendToMapping(MappingKey, (handler, _) => StylePickerField(handler, Resource.Drawable.material_ic_calendar_black_24dp));
		TimePickerHandler.Mapper.AppendToMapping(MappingKey, (handler, _) => StylePickerField(handler, Resource.Drawable.ic_clock_black_24dp));
	}

	/// <summary>
	/// Adds a native-style mapping to one of MAUI's Material 3 handlers. Their Mappers are <c>PropertyMapper&lt;TView, THandler&gt;</c>,
	/// taken here as the covariant <c>IPropertyMapper&lt;TView, IElementHandler&gt;</c> so one action serves the platform view.
	/// </summary>
	static void HookMaterial3<TView>(IPropertyMapper<TView, IElementHandler> mapper, Action<IElementHandler, TView> action, params string[] extraKeys)
		where TView : IElement
	{
		mapper.Add(MappingKey, action);
		foreach (var key in extraKeys)
			mapper.Add(key + ".NativeStyle", action); // extra keys run at connect; MAUI's own mapping for `key` stays in place
	}

	/// <summary>Version of the MAUI assembly that defines <paramref name="type"/> (e.g. 10.0.101), for diagnostics.</summary>
	static string MauiVersion(Type type) =>
		System.Reflection.CustomAttributeExtensions.GetCustomAttribute<System.Reflection.AssemblyInformationalVersionAttribute>(type.Assembly)?.InformationalVersion.Split('+')[0]
			?? type.Assembly.GetName().Version?.ToString()
			?? "?";

	/// <summary>NativeImage.TintColor on Image and ImageButton (both ImageViews).</summary>
	static void MapImageTint(IElementHandler handler, IElement image)
	{
		if (image is not BindableObject bindable || handler.PlatformView is not Android.Widget.ImageView view)
			return;
		if (NativeImage.GetTintColor(bindable) is { } tint)
			view.SetColorFilter(tint.ToPlatform(), PorterDuff.Mode.SrcIn!);
		else
			view.ClearColorFilter();
	}

	/// <summary>
	/// A Material 3 color role from the view's theme. MaterialColors.GetColor without a default throws when the theme
	/// lacks the role (an app that is not on a Material 3 theme): the Material 3 baseline value is used there instead.
	/// </summary>
	internal static int ThemeColor(AView view, int attribute, uint lightBaseline, uint darkBaseline)
	{
		var night = (view.Resources?.Configuration?.UiMode & Android.Content.Res.UiMode.NightMask) == Android.Content.Res.UiMode.NightYes;
		return MaterialColors.GetColor(view, attribute, unchecked((int)(night ? darkBaseline : lightBaseline)));
	}

	internal static DynamicColorsOptions? s_dynamicColors;
}
