// The co-op tag says how many players there are and then what matters most: the holder of command on the Avenger, that a
// host with no guest waits for players, that this game rejoins. A guest alone says the count only, and a screen off
// the Avenger (the main menu) says no holder.
// Break: CoopPlayersPanel.TagTextOf puts the holder first, drops the host's wait, or names a holder off the Avenger.
class CoopTest_TagText extends CoopScriptTest;

function Run()
{
	local string Dot;

	Dot = " " $ Chr(183) $ " ";
	ExpectStr("two players, Ann has command", class'CoopPlayersPanel'.static.TagTextOf(2, false, true, true, "Command: Ann"),
		"Co-op (2)" $ Dot $ "Command: Ann");
	ExpectStr("a host with no guest", class'CoopPlayersPanel'.static.TagTextOf(1, false, false, true, "Command: you"),
		"Co-op (1)" $ Dot $ "Waiting for players");
	ExpectStr("a guest alone", class'CoopPlayersPanel'.static.TagTextOf(1, false, true, true, "Command: Ann"), "Co-op (1)");
	ExpectStr("rejoining", class'CoopPlayersPanel'.static.TagTextOf(3, true, true, true, "Command: Ann"),
		"Co-op (3)" $ Dot $ "Rejoining");
	ExpectStr("off the Avenger", class'CoopPlayersPanel'.static.TagTextOf(2, false, false, false, "Command: you"), "Co-op (2)");
}
