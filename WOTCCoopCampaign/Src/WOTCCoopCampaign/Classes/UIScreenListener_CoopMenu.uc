//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopMenu.uc
//  PURPOSE: The player-facing co-op buttons (CoopMenu does the work):
//             main menu (UIShell and subclasses): "Join co-op" and the status line;
//             Avenger HUD, not for a guest: "Host co-op", "Host address" once hosting (CoopHostButton), and the status
//             line.
//           A guest whose Avenger or mission HUD opens has reached the host's campaign: the Join co-op screen lists
//           that host from then on (CoopGuestMemory). The main menu and both HUDs make CoopSaveWatch hear the saves
//           the game writes; the main menu opens before any campaign, so the first save of a process is heard too.
//           The main menu and both HUDs make CoopSteamJoin take Steam invites over from the game's handler.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopMenu extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	local UIButton Button;

	if (UIShell(Screen) != none || UIAvengerHUD(Screen) != none || UITacticalHUD(Screen) != none)
	{
		class'CoopSaveWatch'.static.Watch();
		class'CoopSteamJoin'.static.Init();
	}
	if (UIShell(Screen) != none)
	{
		Button = Screen.Spawn(class'UIButton', Screen);
		Button.InitButton('CoopJoinButton', "Join co-op", OnJoinClicked);
		Button.AnchorBottomLeft();
		Button.SetPosition(40, -110);
		AddStatus(Screen, 40, -70, true);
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
	}
	else if (UITacticalHUD(Screen) != none && class'CoopRole'.static.IsGuest())
	{
		class'CoopGuestMemory'.static.JoinedCampaign();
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
