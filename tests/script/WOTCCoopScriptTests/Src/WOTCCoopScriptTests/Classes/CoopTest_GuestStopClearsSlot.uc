// A guest that holds a slot and leaves through CoopLink.GuestStop (Cancel on the joining screen) keeps no slot: the
// engine closes the connection inside Disconnect, and CoopJoin's close handler clears CoopRole.AssignedSlot. A machine
// that held one slot and then hosts would otherwise take its own connections for a host's, and CoopRoster.MySlot and
// CoopSession.GuestAtClose would still say guest. The slot is still set while the close handlers run, so the guest
// is a guest at its own close (CoopSession.GuestAtClose): its old Avenger frames must not overwrite the host's
// campaign (runs 20261201-181853-test_guide_campaign-xglb_tvi, 20261202-041851-test_guide_campaign-ufxe3yal).
// Break: CoopJoin.OnConnectionClosed leaves AssignedSlot set, or CoopLink.GuestStop clears the slot before Disconnect.
class CoopTest_GuestStopClearsSlot extends CoopScriptTest;

var bool bAtClose;

function Run()
{
	local CoopTestNet Net;
	local CoopJoin Join;

	Net = TestNet();
	Net.bClientConnection = true;
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 1;
	class'CoopLink'.default.GuestHost = "10.0.0.9";
	class'CoopLink'.default.GuestPort = 7778;
	class'CoopLink'.default.WantSlot = 1;
	class'CoopLink'.default.bReconnecting = false;
	class'CoopLink'.default.bJoinRetry = false;
	class'CoopMissionLoading'.default.bJoin = false;
	class'CoopLeaving'.default.HostKind = 0;
	class'CoopLeaving'.default.EndedBy = "";
	Join = new class'CoopJoin';
	Net.AddNotifyConnectionClosedDelegate(ProbeClose);
	Net.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);

	class'CoopLink'.static.GuestStop("the player cancelled the join");

	Expect(bAtClose, "the guest was not a guest at its own close, so its old frames could overwrite the host's campaign");
	ExpectInt("the slot after the stop", class'CoopRole'.default.AssignedSlot, 0);
	ExpectInt("the slot the roster reports after the stop", class'CoopRoster'.static.MySlot(), class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	Expect(!class'CoopSession'.static.GuestAtClose(), "a machine that left its host is a guest at a later close");
	Expect(!class'CoopLink'.default.bReconnecting, "the guest reconnects after it stopped");

	class'CoopLink'.default.GuestHost = "";
	class'CoopLink'.default.WantSlot = 0;
	class'CoopLeaving'.default.EndedBy = "";
}

// A close handler that runs before CoopJoin's, as CoopSession's does
function ProbeClose(int ConnectionIdx)
{
	bAtClose = class'CoopSession'.static.GuestAtClose();
}
