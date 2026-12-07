// The co-op screen's player rows say the state that matters most: a wait of the mission for a guest (with its time away)
// before what the roster says, a guest who left before the host playing for them, and in a mission whose turn it is.
// A row names its player; this player's own row has the game's name before the roster knows one (the host before it
// hosts). The soldiers column lists the squad's soldiers of each owner, three names and a count. The Steam row follows
// the hosting dialog's states.
// Break: CoopLobbyScreen.StateText checks the roster before the wait, bAway before the roster's left, or drops the
// activity's case change; RowName gives the slot label for this player's own row with no roster name, or the game's name
// over the roster's; SoldiersOf lists another owner's soldier; SoldierText cuts at another count; SteamAction labels
// a hosted Switch as an invite, or leaves Starting on.
class CoopTest_LobbyRows extends CoopScriptTest;

function Run()
{
	local CoopLobbyScreen.CoopLobbyAction Entry;
	local array<string> Names;
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local string Colour;
	local int Connected, Gone, Reconnecting, Dropped, Loading;
	local string TestName;
	local array<string> PlayerNames;

	Connected = class'CoopRoster'.const.PS_CONNECTED;
	Gone = class'CoopRoster'.const.PS_LEFT;
	Reconnecting = class'CoopRoster'.const.PS_RECONNECTING;
	Dropped = class'CoopDropWait'.const.PHASE_RECONNECTING;
	Loading = class'CoopDropWait'.const.PHASE_LOADING;

	ExpectStr("the host's own row, hosting", class'CoopLobbyScreen'.static.StateText(Connected, true, true, true, 0, 0,
		false, false, false, "", Colour), "hosting");
	ExpectStr("the host's own row, not hosting", class'CoopLobbyScreen'.static.StateText(Connected, true, true, false, 0, 0,
		false, false, false, "", Colour), "not hosting");
	ExpectStr("a guest's own row", class'CoopLobbyScreen'.static.StateText(Connected, true, false, false, 0, 0,
		false, true, false, "", Colour), "connected");
	ExpectStr("a dropped guest the mission waits for", class'CoopLobbyScreen'.static.StateText(Reconnecting, false, false,
		true, Dropped, 151, true, true, false, "", Colour), "dropped 2:31 ago");
	ExpectStr("a loading guest the mission waits for", class'CoopLobbyScreen'.static.StateText(Connected, false, false,
		true, Loading, 92, false, true, false, "", Colour), "loading, 1:32 so far");
	ExpectStr("a guest who left, the host playing for them", class'CoopLobbyScreen'.static.StateText(Gone, false, false,
		true, 0, 0, true, true, false, "", Colour), "left");
	ExpectStr("a guest the host plays for", class'CoopLobbyScreen'.static.StateText(Connected, false, false, true, 0, 0,
		true, true, true, "", Colour), "away, you play for them");
	ExpectStr("a guest in their turn", class'CoopLobbyScreen'.static.StateText(Connected, false, false, true, 0, 0,
		false, true, true, "", Colour), "playing");
	ExpectStr("a guest in another player's turn", class'CoopLobbyScreen'.static.StateText(Connected, false, false, true, 0, 0,
		false, true, false, "", Colour), "watching");
	ExpectStr("a guest in the Armory", class'CoopLobbyScreen'.static.StateText(Connected, false, false, true, 0, 0,
		false, false, false, "In the Armory", Colour), "in the Armory");
	ExpectStr("a guest looking around", class'CoopLobbyScreen'.static.StateText(Connected, false, false, true, 0, 0,
		false, false, false, class'CoopActivity'.const.IDLE_TEXT, Colour), "connected");

	TestName = class'CoopRoster'.default.TestName;
	PlayerNames = class'CoopRoster'.default.PlayerNames;
	class'CoopRoster'.default.TestName = "Ann";
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	ExpectStr("the host's own row before it hosts", class'CoopLobbyScreen'.static.RowName(0, true), "Ann");
	class'CoopRoster'.default.PlayerNames[0] = "Ann K";
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	ExpectStr("this player's own row with a roster name", class'CoopLobbyScreen'.static.RowName(0, true), "Ann K");
	ExpectStr("another player's row", class'CoopLobbyScreen'.static.RowName(1, false), "Bob");
	ExpectStr("another player's row with no name", class'CoopLobbyScreen'.static.RowName(2, false), "Player 3");
	class'CoopRoster'.default.TestName = TestName;
	class'CoopRoster'.default.PlayerNames = PlayerNames;

	Names.AddItem("Kim");
	Names.AddItem("Ito");
	Names.AddItem("Zhang");
	ExpectStr("three soldiers", class'CoopLobbyScreen'.static.SoldierText(Names), "Kim, Ito, Zhang");
	Names.AddItem("Diaz");
	Names.AddItem("Moss");
	ExpectStr("five soldiers", class'CoopLobbyScreen'.static.SoldierText(Names), "Kim, Ito, Zhang +2");

	Frame = NewFrame();
	XComHQ = AddSquadCampaign(Frame);
	XComHQ.Squad[0] = Soldier(Frame, 0, "Kim").GetReference();
	XComHQ.Squad[1] = Soldier(Frame, 1, "Ito").GetReference();
	XComHQ.Squad.AddItem(Soldier(Frame, 0, "Diaz").GetReference());
	XComHQ.Squad.AddItem(Soldier(Frame, class'CoopOwnership'.const.NO_OWNER, "Moss").GetReference());
	Submit(Frame);
	ExpectStr("the host's soldiers on the Avenger", class'CoopLobbyScreen'.static.SoldiersOf(0, false), "Kim, Diaz");
	ExpectStr("the guest's soldiers on the Avenger", class'CoopLobbyScreen'.static.SoldiersOf(1, false), "Ito");
	ExpectStr("a third player's soldiers on the Avenger", class'CoopLobbyScreen'.static.SoldiersOf(2, false), "");

	Entry = class'CoopLobbyScreen'.static.SteamAction('Invite', false);
	ExpectStr("the Steam row before hosting", Entry.Label @ Entry.bDisabled, "Invite a Steam friend False");
	Entry = class'CoopLobbyScreen'.static.SteamAction('Switch', true);
	ExpectStr("the Steam row of a server for direct IP", Entry.Label @ Entry.bDisabled, "Switch to Steam invites False");
	Entry = class'CoopLobbyScreen'.static.SteamAction('Starting', true);
	ExpectStr("the Steam row while Steam starts", Entry.bDisabled @ Entry.Why, "True"
		@ class'CoopHostScreen'.static.WhyOff('Starting'));
	Entry = class'CoopLobbyScreen'.static.SteamAction('Hidden', false);
	ExpectStr("no Steam row without Steam", string(Entry.Action), "None");
}

// A unit of player Owner (NO_OWNER: nobody's) named "Ann <Last>"
static function XComGameState_Unit Soldier(XComGameState Frame, int Owner, string Last)
{
	local XComGameState_Unit Unit;

	Unit = AddUnit(Frame, Owner);
	Unit.SetUnitName("Ann", Last, "");
	return Unit;
}
