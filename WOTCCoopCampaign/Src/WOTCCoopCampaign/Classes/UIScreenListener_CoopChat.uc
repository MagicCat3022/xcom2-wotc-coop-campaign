//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopChat.uc
//  PURPOSE: Keeps the chat window out of the game's own screens (CoopChat.Refresh): every screen that comes, goes or
//           changes focus makes the window read the stack again, and the Avenger's and the mission's HUD run a timer
//           (CoopChat.Tick) that also sizes the framed backing behind the lines and the input row (with its prompt) and posts
//           the notices of lines that arrived while the window was hidden. Only a co-op campaign has a chat window.
//           The campaign turns co-op when the host hosts, which can come after the HUD did (a new campaign, then Host
//           co-op): the HUD's first timer waits for it (ArmTick) and starts the chat's. Without it the backing stayed
//           up over the Armory and no notice went out.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopChat extends UIScreenListener;

const TICK_SECONDS = 0.1f;     // short: the input prompt goes when the first character is typed
const ARM_SECONDS = 0.5f;      // how often a HUD of a campaign that is not co-op yet asks whether it is

event OnInit(UIScreen Screen)
{
	if (UIAvengerHUD(Screen) != none || UITacticalHUD(Screen) != none)
	{
		Screen.SetTimer(ARM_SECONDS, true, nameof(ArmTick), self);
	}
	if (!class'CoopRole'.static.CoopActive())
	{
		return;
	}
	class'CoopChat'.static.Refresh();
}

// The campaign is co-op now: the chat's timer takes over from this one. The HUD comes from the stack, not from a field:
// a field of this listener (a class default) holding the screen kept the old map's world alive, and the next map load
// asserted "World ... not cleaned up by garbage collection" (UnGame.cpp:3107; run 20261204-062500).
function ArmTick()
{
	local XComPresentationLayerBase Pres;
	local UIScreen Hud;

	Pres = class'CoopAvengerFeed'.static.LocalPres();
	if (Pres == none || Pres.ScreenStack == none || !class'CoopRole'.static.CoopActive())
	{
		return;
	}
	Hud = Pres.ScreenStack.GetFirstInstanceOf(class'UIAvengerHUD');
	if (Hud == none)
	{
		Hud = Pres.ScreenStack.GetFirstInstanceOf(class'UITacticalHUD');
	}
	if (Hud == none)
	{
		return;
	}
	Hud.ClearTimer(nameof(ArmTick), self);
	Hud.SetTimer(TICK_SECONDS, true, nameof(ChatTick), self);
	class'CoopChat'.static.Refresh();
}

event OnReceiveFocus(UIScreen Screen)
{
	if (class'CoopRole'.static.CoopActive())
	{
		class'CoopChat'.static.Refresh();
	}
}

event OnLoseFocus(UIScreen Screen)
{
	if (class'CoopRole'.static.CoopActive())
	{
		class'CoopChat'.static.Refresh();
	}
}

// The screen is going: it may still be on the stack in this call.
event OnRemoved(UIScreen Screen)
{
	if (class'CoopRole'.static.CoopActive())
	{
		class'CoopChat'.static.Refresh(Screen);
	}
}

function ChatTick()
{
	class'CoopChat'.static.Tick();
}

defaultproperties
{
	ScreenClass = none;
}
