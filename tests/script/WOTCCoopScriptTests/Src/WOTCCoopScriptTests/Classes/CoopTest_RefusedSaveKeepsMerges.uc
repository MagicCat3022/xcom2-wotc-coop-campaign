// The game can refuse the host's Avenger autosave (AllowSaving: a save list refresh, a fade), and then the save never
// completes. A guest's batch merged before that save stays due for an autosave at once: the refused save holds none of
// it and starts no cooldown.
// Break: CoopAutosaveMgr.SaveStarting counts the merged batches as saved, or starts the cooldown (AutosavedAt), when
// the save starts.
class CoopTest_RefusedSaveKeepsMerges extends CoopScriptTest;

function Run()
{
	HostAutosaveIdle();
	class'CoopAutosaveMgr'.static.GuestMerged();
	class'CoopAutosaveMgr'.static.SaveStarting();
	Expect(class'CoopAutosaveMgr'.static.AvengerSaveDue(), "no Avenger autosave is due after a save that never completed");
}
