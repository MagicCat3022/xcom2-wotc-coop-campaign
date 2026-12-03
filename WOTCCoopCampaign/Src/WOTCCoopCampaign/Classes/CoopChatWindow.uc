//---------------------------------------------------------------------------------------
//  FILE:    CoopChatWindow.uc
//  PURPOSE: The game's multiplayer chat window (UIMultiplayerChatManager: a log with an input row, opened by
//           OpenChat) as the co-op chat's window. CoopChat spawns it where a machine has none: on the host, whose
//           mission is built with the server closed (the game builds the window only for a multiplayer game), and on
//           the Avenger. A guest in a mission keeps the window the game built for it (CoopChat.GetWindow).
//           What differs from the game's window: Enter sends the line through CoopChat.Submit, as the player's slot
//           ("CoopChat"), so every machine shows the co-op name and the player's colour. The game's own send is the
//           Steam name in "ChatMsg": this window neither sends nor listens for it, and adds no raw input handler to
//           the input's list (CoopChat.TakeKeys sets the listener at each open), so closing a screen that added its
//           own (Key Bindings) finds its handler on top of the list.
//           Lines and an open request that came before the window's Flash clip had loaded are handed over in OnInit
//           (CoopChat.Flush).
//           The window sits in the modal movie and not on the screen stack, as the tooltips and the Avenger HUD do
//           (UIMovie.MoveScreenToTop): a screen pushed onto the stack takes the focus from the HUD under it. Its
//           keys come from the input's raw handler, and its text field from its movie, not from the stack.
//---------------------------------------------------------------------------------------
class CoopChatWindow extends UIMultiplayerChatManager;

// UIScreen's, not the game's chat window's: that one adds a raw input handler and a network delegate.
simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	super(UIScreen).InitScreen(InitController, InitMovie, InitName);
}

simulated function OnInit()
{
	super.OnInit();   // closes the input row
	class'CoopChat'.static.Flush(self);
}

event Destroyed()
{
	super(UIScreen).Destroyed();
}

// Enter (RawInputHandler): the typed line goes out as the co-op chat's, and the row closes.
simulated function bool OnAccept(optional string arg = "")
{
	class'CoopChat'.static.Submit(self, AS_GetInputText());
	return true;
}
