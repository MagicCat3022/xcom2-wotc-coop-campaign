//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopMenu.uc
//  PURPOSE: The player-facing co-op buttons (CoopMenu does the work):
//             main menu (UIShell and subclasses): "JOIN CO-OP" in the menu's bar of buttons, and the status line;
//             Avenger HUD: "Host co-op" while not hosting and not a guest, and the status line.
//           A guest whose Avenger or mission HUD opens has reached the host's campaign: the Join co-op screen lists
//           that host from then on (CoopGuestMemory). The main menu and both HUDs make CoopSaveWatch hear the saves
//           the game writes; the main menu opens before any campaign, so the first save of a process is heard too.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopMenu extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	local UIButton Button;
	local UIShell Shell;

	if (UIShell(Screen) != none || UIAvengerHUD(Screen) != none || UITacticalHUD(Screen) != none)
	{
		class'CoopSaveWatch'.static.Watch();
	}
	Shell = UIShell(Screen);
	if (Shell != none)
	{
		AddJoinItem(Shell);
		// the shell builds its bar again (UpdateMenu: UIFinalShell after a login or the challenge data) and drops
		// every item it did not create
		Shell.SetTimer(0.5f, true, nameof(KeepJoinItem), self);
		AddStatus(Screen, 40, -70, true);
	}
	else if (UIAvengerHUD(Screen) != none)
	{
		if (class'CoopRole'.static.IsGuest())
		{
			class'CoopGuestMemory'.static.JoinedCampaign();
		}
		class'CoopLink'.static.HostLoadedGame("the Avenger");    // a co-op campaign's save: host again
		if (!class'CoopRole'.static.IsGuest() && !class'CoopMenu'.static.IsHosting())
		{
			Button = Screen.Spawn(class'UIButton', Screen);
			Button.InitButton('CoopHostButton', "Host co-op", OnHostClicked);
			Button.AnchorTopRight();
			Button.SetPosition(-160, 170);
		}
		AddStatus(Screen, -720, 210, false);
	}
	else if (UITacticalHUD(Screen) != none && class'CoopRole'.static.IsGuest())
	{
		class'CoopGuestMemory'.static.JoinedCampaign();
	}
}

// "JOIN CO-OP" after the shell's LOAD GAME, made the way UIShell.CreateItem makes the bar's items, with its own click.
function AddJoinItem(UIShell Shell)
{
	local UIX2MenuButton Item;
	local int i;

	for (i = 0; i < Shell.MainMenu.Length; i++)
	{
		if (Shell.MainMenu[i].MCName == 'CoopJoinButton')
		{
			return;
		}
	}
	Item = Shell.Spawn(class'UIX2MenuButton', Shell.MainMenuContainer);
	Item.InitMenuButton(false, 'CoopJoinButton', "JOIN CO-OP", OnJoinClicked);
	Item.OnSizeRealized = Shell.OnButtonSizeRealized;
	for (i = 0; i < Shell.MainMenu.Length && Shell.MainMenu[i].MCName != 'Load'; i++)
	{
	}
	Shell.MainMenu.InsertItem(Min(i + 1, Shell.MainMenu.Length), Item);
	`log("main menu: JOIN CO-OP item added at" @ Min(i + 1, Shell.MainMenu.Length - 1) @ "of" @ Shell.MainMenu.Length,, 'CoopMenu');
}

function KeepJoinItem()
{
	local UIShell Shell;

	Shell = UIShell(`SCREENSTACK.GetFirstInstanceOf(class'UIShell'));
	if (Shell != none)
	{
		AddJoinItem(Shell);
	}
}

function AddStatus(UIScreen Screen, float X, float Y, bool bBottomLeft)
{
	local CoopStatusPanel Status;

	Status = Screen.Spawn(class'CoopStatusPanel', Screen).InitStatus();
	if (bBottomLeft)
	{
		Status.AnchorBottomLeft();
	}
	else
	{
		Status.AnchorTopRight();
	}
	Status.SetPosition(X, Y);
}

function OnJoinClicked(UIButton Button)
{
	class'CoopMenu'.static.OpenJoinDialog();
}

function OnHostClicked(UIButton Button)
{
	class'CoopMenu'.static.HostFromAvenger();
	class'CoopMenu'.static.ShowHostAddress();
	Button.Hide();
}

defaultproperties
{
	ScreenClass = none;
}
