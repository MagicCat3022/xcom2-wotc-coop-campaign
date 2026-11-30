//---------------------------------------------------------------------------------------
//  FILE:    CoopAction_TransferToNewMission.uc
//  PURPOSE: Replaces X2Action_TransferToNewMission (ModClassOverrides), in co-op and in single
//           player. The kismet's Transfer To New Mission waits while a save is being serialized
//           (XComOnlineEventMgr.CheckpointIsSerializing). XComOnlineEventMgr.SaveGame adds a copy
//           of the history, outered to the current world, to the root set; the save's completion
//           (OnSaveCompleteInternal) removes it and clears the flag. A map load before then cannot
//           collect the old world: "World ... not cleaned up by garbage collection!" (UnGame.cpp).
//           The action holds the visualizer, so the turn cannot go on meanwhile.
//---------------------------------------------------------------------------------------
class CoopAction_TransferToNewMission extends X2Action_TransferToNewMission;

var float MaxSaveWait;   // seconds; the transfer goes ahead after this, whatever the save does

function bool SaveSerializing()
{
	return `ONLINEEVENTMGR.CheckpointIsSerializing;
}

simulated state Executing
{
Begin:
	if (SaveSerializing())
	{
		`log("transfer to" @ MissionType @ "waits for the save being written",, 'CoopTactical');
		class'CoopStatusLine'.default.bTransferSave = true;
		while (SaveSerializing() && ExecutingTime < MaxSaveWait)
		{
			Sleep(0.1f);
		}
		class'CoopStatusLine'.default.bTransferSave = false;
		`log("transfer to" @ MissionType @ "waited" @ ExecutingTime @ "s; save written=" $ class'CoopHarness'.static.BoolStr(!SaveSerializing()),, 'CoopTactical');
	}
	TransferToNewMission();

	CompleteAction();
}

defaultproperties
{
	MaxSaveWait=60.0
	TimeoutSeconds=70.0
}
