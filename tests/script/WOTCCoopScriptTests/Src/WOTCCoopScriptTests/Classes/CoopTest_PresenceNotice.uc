// An ability the other player used becomes a game notice: the ability's name as the title, "Name . soldier" as the subtitle
// (the target after it), the title bar's state by player. A template this machine does not know shows the name the sender
// gave.
// Break: the entry's pieces are read in the wrong order (the target as the soldier), the subtitle drops the target or
// builds from the slot number, or the title stays empty without the template.
class CoopTest_PresenceNotice extends CoopScriptTest;

function Run()
{
	local string Sent, UnitText, TargetText;

	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	Sent = class'CoopPresence'.static.SplitEntry("NoSuchAbility|Ilyushin|ADVENT Trooper", UnitText, TargetText);
	ExpectStr("the template's name", Sent, "NoSuchAbility");
	ExpectStr("the title of a template this machine lacks", class'CoopPresence'.static.NoticeTitle(none, Sent), "NoSuchAbility");
	ExpectStr("the subtitle with a target", class'CoopPresence'.static.NoticeSubtitle(1, UnitText, TargetText),
		"Bob " $ Chr(183) $ " Ilyushin " $ Chr(183) $ " ADVENT Trooper");
	Sent = class'CoopPresence'.static.SplitEntry("Reload|Ilyushin|", UnitText, TargetText);
	ExpectStr("the subtitle without a target", class'CoopPresence'.static.NoticeSubtitle(0, UnitText, TargetText), "Ann " $ Chr(183) $ " Ilyushin");
	Expect(class'CoopPresence'.static.NoticeState(0) == eUIState_Warning, "the host's bar");
	Expect(class'CoopPresence'.static.NoticeState(1) == eUIState_Good, "player 2's bar");
	Expect(class'CoopPresence'.static.NoticeState(0) != class'CoopPresence'.static.NoticeState(1), "two players, two bars");
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
