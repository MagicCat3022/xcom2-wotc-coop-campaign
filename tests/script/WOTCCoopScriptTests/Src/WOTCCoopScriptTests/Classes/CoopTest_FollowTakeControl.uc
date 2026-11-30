// The bar's control button asks for control as the baton panel's button does, and the player follows on until control
// arrives (CoopTest_FollowBatonStops), so a No leaves the player following.
// Break: CoopFollow.TakeControl stops following before it sends the request.
class CoopTest_FollowTakeControl extends CoopScriptTest;

function Run()
{
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.LocalSlotOverride = 1;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopSession'.default.bHasBaton = false;
	class'CoopSession'.default.bRequestSent = false;
	class'CoopFollow'.default.bFollowing = false;
	class'CoopFollow'.static.Start(0);

	class'CoopFollow'.static.TakeControl();
	Expect(class'CoopFollow'.static.IsFollowing(), "stopped following before control arrived");
	Expect(class'CoopSession'.default.bRequestSent, "Take control sent no baton request");
	class'CoopFollow'.default.bFollowing = false;
	class'CoopSession'.default.bRequestSent = false;
	class'CoopRole'.default.LocalSlotOverride = -1;
}
