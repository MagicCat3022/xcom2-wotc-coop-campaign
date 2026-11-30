//---------------------------------------------------------------------------------------
//  FILE:    CoopStrategyRuleset.uc
//  PURPOSE: Strategy ruleset used by CoopHeadquartersGame. While connected, a player who
//           does not hold the baton must not create game state objects: the new object
//           takes the next ObjectID, which the baton holder does not know about and hands
//           out again; its merge state then silently replaces the local object (seen in
//           test "client-local-alloc"). Such frames are rejected here. Frames that only
//           change existing objects (UI bookkeeping: alert seen, entered facility...) pass;
//           the baton holder's merges overwrite them. A frame that starts a scan is rejected
//           too: the scan waits for the baton (CoopEditGate.HoldGeoAction). So is a Geoscape
//           pause frame: the history's clock is the holder's. So are the frames a follower's
//           mirrored room writes as it opens (CoopFollowRooms.DropsFrame).
//---------------------------------------------------------------------------------------
class CoopStrategyRuleset extends X2StrategyGameRuleset;

simulated function bool SubmitGameStates(array<XComGameState> NewStates)
{
	local XComGameState NewState;
	local int NewObjectID;

	if (class'CoopSession'.static.IsConnected() && !class'CoopSession'.default.bHasBaton && !class'CoopSession'.default.bApplyingRemote)
	{
		// a scan runs on the clock of the Geoscape that starts it, and only the holder's clock runs (CoopGeoWatch).
		// The Scan button, the scan key and the alerts' "scan" buttons all start it in this frame
		// (XComGameState_HeadquartersXCom.ToggleSiteScanning); a watcher has no scan of its own to stop.
		if (HasChange(NewStates, "Update Scanning Site"))
		{
			`log("blocked frame without baton (starts a scan)",, 'CoopCampaign');
			foreach NewStates(NewState)
			{
				CachedHistory.CleanupPendingGameState(NewState);
			}
			class'CoopEditGate'.static.HoldGeoAction('Scan');
			return false;
		}
		// the holder's clock reaches the history in its pause frames and at a grant (CoopSession.CommitClock). A
		// watcher's Geoscape pauses each time its map loses focus, and its pause frame would put the clock it last
		// received (CoopGeoWatch) into its own history alone
		if (HasChange(NewStates, "Geoscape Pause"))
		{
			`log("dropped frame without baton (Geoscape Pause): the history keeps the holder's clock",, 'CoopCampaign');
			foreach NewStates(NewState)
			{
				CachedHistory.CleanupPendingGameState(NewState);
			}
			return false;
		}
		// a follower opens the holder's screens read-only, and some of them write a frame as they open or rebuild
		if (class'CoopFollowLists'.static.DropsFrame(NewStates) || class'CoopFollowRooms'.static.DropsFrame(NewStates))
		{
			foreach NewStates(NewState)
			{
				`log("dropped frame while following:" @ NewState.GetContext().SummaryString(),, 'CoopFollow');
				class'CoopFollow'.default.DroppedFrames++;
				CachedHistory.CleanupPendingGameState(NewState);
			}
			return false;
		}
		foreach NewStates(NewState)
		{
			NewObjectID = FindNewObject(NewState);
			if (NewObjectID != 0)
			{
				`log("blocked frame without baton (creates object " $ NewObjectID $ "):" @ NewState.GetContext().SummaryString(),, 'CoopCampaign');
				foreach NewStates(NewState)
				{
					CachedHistory.CleanupPendingGameState(NewState);
				}
				return false;
			}
		}
	}
	if (class'CoopClockHandOver'.static.GuestLossToHost(NewStates)) return false;
	// squad slot ownership: undoes illegal slot changes in the pending frames (the partner's frames were checked on their side)
	if (!class'CoopSession'.default.bApplyingRemote)
	{
		class'CoopSquadRules'.static.CheckAndClaim(NewStates);
	}
	return super.SubmitGameStates(NewStates);
}

event PostBeginPlay()
{
	super.PostBeginPlay();
	`log("strategy ruleset active",, 'CoopCampaign');
}

// ObjectID of the first object created in this state, or 0. A created object has no
// previous version (the history already resolves the pending state's new IDs, so
// GetGameStateForObjectID cannot tell new objects apart).
simulated function int FindNewObject(XComGameState NewState)
{
	local XComGameState_BaseObject StateObject;

	foreach NewState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
	{
		if (StateObject.GetPreviousVersion() == none)
		{
			return StateObject.ObjectID;
		}
	}
	return 0;
}

simulated function bool HasChange(array<XComGameState> NewStates, string ChangeInfo)
{
	local XComGameState NewState;
	local XComGameStateContext_ChangeContainer Context;

	foreach NewStates(NewState)
	{
		Context = XComGameStateContext_ChangeContainer(NewState.GetContext());
		if (Context != none && Context.ChangeInfo == ChangeInfo)
		{
			return true;
		}
	}
	return false;
}
