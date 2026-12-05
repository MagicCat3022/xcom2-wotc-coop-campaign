//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopMenu.uc
//  PURPOSE: The player-facing co-op buttons (CoopMenu does the work):
//             main menu (UIShell and subclasses): "JOIN CO-OP" in the menu's bar of buttons, and the status line;
//             Avenger HUD, not for a guest: "Host co-op", "Host address" once hosting (CoopHostButton), and the status
//             line;
//             mission HUD (UITacticalHUD) of a co-op campaign: the chat window gets ready, and a guest's window (the game
//             built it before the HUD) takes the co-op keys (CoopChat.Warm). There is no chat button: the key H opens
//             the row (CoopTacticalController), and the Control box and the follow bar have a Chat button.
//           A guest whose Avenger or mission HUD opens has reached the host's campaign: the Join co-op screen lists
//           that host from then on (CoopGuestMemory). The main menu and both HUDs make CoopSaveWatch hear the saves
//           the game writes; the main menu opens before any campaign, so the first save of a process is heard too.
//           The main menu and both HUDs make CoopSteamJoin take Steam invites over from the game's handler.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopMenu extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	local UIShell Shell;

	if (UIShell(Screen) != none || UIAvengerHUD(Screen) != none || UITacticalHUD(Screen) != none)
	{
		class'CoopSaveWatch'.static.Watch();
		class'CoopSteamJoin'.static.Init();
	}
	Shell = UIShell(Screen);
	if (Shell != none)
	{
		class'CoopChat'.static.Reset();   // no session reaches the main menu with lines or an open request waiting
		class'CoopAvengerFeed'.static.Reset();
		AddJoinItem(Shell);
		// the shell builds its bar again (UpdateMenu: UIFinalShell after a login or the challenge data) and drops
		// every item it did not create
		Shell.SetTimer(0.5f, true, nameof(KeepJoinItem), self);
		// above the menu's bar of buttons (its top at UI y -55 from the bottom), also when the news ticker lifts the bar
		// 30 px (UIShell.SetTicker) and a gamepad's bumper icons sit 20 px above it
		AddStatus(Screen, 40, -130, true);
	}
	else if (UIAvengerHUD(Screen) != none)
	{
		if (class'CoopRole'.static.IsGuest())
		{
			class'CoopGuestMemory'.static.JoinedCampaign();
		}
		class'CoopLink'.static.HostLoadedGame("the Avenger");    // a co-op campaign's save: host again
		if (!class'CoopRole'.static.IsGuest())
		{
			Screen.Spawn(class'CoopHostButton', Screen).InitHostButton();
		}
		AddStatus(Screen, -720, 210, false);
		// the chat window waits for the connection and the presentation, then stays ready
		Screen.SetTimer(1.0f, true, nameof(WarmAvengerChat), self);
	}
	else if (UITacticalHUD(Screen) != none)
	{
		if (class'CoopRole'.static.IsGuest())
		{
			class'CoopGuestMemory'.static.JoinedCampaign();
		}
		// armed also for a campaign that turns co-op later (the first mission of a new co-op campaign)
		Screen.SetTimer(1.0f, true, nameof(WarmMissionChat), self);
	}
}

// The chat window gets ready once the campaign is co-op and connected (CoopChat.Warm), then the HUD's timer ends.
function WarmAvengerChat()
{
	if (class'CoopRole'.static.CoopActive() && class'CoopSession'.static.IsConnected() && class'CoopChat'.static.Warm()
		&& `HQPRES.m_kAvengerHUD != none)
	{
		`HQPRES.m_kAvengerHUD.ClearTimer(nameof(WarmAvengerChat), self);
	}
}

function WarmMissionChat()
{
	if (class'CoopSession'.static.IsConnected() && class'CoopChat'.static.Warm() && `PRES.m_kTacticalHUD != none)
	{
		`PRES.m_kTacticalHUD.ClearTimer(nameof(WarmMissionChat), self);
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

defaultproperties
{
	ScreenClass = none;
}
