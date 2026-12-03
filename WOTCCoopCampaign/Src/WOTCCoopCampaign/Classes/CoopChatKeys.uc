//---------------------------------------------------------------------------------------
//  FILE:    CoopChatKeys.uc
//  PURPOSE: The keys of a chat window the mod did not spawn: a guest's window, which the game builds for it in a
//           mission (UIMultiplayerChatManager, XComPresentationLayer.UIAbilityHUD). Its own Enter sends "ChatMsg" with
//           the Steam name, and the host has no window that listens. This object stands in for the window's raw input
//           handler (CoopChat.TakeKeys): Enter sends the typed line through CoopChat.Submit, Escape and the right
//           mouse button close the row, as the window's own handler does. The window itself stays the game's, in the
//           game's stack, so the game closes it with the mission's HUD.
//           A plain Object; the input's RawInputListener holds it.
//---------------------------------------------------------------------------------------
class CoopChatKeys extends Object;

var UIMultiplayerChatManager Chat;

function bool OnRawKey(Name Key, int ActionMask, bool bCtrl, bool bAlt, bool bShift)
{
	if (Chat == none || !Chat.m_bIsActive)
	{
		return false;
	}
	if (Key == 'Enter')
	{
		class'CoopChat'.static.Submit(Chat, Chat.AS_GetInputText());
	}
	else if (Key == 'Escape' || Key == 'RightMouseButton')
	{
		Chat.CloseChat();
	}
	return true;
}
