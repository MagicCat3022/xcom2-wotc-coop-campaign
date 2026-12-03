//---------------------------------------------------------------------------------------
//  FILE:    CoopChatWindow.uc
//  PURPOSE: The game's multiplayer chat window (UIMultiplayerChatManager: a log with an input row, opened by
//           OpenChat) as the co-op chat's window. CoopChat spawns it where a machine has none: on the host, whose
//           mission is built with the server closed (the game builds the window only for a multiplayer game), and on
//           the Avenger. A guest in a mission keeps the window the game built for it (CoopChat.GetWindow).
//           What differs from the game's window: Enter sends the line through CoopChat.Submit, as the player's slot
//           ("CoopChat"), so every machine shows the co-op name and the player's colour; the game's own send is the
//           Steam name in "ChatMsg", which nobody here listens to. Lines that arrive before the window's Flash clip
//           has loaded wait for it, and so does an open request.
//           The window sits in the modal movie and not on the screen stack, as the tooltips and the Avenger HUD do
//           (UIMovie.MoveScreenToTop): a screen pushed onto the stack takes the focus from the HUD under it. Its
//           keys come from the input's raw handler, and its text field from its movie, not from the stack.
//---------------------------------------------------------------------------------------
class CoopChatWindow extends UIMultiplayerChatManager;

var array<string> PendingLines;   // Flash HTML lines that came before OnInit
var bool bOpenWhenReady;          // an open request that came before OnInit

simulated function OnInit()
{
	local string Line;

	super.OnInit();   // closes the input row
	foreach PendingLines(Line)
	{
		AS_AppendText(Line);
	}
	PendingLines.Length = 0;
	if (bOpenWhenReady)
	{
		bOpenWhenReady = false;
		OpenChat();
	}
}

// One line of the log, as the player sees it.
simulated function AddHtml(string Html)
{
	if (bIsInited)
	{
		AS_AppendText(Html);
	}
	else
	{
		PendingLines.AddItem(Html);
	}
}

simulated function OpenChat()
{
	if (!bIsInited)
	{
		bOpenWhenReady = true;
		return;
	}
	super.OpenChat();
}

// Enter (RawInputHandler): the typed line goes out as the co-op chat's, and the row closes.
simulated function bool OnAccept(optional string arg = "")
{
	class'CoopChat'.static.Submit(self, AS_GetInputText());
	return true;
}
