//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopChat.uc
//  PURPOSE: Keeps the chat window out of the game's own screens (CoopChat.Refresh): every screen that comes, goes or
//           changes focus makes the window read the stack again, and the Avenger's and the mission's HUD run a timer
//           (CoopChat.Tick) that also sizes the framed backing behind the lines and the input row (with its prompt) and posts
//           the notices of lines that arrived while the window was hidden. Only a co-op campaign has a chat window.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopChat extends UIScreenListener;

const TICK_SECONDS = 0.1f;     // short: the input prompt goes when the first character is typed

event OnInit(UIScreen Screen)
{
	if (!class'CoopRole'.static.CoopActive())
	{
		return;
	}
	if (UIAvengerHUD(Screen) != none || UITacticalHUD(Screen) != none)
	{
		Screen.SetTimer(TICK_SECONDS, true, nameof(ChatTick), self);
	}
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
