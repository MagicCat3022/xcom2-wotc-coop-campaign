//---------------------------------------------------------------------------------------
//  FILE:    CoopAction_TransferToNewMission.uc
//  PURPOSE: Replaces X2Action_TransferToNewMission (ModClassOverrides), in co-op and in single
//           player. The kismet's Transfer To New Mission waits while a save this machine started
//           is still being written (CoopAutosaveMgr.SaveWriting): the map load would otherwise
//           assert that the old world was not garbage collected. The action holds the
//           visualizer, so the turn cannot go on meanwhile.
//---------------------------------------------------------------------------------------
class CoopAction_TransferToNewMission extends X2Action_TransferToNewMission;

var float MaxSaveWait;   // seconds; the transfer goes ahead after this, whatever the save does

function bool SaveWriting()
{
	local CoopAutosaveMgr SaveMgr;

	SaveMgr = CoopAutosaveMgr(`AUTOSAVEMGR);
	return SaveMgr != none && SaveMgr.SaveWriting();
}

simulated state Executing
{
Begin:
	if (SaveWriting())
	{
		`log("transfer to" @ MissionType @ "waits for the save being written",, 'CoopTactical');
		while (SaveWriting() && ExecutingTime < MaxSaveWait)
		{
			Sleep(0.1f);
		}
		`log("transfer to" @ MissionType @ "waited" @ ExecutingTime @ "s; save written=" $ class'CoopHarness'.static.BoolStr(!SaveWriting()),, 'CoopTactical');
	}
	TransferToNewMission();

	CompleteAction();
}

defaultproperties
{
	MaxSaveWait=60.0
	TimeoutSeconds=70.0
}
