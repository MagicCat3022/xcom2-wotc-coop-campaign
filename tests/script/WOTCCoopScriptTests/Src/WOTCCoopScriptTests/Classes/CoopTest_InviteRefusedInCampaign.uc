// A co-op Steam invite from Cleo, accepted away from the main menu: by a guest that plays as player 1 in Ann's campaign
// (a connection to 127.0.0.1:7778), by that guest while it reconnects to Ann between two attempts (Ann builds a mission),
// and by a host with its server open, from a host the invite does not name. A join to another host starts from the main
// menu, so the invite is refused before it touches anything: the reconnect, the connection and the host this game joins
// stay, no attempt starts, and the dialog names the friend and the way. Before, the invite first stopped the reconnect
// (CoopLink.GuestStopTrying), ended this game's Steam session and joined Cleo's lobby, and the guest's join then made no
// attempt with no word on screen. A script test cannot build an invite (its settings are const), so it starts at the
// co-op invite's handling (CoopSteamJoin.JoinCoopInvite).
// Break: CoopSteamJoin.JoinCoopInvite refuses after GuestStopTrying or the session's end, or RefuseInvite lets a host
// with its server open through.
class CoopTest_InviteRefusedInCampaign extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSteamJoin Join;
	local string Refused;

	Net = TestNet();
	GuestWithSlot();
	class'CoopLink'.default.GuestPort = 7778;
	class'CoopLink'.default.bGuestSteam = false;
	class'CoopLink'.default.bJoinRetry = false;
	class'CoopLink'.default.bForcePending = false;
	class'CoopLink'.default.AttemptAt = 0;
	class'CoopLink'.default.InviteRefusedText = "";
	Net.bClientConnection = true;
	Join = new class'CoopSteamJoin';
	Refused = "Cleo invited you. Exit to the main menu first to join their campaign.";

	Join.JoinCoopInvite("Cleo");
	ExpectStr("the dialog after Cleo's invite on Ann's map", class'CoopLink'.default.InviteRefusedText, Refused);
	ExpectInt("connection attempts", Net.ClientsCreated, 0);
	ExpectInt("Ann's connection", int(Net.bClientConnection), 1);
	ExpectStr("the host this game joins", class'CoopLink'.static.JoinTarget(), "127.0.0.1:7778");

	// Ann builds a mission: her close came, and the guest reconnects with no attempt open
	class'CoopLink'.default.InviteRefusedText = "";
	Net.bClientConnection = false;
	class'CoopLink'.default.bReconnecting = true;
	Join.JoinCoopInvite("Cleo");
	Expect(class'CoopLink'.default.bReconnecting, "the reconnect to Ann stopped for Cleo's invite");
	ExpectInt("connection attempts while reconnecting", Net.ClientsCreated, 0);
	ExpectStr("the host this game reconnects to", class'CoopLink'.static.JoinTarget(), "127.0.0.1:7778");
	ExpectStr("the dialog while reconnecting", class'CoopLink'.default.InviteRefusedText, Refused);

	// a host with its server open; the invite does not name its host
	class'CoopLink'.default.InviteRefusedText = "";
	class'CoopLink'.default.bReconnecting = false;
	class'CoopLink'.default.GuestHost = "";
	Net.bServerConnection = true;
	Join.JoinCoopInvite("");
	ExpectStr("the dialog after an unnamed invite on the host's map", class'CoopLink'.default.InviteRefusedText,
		"A Steam friend invited you. Exit to the main menu first to join their campaign.");
	ExpectInt("connection attempts on the host's map", Net.ClientsCreated, 0);

	class'CoopLink'.default.InviteRefusedText = "";
	Net.bServerConnection = false;
}
