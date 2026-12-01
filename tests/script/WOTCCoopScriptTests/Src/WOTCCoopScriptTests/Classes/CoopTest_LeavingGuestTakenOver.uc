// A guest that leaves a mission from its pause menu says so first (CoopLeaving): when its connection closes, its
// soldiers do not wait for it, the host plays them at once and is told so with the guest's name.
// Break: CoopDropWait.GuestLeft gives the leaving guest the drop wait (it ignores Leaving), or the toast is missing.
class CoopTest_LeavingGuestTakenOver extends CoopScriptTest;

function Run()
{
	local CoopDropWait Listener;
	local CoopLeaving Leaving;
	local array<byte> Params;

	HostInMission();
	class'CoopRole'.default.ConnectedSlots = Ints(1);
	Listener = new class'CoopDropWait';
	Listener.OnRemoteCommand("CoopWatching", IntParam(1));
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopLeaving'.const.KIND_QUIT, Params);
	Leaving = new class'CoopLeaving';
	Leaving.OnRemoteCommand("CoopLeaving", Params);
	RollCallUnanswered();
	Expect(!class'CoopDropWait'.static.IsAwaited(1), "the soldiers wait for a guest that left from its pause menu");
	ExpectInt("who gives orders to the guest's soldiers", class'CoopRole'.static.ControllerOf(1), 0);
	ExpectText("toasts", Toasts(), "You play Player 2's soldiers until they are back");
}
