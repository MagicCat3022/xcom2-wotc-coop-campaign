//---------------------------------------------------------------------------------------
//  FILE:    CoopFormat.uc
//  PURPOSE: Text forms of values for the mod's log lines and screens: a bool as "true" or "false", a tile as "X,Y,Z",
//           a UIText's HTML as the player reads it, and the system clock in milliseconds since midnight. The lab
//           harness (WOTCCoopLabHarness) writes its lines with the same forms.
//---------------------------------------------------------------------------------------
class CoopFormat extends Object;

static function string BoolStr(bool b)
{
	if (b)
	{
		return "true";
	}
	return "false";
}

static function string TileStr(TTile T)
{
	return T.X $ "," $ T.Y $ "," $ T.Z;
}

// A UIText's HTML as the player reads it: line breaks as " / ", tags dropped.
static function string PlainText(string Html)
{
	local string Out;
	local int Open, Close;

	Html = Repl(Html, "<br/>", " / ");
	Open = InStr(Html, "<");
	while (Open != INDEX_NONE)
	{
		Close = InStr(Mid(Html, Open), ">");
		if (Close == INDEX_NONE)
		{
			break;
		}
		Out $= Left(Html, Open);
		Html = Mid(Html, Open + Close + 1);
		Open = InStr(Html, "<");
	}
	return Repl(Repl(Repl(Out $ Html, "&gt;", ">"), "&lt;", "<"), "&amp;", "&");
}

// milliseconds since midnight, by the system clock
static function int NowMs()
{
	local int Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec;

	`XENGINE.GetSystemTime(Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec);
	return ((Hour * 60 + Min) * 60 + Sec) * 1000 + MSec;
}
