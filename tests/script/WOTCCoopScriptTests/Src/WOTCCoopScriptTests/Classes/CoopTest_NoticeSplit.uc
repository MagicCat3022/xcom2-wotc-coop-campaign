// A line of the Avenger feed or a toast shows as a notice with a short title and a body, as the chat's notices do: the
// player the line names is the title (or the words before a ": " that fit it), the rest is the body with a capital, cut at a word boundary. A text cuts at the last
// space before the limit, not inside a word. The co-op panel shows nothing at the right of a player who looks around the
// Avenger, and the state or the activity of any other.
// Break: CoopAvengerFeed.SplitLine cuts the title or the body inside a word, names the wrong player for "Ann Lee", or
// gives a refusal toast no title; CoopChat.CutText cuts inside a word; CoopPlayersPanel.ValueOf shows the idle text.
class CoopTest_NoticeSplit extends CoopScriptTest;

function ExpectSplit(string What, string Line, string ExpectedTitle, string ExpectedBody)
{
	local string Title, Body;

	class'CoopAvengerFeed'.static.SplitLine(Line, Title, Body);
	ExpectStr(What $ " title", Title, ExpectedTitle);
	ExpectStr(What $ " body", Body, ExpectedBody);
}

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	class'CoopRoster'.default.PlayerNames.AddItem("Ann Lee");
	ExpectSplit("a short line", "Ann is flying to Operation Blood Saga", "Ann", "Is flying to Operation Blood Saga");
	ExpectSplit("the longer name", "Ann Lee joined the campaign", "Ann Lee", "Joined the campaign");
	ExpectSplit("a long line", "Bob equipped Plated Armor and a Medikit on Rk. Anna Ilyushina", "Bob", "Equipped Plated Armor and a Medikit on...");
	ExpectSplit("the game's own line", "XCOM finished research", "XCOM", "Finished research");
	ExpectSplit("a refusal", "Cleo's mods differ: join refused", "Join refused", "Cleo's mods differ");
	ExpectSplit("a refusal for another build", "Cleo's mods differ: join refused (co-op mod version 1a2b3c4d, yours 5e6f7a8b)", "Join refused", "Cleo's co-op mod differs");
	ExpectSplit("a toast with its title", "Out of sync: loading the host's campaign", "Out of sync", "Loading the host's campaign");
	ExpectSplit("a scan toast", "Cleo's scan stopped: you took command for Kim's loadout", "Cleo's scan stopped", "You took command for Kim's loadout");
	ExpectSplit("a colon inside a line", "Bob is away: you play for them", "Bob is away", "You play for them");
	ExpectSplit("a long name cuts the title", "Ann Lee did not return: the host plays for them", "Ann Lee did not return", "The host plays for them");
	ExpectSplit("a colon too far in for a title", "The host did not come back for a long long while: x", "Co-op", "The host did not come back for a long...");
	ExpectSplit("a line of nobody", "You have command", "Co-op", "You have command");

	ExpectStr("a cut at the last space", class'CoopChat'.static.CutText("I will finish the research first, then the rest", 30), "I will finish the research...");
	ExpectStr("a cut without the comma", class'CoopChat'.static.CutText("Heading to the Armory too, then the rest", 30), "Heading to the Armory too...");
	ExpectStr("one long word", class'CoopChat'.static.CutText("Supercalifragilisticexpialidocious", 30), "Supercalifragilisticexpialidoc...");
	ExpectStr("a short text", class'CoopChat'.static.CutText("Squad is ready", 30), "Squad is ready");

	ExpectStr("an idle player has no value", class'CoopPlayersPanel'.static.ValueOf(class'CoopActivity'.const.IDLE_TEXT, class'CoopRoster'.const.PS_CONNECTED, "connected"), "");
	ExpectText("a busy player's activity", class'CoopPlayersPanel'.static.ValueOf("In the Armory", class'CoopRoster'.const.PS_CONNECTED, "connected"), "In the Armory");
	ExpectText("a rejoining player's state", class'CoopPlayersPanel'.static.ValueOf("", class'CoopRoster'.const.PS_RECONNECTING, "rejoining"), "rejoining");
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
