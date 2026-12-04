// The small texts of the modal screens: how long ago a recent host was joined ("3 days ago", counted by the civil
// calendar across a month and a year end), the grey line under a soldier in the mission summary (class and missions,
// never the kills), whether the summary has a promotion column (only when a soldier was promoted), an address with its
// port (an IPv6 address in brackets) and the hosting dialog's rows (a missing address in grey), the mods screen's
// build sentence and ids.
// Break: CoopJoinScreen.AgeText counts 30 days to a month from the 28th, or never says "yesterday";
// CoopDebriefScreen.DetailText puts the kills back; CoopHostScreen.WithPort leaves the IPv6 address unbracketed.
class CoopTest_ModalPolish extends CoopScriptTest;

function Run()
{
	local array<CoopDebrief.CoopDebriefSoldier> Saved, Squad;
	local CoopDebrief.CoopDebriefSoldier S;

	ExpectStr("today", class'CoopJoinScreen'.static.AgeText("2026-11-29", "2026-11-29"), "today");
	ExpectStr("yesterday across a month end", class'CoopJoinScreen'.static.AgeText("2026-10-31", "2026-11-01"), "yesterday");
	ExpectStr("a week of days", class'CoopJoinScreen'.static.AgeText("2026-11-22", "2026-11-29"), "1 week ago");
	ExpectStr("days", class'CoopJoinScreen'.static.AgeText("2026-11-26", "2026-11-29"), "3 days ago");
	ExpectStr("weeks", class'CoopJoinScreen'.static.AgeText("2026-11-01", "2026-11-29"), "4 weeks ago");
	ExpectStr("months across a year end", class'CoopJoinScreen'.static.AgeText("2025-12-20", "2026-03-01"), "2 months ago");
	ExpectStr("a leap day counts", class'CoopJoinScreen'.static.AgeText("2024-02-28", "2024-03-01"), "2 days ago");
	ExpectStr("years", class'CoopJoinScreen'.static.AgeText("2023-11-29", "2026-11-29"), "3 years ago");
	ExpectStr("a day after today", class'CoopJoinScreen'.static.AgeText("2026-12-01", "2026-11-29"), "");
	ExpectStr("no date", class'CoopJoinScreen'.static.AgeText("", "2026-11-29"), "");

	S.ClassName = "Ranger";
	S.Missions = 3;
	S.Kills = 12;
	ExpectStr("the soldier's detail line", class'CoopDebriefScreen'.static.DetailText(S), "Ranger, 3 missions");
	S.ClassName = "";
	S.Missions = 1;
	ExpectStr("a soldier without a class", class'CoopDebriefScreen'.static.DetailText(S), "1 mission");
	Saved = class'CoopDebrief'.default.Soldiers;
	Squad.AddItem(S);
	class'CoopDebrief'.default.Soldiers = Squad;
	Expect(!class'CoopDebriefScreen'.static.HasPromotion(), "no promotion column when nobody was promoted");
	S.Promotion = "Sergeant";
	Squad.AddItem(S);
	class'CoopDebrief'.default.Soldiers = Squad;
	Expect(class'CoopDebriefScreen'.static.HasPromotion(), "a promotion column when a soldier was promoted");
	class'CoopDebrief'.default.Soldiers = Saved;

	ExpectStr("an IPv4 address with its port", class'CoopHostScreen'.static.WithPort("192.168.1.20", "7778"), "192.168.1.20:7778");
	ExpectStr("an IPv6 address with its port", class'CoopHostScreen'.static.WithPort("2001:db8::1", "7778"), "[2001:db8::1]:7778");
	ExpectText("an address row", class'CoopHostScreen'.static.RowValue("192.168.1.20", "7778", "not found", ""), "192.168.1.20:7778");
	ExpectText("a missing address", class'CoopHostScreen'.static.RowValue("", "7778", "not found", ""), "not found");
	ExpectText("a missing public address", class'CoopHostScreen'.static.RowValue("", "7778", "your public IP", ""), "your public IP");

	ExpectStr("the build sentence", class'CoopJoin'.static.VersionLine("1a2b3c4d", "5e6f7a8b"),
		"Your co-op mod is a different build from the host's. Both players need the same version.");
	ExpectStr("the build ids", class'CoopJoin'.static.BuildsLine("1a2b3c4d", "5e6f7a8b"), "Your build: 5e6f7a8b. Host's build: 1a2b3c4d.");
	ExpectStr("an unknown build", class'CoopJoin'.static.BuildsLine("", "5e6f7a8b"), "Your build: 5e6f7a8b. Host's build: unknown.");
}
