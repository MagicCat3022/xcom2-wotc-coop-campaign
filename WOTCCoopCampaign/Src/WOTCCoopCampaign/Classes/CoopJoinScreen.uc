//---------------------------------------------------------------------------------------
//  FILE:    CoopJoinScreen.uc
//  PURPOSE: "JOIN CO-OP" on the main menu when this player joined hosts before, in the game's framed panel
//           (CoopPanelStyle): the recent hosts (CoopGuestMemory), newest first, each a row of one width that joins it
//           (every other row shaded), then "Enter an address" (the address dialog) and
//           "Cancel" at the right.
//---------------------------------------------------------------------------------------
class CoopJoinScreen extends UIScreen dependson(CoopGuestMemory);

const BOX_X = 510;
const BOX_Y = 250;
const BOX_W = 900;
const ROW_H = 56;
const ROW_X = 40;      // the rows' and buttons' inset from the box's sides
const CANCEL_W = 200;

var array<CoopGuestMemory.RecentHost> Shown;
var array<UIButton> HostButtons;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Fill;
	local UIButton Button;
	local string Logged;
	local int i, RowY;

	super.InitScreen(InitController, InitMovie, InitName);
	Shown = class'CoopGuestMemory'.static.RecentHosts();

	Fill = Spawn(class'UIPanel', self).InitPanel('CoopJoinFill', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Fill.SetPosition(0, 0);
	Fill.SetSize(class'UIMovie'.default.UI_RES_X, class'UIMovie'.default.UI_RES_Y);
	Fill.SetColor("000000");
	Fill.SetAlpha(70);
	class'CoopPanelStyle'.static.Frame(self, 'CoopJoinBox', BOX_X, BOX_Y, BOX_W, 190 + ROW_H * Shown.Length);
	class'CoopPanelStyle'.static.Header(self, 'CoopJoinTitle', "JOIN CO-OP", "Click a host you joined before, or enter an address.",
		BOX_X + ROW_X, BOX_Y + 20, BOX_W - 2 * ROW_X);

	RowY = BOX_Y + 110;
	for (i = 0; i < Shown.Length; i++)
	{
		if (i % 2 == 0)
		{
			class'CoopPanelStyle'.static.ShadeRow(self, name("CoopRecentShade" $ i), BOX_X + ROW_X, RowY - 4, BOX_W - 2 * ROW_X, ROW_H);
		}
		Button = Spawn(class'UIButton', self);
		Button.SetResizeToText(false);
		Button.InitButton(name("CoopRecentHost" $ i), HostLabel(Shown[i]), OnHostClicked);
		Button.SetWidth(BOX_W - 2 * ROW_X);
		Button.SetPosition(BOX_X + ROW_X, RowY);
		HostButtons.AddItem(Button);
		Logged $= (i == 0 ? "" : " / ") $ HostLabel(Shown[i]);
		RowY += ROW_H;
	}
	Spawn(class'UIButton', self).InitButton('CoopJoinAddress', "Enter an address", OnAddressClicked).SetPosition(BOX_X + ROW_X, RowY + 10);
	Button = Spawn(class'UIButton', self);
	Button.SetResizeToText(false);
	Button.InitButton('CoopJoinCancel', "Cancel", OnCancelClicked);
	Button.SetWidth(CANCEL_W);
	Button.SetPosition(BOX_X + BOX_W - ROW_X - CANCEL_W, RowY + 10);
	`log("join screen: recent hosts" @ Shown.Length $ ":" @ Logged,, 'CoopMenu');
}

// "Ann - 192.168.1.20:7778 - last joined 2026-11-29"
static function string HostLabel(CoopGuestMemory.RecentHost Entry)
{
	return (Entry.HostName != "" ? Entry.HostName $ " - " : "") $ (Entry.bSteam ? "Steam" : Entry.Host $ ":" $ Entry.Port)
		$ " - last joined " $ Entry.JoinedOn;
}

simulated function OnHostClicked(UIButton Button)
{
	local int i;

	i = HostButtons.Find(Button);
	if (i == INDEX_NONE)
	{
		return;
	}
	CloseScreen();
	`log("join: recent host" @ i @ HostLabel(Shown[i]),, 'CoopMenu');
	class'CoopLink'.static.GuestConnect(Shown[i].Host, Shown[i].Port, Shown[i].bSteam);
}

simulated function OnAddressClicked(UIButton Button)
{
	CloseScreen();
	class'CoopMenu'.static.OpenAddressDialog();
}

simulated function OnCancelClicked(UIButton Button)
{
	CloseScreen();
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if (CheckInputIsReleaseOrDirectionRepeat(cmd, arg)
		&& (cmd == class'UIUtilities_Input'.const.FXS_KEY_ESCAPE || cmd == class'UIUtilities_Input'.const.FXS_BUTTON_B
			|| cmd == class'UIUtilities_Input'.const.FXS_R_MOUSE_DOWN))
	{
		CloseScreen();
		return true;
	}
	return super.OnUnrealCommand(cmd, arg);
}

defaultproperties
{
	InputState = eInputState_Consume;
	bConsumeMouseEvents = true;
	// the main menu a guest comes back to plays the shell's intro cinematic, which hides screens without this
	bShowDuringCinematic = true;
}
