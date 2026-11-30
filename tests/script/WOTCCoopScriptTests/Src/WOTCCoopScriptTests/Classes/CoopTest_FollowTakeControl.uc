// The bar's "Take control" ends follow mode and asks for control as the baton panel's button does.
// Break: CoopFollow.TakeControl sends the request and leaves follow mode on.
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
	Expect(!class'CoopFollow'.static.IsFollowing(), "still following after Take control");
	Expect(class'CoopSession'.default.bRequestSent, "Take control sent no baton request");
	class'CoopSession'.default.bRequestSent = false;
	class'CoopRole'.default.LocalSlotOverride = -1;
}
