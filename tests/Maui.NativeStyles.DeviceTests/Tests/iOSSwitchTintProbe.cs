#if IOS
using System.Text;
using CoreGraphics;
using Microsoft.Maui.Handlers;
using Microsoft.Maui.Platform;
using UIKit;

namespace NativeStyles.DeviceTests;

/// <summary>Investigation: which ways of coloring an on UISwitch survive and render on this iOS version.</summary>
public class iOSSwitchTintProbe
{
	static readonly UIColor Red = UIColor.FromRGB(255, 0, 0);

	[Fact]
	public async Task Report()
	{
		var report = await MainThread.InvokeOnMainThreadAsync(async () =>
		{
			var window = UIApplication.SharedApplication.ConnectedScenes.OfType<UIWindowScene>()
				.SelectMany(s => s.Windows).FirstOrDefault(w => w.IsKeyWindow) ?? throw new InvalidOperationException("no key window");
			var host = window.RootViewController?.View ?? window;
			var text = new StringBuilder($"iOS {UIDevice.CurrentDevice.SystemVersion}\n");

			async Task Probe(string name, Action<UISwitch>? before, Action<UISwitch>? after, Func<UISwitch>? create = null)
			{
				var sw = create?.Invoke() ?? new UISwitch();
				sw.On = true;
				before?.Invoke(sw);
				sw.Frame = new CGRect(40, 300, 0, 0);
				sw.SizeToFit();
				host.AddSubview(sw);
				host.BringSubviewToFront(sw);
				after?.Invoke(sw);
				sw.LayoutIfNeeded();
				await Task.Delay(1500); // MAUI's own updates run after a delay; animations settle
				var (r, g, b) = Sample(sw);
				var readBack = sw.OnTintColor is { } c ? Describe(c) : "null";
				text.AppendLine($"{name,-34} onTintColor={readBack,-22} drawn=rgb({r},{g},{b}) size={sw.Bounds.Width}x{sw.Bounds.Height}");
				sw.RemoveFromSuperview();
			}

			await Probe("default", null, null);
			await Probe("onTint red before window", sw => sw.OnTintColor = Red, null);
			await Probe("onTint red after window", null, sw => sw.OnTintColor = Red);
			await Probe("onTint dynamic red before", sw => sw.OnTintColor = UIColor.FromDynamicProvider(_ => Red), null);
			await Probe("tintColor red", sw => sw.TintColor = Red, null);
			await Probe("onTint red, set again later", sw => sw.OnTintColor = Red, sw =>
				UIView.Animate(0, () => { }, () => sw.OnTintColor = Red));
			await Probe("onTint red, toggled off/on", sw => sw.OnTintColor = Red, sw => { sw.On = false; sw.On = true; });
			await Probe("onTint red, thumb set", sw => { sw.OnTintColor = Red; sw.ThumbTintColor = UIColor.White; }, null);

			// The MAUI path: SwitchHandler with every mapping, then the color set after it as the library does
			await Probe("MAUI handler + onTint after map", null, null, () =>
			{
				var view = new Switch { IsToggled = true };
				var platform = (UISwitch)view.ToHandler(UI.Context).PlatformView!;
				platform.OnTintColor = Red;
				return platform;
			});
			await Probe("MAUI handler + OnColor red", null, null, () =>
			{
				var view = new Switch { IsToggled = true, OnColor = Colors.Red };
				return (UISwitch)view.ToHandler(UI.Context).PlatformView!;
			});

			// Appearance proxy (global): restored right after
			var previous = UISwitch.Appearance.OnTintColor;
			UISwitch.Appearance.OnTintColor = Red;
			await Probe("appearance proxy red", null, null);
			UISwitch.Appearance.OnTintColor = previous;

			return text.ToString();
		});

		Console.WriteLine(report);
		Assert.Fail(report);
	}

	static string Describe(UIColor color)
	{
		color.GetRGBA(out var r, out var g, out var b, out var a);
		return $"rgba({r * 255:0},{g * 255:0},{b * 255:0},{a:0.##})";
	}

	/// <summary>Color drawn at 30 % of the width (the filled part of an on switch), mid-height.</summary>
	static (int R, int G, int B) Sample(UIView view)
	{
		var size = view.Bounds.Size;
		var renderer = new UIGraphicsImageRenderer(size, new UIGraphicsImageRendererFormat { Scale = 1, Opaque = false });
		var image = renderer.CreateImage(_ => view.DrawViewHierarchy(view.Bounds, true));
		var pixel = new byte[4];
		using var space = CGColorSpace.CreateDeviceRGB();
		using var context = new CGBitmapContext(pixel, 1, 1, 8, 4, space, CGImageAlphaInfo.PremultipliedLast);
		var x = size.Width * 0.3;
		var y = size.Height * 0.5;
		context.DrawImage(new CGRect(-x, -(size.Height - y), size.Width, size.Height), image.CGImage!);
		return (pixel[0], pixel[1], pixel[2]);
	}
}
#endif
