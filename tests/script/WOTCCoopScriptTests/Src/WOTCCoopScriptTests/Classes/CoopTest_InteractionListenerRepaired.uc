// An interactive object in play with its interaction left gets its 'ObjectInteraction' listener back when the event
// manager has lost it (CoopListenerRepair.RepairListeners, which every mission load and every received history run).
// The live Gatecrasher autosave held no listener of the monument (XComGameState_InteractiveObject.OnBeginTacticalPlay
// registers it once, as the mission begins): the X4 planted on it fired no Kismet event, and the mission never ended.
// Break: RepairObjectListeners leaves interactive objects out.
class CoopTest_InteractionListenerRepaired extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_InteractiveObject Monument;
	local Object SourceObj;

	Frame = NewFrame();
	Monument = XComGameState_InteractiveObject(Frame.CreateNewStateObject(class'XComGameState_InteractiveObject'));
	Monument.MaxInteractionCount = 1;
	Monument.bInPlay = true;
	Submit(Frame);
	SourceObj = Monument;
	Expect(!`XEVENTMGR.IsRegistered(SourceObj, 'ObjectInteraction', ELD_OnStateSubmitted, Monument.OnObjectInteraction),
		"setup: the monument listens for its interaction before the repair");

	class'CoopListenerRepair'.static.RepairListeners("script test");

	Expect(`XEVENTMGR.IsRegistered(SourceObj, 'ObjectInteraction', ELD_OnStateSubmitted, Monument.OnObjectInteraction),
		"the monument has no 'ObjectInteraction' listener after the repair");
}
