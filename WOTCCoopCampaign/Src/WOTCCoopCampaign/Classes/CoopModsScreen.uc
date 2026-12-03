//---------------------------------------------------------------------------------------
//  FILE:    CoopModsScreen.uc
//  PURPOSE: What a guest sees when the host refuses its join for different mods (CoopJoin.ShowRefusal), in the game's
//           framed panel (CoopPanelStyle): a panel header, the text in white, the build line when this mod's builds
//           differ, then the host's mods the guest lacks and the guest's mods the host lacks, one shaded row per mod
//           with its name in red. OK, Escape, Enter, right-click and the pad's A and B close it. Pushed on the screen
//           stack, over the main menu the guest joined from.
//---------------------------------------------------------------------------------------
class CoopModsScreen extends UIScreen;

const BOX_W = 920;
const PAD = 40;                 // the box's inset to the header, the text, the rows and the button
const ROW_H = 30;
const LABEL_H = 40;
const OK_W = 180;

var string Diff;                // the guest's comparison (CoopModCheck.Compare), set before the push
var int BoxX, BoxY;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Fill;
	local UIText Text;
	local array<string> HostHas, YouHave;
	local string Versions, HostBuild, YourBuild;
	local int Y, BoxH;

	super.InitScreen(InitController, InitMovie, InitName);
	class'CoopJoin'.static.SplitDiff(Diff, HostHas, YouHave);
	HostBuild = class'CoopJoin'.static.TakeBuild(HostHas);
	YourBuild = class'CoopJoin'.static.TakeBuild(YouHave);
	Versions = class'CoopJoin'.static.VersionLine(HostBuild, YourBuild);
	HostHas = class'CoopJoin'.static.Listed(HostHas);
	YouHave = class'CoopJoin'.static.Listed(YouHave);
	BoxH = 110 + 76 + (Versions == "" ? 0 : ROW_H + 10) + ListHeight(HostHas) + ListHeight(YouHave) + 90;
	BoxX = (class'UIMovie'.default.UI_RES_X - BOX_W) / 2;
	BoxY = (class'UIMovie'.default.UI_RES_Y - BoxH) / 2;

	Fill = Spawn(class'UIPanel', self).InitPanel('CoopModsFill', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Fill.SetPosition(0, 0);
	Fill.SetSize(class'UIMovie'.default.UI_RES_X, class'UIMovie'.default.UI_RES_Y);
	Fill.SetColor("000000");
	Fill.SetAlpha(70);
	class'CoopPanelStyle'.static.Frame(self, 'CoopModsBox', BoxX, BoxY, BOX_W, BoxH);
	class'CoopPanelStyle'.static.Header(self, 'CoopModsTitle', "MODS DO NOT MATCH", "Your game and the host's game need the same mods.",
		BoxX + PAD, BoxY + 20, BOX_W - 2 * PAD);
	AddText('CoopModsBody', 110, class'CoopPanelStyle'.static.Styled("Install or turn off the listed mods, then restart the game and join again.<br/>"
		$ "The player's guide shows how CoopSync sets your mods to the host's.", 20, "FFFFFF"));
	Y = 186;
	if (Versions != "")
	{
		AddText('CoopModsVersions', Y, class'CoopPanelStyle'.static.Styled(class'CoopChat'.static.Escape(Versions), 20, "FFFFFF"));
		Y += ROW_H + 10;
	}
	Y = AddList('CoopModsHostHas', "The host has, you lack:", HostHas, Y);
	Y = AddList('CoopModsYouHave', "You have, the host lacks:", YouHave, Y);

	Spawn(class'UIButton', self).InitButton('CoopModsOk', class'UIUtilities_Text'.default.m_strGenericOK, OnOkClicked)
		.SetPosition(BoxX + BOX_W - PAD - OK_W, BoxY + Y + 20);
	`log("mods screen: up with" @ HostHas.Length @ "mods the guest lacks and" @ YouHave.Length @ "the host lacks",, 'CoopJoin');
}

// The height of a list's heading and rows; 0 for no names.
static function int ListHeight(array<string> Names)
{
	return Names.Length == 0 ? 0 : LABEL_H + Names.Length * ROW_H + 10;
}

simulated function UIText AddText(name TextName, int Y, string Html)
{
	local UIText T;

	T = Spawn(class'UIText', self).InitText(TextName);
	T.SetPosition(BoxX + PAD, BoxY + Y);
	T.SetWidth(BOX_W - 2 * PAD);
	T.SetHTMLText(Html);
	return T;
}

// A list: Heading, then one row for each of Names, every other row shaded. Returns the y under it.
simulated function int AddList(name ListName, string Heading, array<string> Names, int Y)
{
	local int i;

	if (Names.Length == 0)
	{
		return Y;
	}
	AddText(name(ListName $ "Label"), Y, class'CoopPanelStyle'.static.Styled(Heading, 20, "FFFFFF"));
	Y += LABEL_H;
	for (i = 0; i < Names.Length; i++)
	{
		if (i % 2 == 0)
		{
			class'CoopPanelStyle'.static.ShadeRow(self, name(ListName $ "Shade" $ i), BoxX + PAD, BoxY + Y, BOX_W - 2 * PAD, ROW_H);
		}
		AddText(name(ListName $ i), Y + 3, class'CoopPanelStyle'.static.Styled(
			Left(Names[i], 4) == "and " ? Names[i] : class'CoopPanelStyle'.static.Warn(Names[i]), 20, "FFFFFF")).SetX(BoxX + PAD + 16);
		Y += ROW_H;
	}
	return Y + 10;
}

simulated function OnOkClicked(UIButton Button)
{
	CloseScreen();
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if (CheckInputIsReleaseOrDirectionRepeat(cmd, arg)
		&& (cmd == class'UIUtilities_Input'.const.FXS_KEY_ESCAPE || cmd == class'UIUtilities_Input'.const.FXS_BUTTON_B
			|| cmd == class'UIUtilities_Input'.const.FXS_R_MOUSE_DOWN || cmd == class'UIUtilities_Input'.const.FXS_KEY_ENTER
			|| cmd == class'UIUtilities_Input'.const.FXS_BUTTON_A))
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
