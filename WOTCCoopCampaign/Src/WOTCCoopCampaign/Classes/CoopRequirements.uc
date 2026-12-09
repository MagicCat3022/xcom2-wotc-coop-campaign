//---------------------------------------------------------------------------------------
//  FILE:    CoopRequirements.uc
//  PURPOSE: What co-op needs on this machine before it hosts or joins: the Community Highlander (CoopChl) and the
//           mod's native DLL, running on an exe it knows and outside safe mode (CoopNative). Without them this machine
//           does not host (CoopMenu.HostFromAvenger, CoopLink.HostOpen) or join (the main menu's JOIN CO-OP,
//           CoopLink.GuestConnect), and says why in a dialog. The main menu shows that dialog once per game start.
//           When every requirement is met, the main menu shows instead, once per game start, a warning that co-op
//           does not need: Alien Hunters without CHL's component for it (CoopChl.Dlc2Warning).
//---------------------------------------------------------------------------------------
class CoopRequirements extends Object config(CoopHarness);

var config bool bToldOnMenu;    // the main menu showed its dialog in this game start, or had none to show
var config string TestProblem;  // test hook: Problem's answer when set; "" in normal play

// The first requirement this machine does not meet, as the player reads it; "" when it meets them all
static function string Problem()
{
	local string Text;

	if (default.TestProblem != "")
	{
		return default.TestProblem;
	}
	Text = class'CoopChl'.static.Problem();
	if (Text == "")
	{
		Text = class'CoopNative'.static.Problem();
	}
	return Text;
}

// Host and join (Action: "host", "join"): true, with the dialog, when a requirement is not met; the caller stops.
static function bool Refuse(string Action)
{
	local string Text;

	Text = Problem();
	if (Text == "")
	{
		return false;
	}
	`log("co-op refused to" @ Action $ ":" @ Text,, 'CoopRequirements');
	class'CoopLink'.static.ShowDialog("Co-op unavailable", Text);
	return true;
}

// The main menu, every 0.5 s (UIScreenListener_CoopMenu.KeepJoinItem): once the menu is in front (bInFront) and
// settled, once per game start, the dialog of an unmet requirement, else the warning, else nothing. One dialog per start.
static function TellOnMenu(bool bInFront)
{
	local string Text;

	if (default.bToldOnMenu || !bInFront)
	{
		return;
	}
	Text = Problem();
	if (Text != "")
	{
		if (class'CoopLink'.static.ShowDialog("Co-op unavailable", Text))
		{
			default.bToldOnMenu = true;
			`log("main menu: co-op unavailable:" @ Text,, 'CoopRequirements');
		}
		return;
	}
	Text = class'CoopChl'.static.Dlc2Warning();
	if (Text == "")
	{
		default.bToldOnMenu = true;
		return;
	}
	if (class'CoopLink'.static.ShowDialog(class'CoopChl'.const.DLC2_TITLE, Text))
	{
		default.bToldOnMenu = true;
		`log("main menu: warned that the Alien Hunters Community Highlander is missing; co-op still hosts and joins",, 'CoopRequirements');
	}
}
