// A guest killed over Steam sockets keeps its engine connection for InitialConnectTimeout (180 s), and the host holds
// histories and merges for every connection in the list. Once the guest's Steam session is closed and the roll call
// finds it gone, the host closes that guest's connection: the connection delegates run for its entry, and the entry
// leaves the list. The other guest's connection stays.
// Break: CoopSteamJoin.HostGuestGone leaves the entry in the network manager's list.
class CoopTest_SteamDropClosesConnection extends CoopScriptTest;

var array<int> ClosedIdx;

function OnClosed(int ConnectionIdx)
{
	ClosedIdx.AddItem(ConnectionIdx);
}

function Run()
{
	local XComGameStateNetworkManager NetMgr;
	local int i;

	HostInMission();
	class'CoopLink'.default.bHostSteam = true;
	class'CoopSteamJoin'.default.GuestSteamIds.Length = 0;
	class'CoopSteamJoin'.default.GuestLoginNames.Length = 0;
	class'CoopSteamJoin'.default.SessionUp.Length = 0;
	class'CoopSteamJoin'.default.GuestSteamIds[1] = "76561190000000001";
	class'CoopSteamJoin'.default.GuestLoginNames[1] = "Guest A";
	class'CoopSteamJoin'.default.SessionUp[1] = 0;
	class'CoopSteamJoin'.default.SessionUp[2] = 1;
	class'CoopRoster'.default.PlayerNames[2] = "Guest B";
	NetMgr = `XCOMNETMANAGER;
	NetMgr.Connections.Length = 2;
	NetMgr.Connections[0].ConnectedPlayerName = "Guest B";
	NetMgr.Connections[1].ConnectedPlayerName = "Guest A";
	NetMgr.AddNotifyConnectionClosedDelegate(OnClosed);
	class'CoopRole'.default.ConnectedSlots = Ints(1, 2);
	class'CoopRole'.default.RollToken = 1;
	class'CoopRole'.default.RollReplies = Ints(2);
	class'CoopRole'.static.RollCallDone();

	ExpectInt("connections left", NetMgr.Connections.Length, 1);
	for (i = 0; i < NetMgr.Connections.Length; i++)
	{
		ExpectStr("connection left", NetMgr.Connections[i].ConnectedPlayerName, "Guest B");
	}
	ExpectInts("connections the close delegates got", ClosedIdx, Ints(1));
	ExpectStr("the gone guest's Steam id", class'CoopSteamJoin'.default.GuestSteamIds[1], "");
}
