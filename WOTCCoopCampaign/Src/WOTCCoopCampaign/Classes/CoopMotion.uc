//---------------------------------------------------------------------------------------
//  FILE:    CoopMotion.uc
//  PURPOSE: The co-op UI's one motion: a panel fades in and slides 10 px down into place over 0.2 s, and leaves the
//           same way (fades out and slides 10 px up), with the base game's list-item ease (UIPersonnel_ListItem).
//           The tweens write the panel's Flash _y, which leaves out the offset an anchor adds (RealizeLocationNative),
//           so the panel slid is an unanchored one: anchor a holder panel and slide an unanchored child at 0,0 that
//           holds the box and its text. A panel that slid out or was hidden at once (HideNow) is shown again with
//           SlideIn only: its Flash alpha and _y can stay where a tween left them.
//---------------------------------------------------------------------------------------
class CoopMotion extends Object;

const SLIDE_PX = 10;
const SLIDE_SECONDS = 0.2;

// Shows Panel and moves it in. Does nothing while it is shown and not leaving.
static function SlideIn(UIPanel Panel)
{
	if (Panel.bIsVisible && !Panel.IsTimerActive('Hide'))
	{
		return;
	}
	Panel.ClearTimer('Hide');
	Panel.RemoveTweens();
	Panel.Show();
	Panel.AddTweenBetween("_alpha", 0, Panel.Alpha, SLIDE_SECONDS, 0, "easeoutquad");
	Panel.AddTweenBetween("_y", Panel.Y - SLIDE_PX, Panel.Y, SLIDE_SECONDS, 0, "easeoutquad");
}

// Moves Panel out, then hides it. Does nothing while it is hidden or leaving.
static function SlideOut(UIPanel Panel)
{
	if (!Panel.bIsVisible || Panel.IsTimerActive('Hide'))
	{
		return;
	}
	Panel.RemoveTweens();
	Panel.AddTweenBetween("_alpha", Panel.Alpha, 0, SLIDE_SECONDS, 0, "easeoutquad");
	Panel.AddTweenBetween("_y", Panel.Y, Panel.Y - SLIDE_PX, SLIDE_SECONDS, 0, "easeoutquad");
	Panel.SetTimer(SLIDE_SECONDS, false, 'Hide');
}

// Hides Panel at once, also while it slides in or out.
static function HideNow(UIPanel Panel)
{
	if (!Panel.bIsVisible && !Panel.IsTimerActive('Hide'))
	{
		return;
	}
	Panel.ClearTimer('Hide');
	Panel.RemoveTweens();
	Panel.Hide();
}
