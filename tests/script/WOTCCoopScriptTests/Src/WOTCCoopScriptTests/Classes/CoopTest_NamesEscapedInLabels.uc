// A player's name with "<" and "&" shows as written in the Flash HTML of a toast and the owner buttons, and without
// them on the game's turn overlay bar, which takes the text as it is (a Steam name may hold them; Flash reads "<3" as
// the start of a tag).
// Break: CoopToastPanel.ToastHtml or UIScreenListener_CoopOwnerButton.SlotName puts the name in unescaped, or
// CoopTurnBanner.Draw passes the turn text to the overlay without CoopTurnCounter.Clean.
class CoopTest_NamesEscapedInLabels extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("<3 Kim & Co");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRole'.default.LocalSlotOverride = 0;
	ExpectStr("the turn banner", class'CoopTurnCounter'.static.Clean(class'CoopTurnBanner'.static.TurnText(1)), "3 KIM  CO'S TURN");
	class'CoopRoster'.static.JoinRefused(1, " +CoopDummyMod");
	ExpectText("the toast", class'CoopToastPanel'.static.ToastHtml(Toasts(), false),
		"<b>&lt;3 Kim &amp; Co's mods differ: join refused</b>");
	ExpectText("the owner button", class'UIScreenListener_CoopOwnerButton'.static.SlotName(1), "&lt;3 Kim &amp; Co");
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
