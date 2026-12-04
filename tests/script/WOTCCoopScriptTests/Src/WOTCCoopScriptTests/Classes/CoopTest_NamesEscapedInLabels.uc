// A player's name with "<" and "&" shows as written in the Flash HTML of the turn banner, a toast and the owner
// buttons (a Steam name may hold them; Flash reads "<3" as the start of a tag).
// Break: CoopTurnBannerPanel.BannerHtml, CoopToastPanel.ToastHtml or UIScreenListener_CoopOwnerButton.SlotName puts
// the name in unescaped.
class CoopTest_NamesEscapedInLabels extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("<3 Kim & Co");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRole'.default.LocalSlotOverride = 0;
	ExpectText("the turn banner", class'CoopTurnBannerPanel'.static.BannerHtml(class'CoopTurnBanner'.static.TurnText(1), "53B45E"),
		"<b>&lt;3 KIM &amp; CO'S TURN</b>");
	class'CoopRoster'.static.JoinRefused(1, " +CoopDummyMod");
	ExpectText("the toast", class'CoopToastPanel'.static.ToastHtml(Toasts(), false),
		"<b>&lt;3 Kim &amp; Co's mods differ: join refused</b>");
	ExpectText("the owner button", class'UIScreenListener_CoopOwnerButton'.static.SlotName(1), "&lt;3 Kim &amp; Co");
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
