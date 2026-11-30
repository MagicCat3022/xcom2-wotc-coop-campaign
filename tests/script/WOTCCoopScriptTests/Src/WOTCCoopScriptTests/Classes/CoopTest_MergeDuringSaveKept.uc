// A guest's batch that merges while the host's Avenger autosave is written is not in that save. The written save
// starts the cooldown (AvengerAutosaveSeconds, 60 s); once it has passed, that batch is due for the next autosave.
// The test moves the save's time back by AvengerAutosaveSeconds in place of waiting that long.
// Break: CoopAutosaveMgr.SaveWritten counts the batches merged up to the save's end as saved, not those up to its
// start; or it starts no cooldown.
class CoopTest_MergeDuringSaveKept extends CoopScriptTest;

function Run()
{
	HostAutosaveIdle();
	class'CoopAutosaveMgr'.static.GuestMerged();
	class'CoopAutosaveMgr'.static.SaveStarting();
	class'CoopAutosaveMgr'.static.GuestMerged();
	class'CoopAutosaveMgr'.static.SaveWritten(true);
	Expect(!class'CoopAutosaveMgr'.static.AvengerSaveDue(), "an Avenger autosave is due within 60 s of the last save written");

	class'CoopAutosaveMgr'.default.AutosavedAt -= class'CoopAutosaveMgr'.default.AvengerAutosaveSeconds;
	Expect(class'CoopAutosaveMgr'.static.AvengerSaveDue(), "no Avenger autosave is due for the batch merged during the last save");
}
