//---------------------------------------------------------------------------------------
//  FILE:    CoopWorldCleanup.uc
//  PURPOSE: At every map change, the objects that outlive the map drop what they still hold of it, so the engine can
//           collect the map's world. One per map (Ensure, from UIScreenListener_CoopWorldCleanup on each screen). The
//           engine calls OnCleanupWorld on it inside LoadMap (UWorld::CleanupWorld), before the garbage collection
//           that has to free the old world: a save load from any screen, Restart Mission, the way to or from the
//           Avenger, the main menu, a guest's map load. The base game's multiplayer ruleset and its Load screen use the
//           same event for the same reason (X2TacticalMPGameRuleset.Cleanup, UILoadGame.OnCleanupWorld).
//
//           Why: LoadMap stops the game ("World ... not cleaned up by garbage collection!", UnGame.cpp:3107) when an
//           object of the root set still reaches the old world. The root set holds the engine's objects (XComEngine, its
//           network manager, history and event manager), every class default object (each UIScreenListener is one) and
//           every plain Object they reach (the mod's singletons in the network manager's delegate lists).
//
//           What is dropped here:
//           - The network manager's ContextHistory. While the manager has a connection, a listening server included,
//             X2GameRuleset.SubmitGameStateContext hands it every context a player's input built (bSendGameState: the
//             HUD's confirm, a path click, End Turn; SDK X2GameRuleset.uc:236-243). QueueContextForSending
//             (XCom2.exe+0xdf8710) adds the context to ContextHistory and stops there, since bPauseGameStateSending is
//             true (XComGame.ini): the entry is never sent, and only ResetConnectionData (+0xdfd950) empties the list;
//             the mod calls that when it closes a connection, not when a map changes with the connection open. A shot's
//             context keeps its projectile's touch events (InputContext.ProjectileEvents[].TraceInfo.HitComponent): the
//             mesh of the unit it hit, or a wall of the map. Live game 2026-12-06: the host loaded a mid-mission save
//             from the pause menu with its guest connected; the kept XComGameStateContext_Ability_4161 held
//             XComAlienPawn_19's mesh, so the old map stayed and the game stopped at the assert.
//           - Screens and lists of the map that a screen listener keeps (UIScreenListener_CoopLoadScreen,
//             UIScreenListener_CoopOwnerButton: each one's ForgetWorld).
//           A new field of a rooted object that holds a context, a state object or an actor of the map is dropped
//           here too.
//---------------------------------------------------------------------------------------
class CoopWorldCleanup extends Actor;

// A map's first screen: this map gets its cleanup.
static function Ensure()
{
	local WorldInfo WI;
	local CoopWorldCleanup Cleanup;

	WI = class'WorldInfo'.static.GetWorldInfo();
	if (WI == none)
	{
		return;
	}
	foreach WI.DynamicActors(class'CoopWorldCleanup', Cleanup)
	{
		return;
	}
	WI.Spawn(class'CoopWorldCleanup');
	`log("world cleanup: map" @ WI.GetMapName() @ "gets its cleanup: at its unload the objects that outlive it drop what they hold of it",, 'CoopWorld');
}

event PostBeginPlay()
{
	super.PostBeginPlay();
	SubscribeToOnCleanupWorld();
}

event Destroyed()
{
	UnsubscribeFromOnCleanupWorld();
	super.Destroyed();
}

simulated event OnCleanupWorld()
{
	ForgetWorld(WorldInfo.GetMapName());
	class'CoopLink'.static.MapUnloaded();    // a server open from here on came over this map change (CoopLink.ServerFromEarlierMap)
	super.OnCleanupWorld();
}

// The map MapName unloads: everything that outlives it drops what it holds of it.
static function ForgetWorld(string MapName)
{
	local XComGameStateNetworkManager NetMgr;
	local int Kept, Hits, Screens;

	NetMgr = `XCOMNETMANAGER;
	Kept = KeptContexts(NetMgr, Hits);
	NetMgr.ContextHistory.Length = 0;
	Screens = UIScreenListener_CoopLoadScreen(DefaultObject(class'UIScreenListener_CoopLoadScreen')).ForgetWorld()
		+ UIScreenListener_CoopOwnerButton(DefaultObject(class'UIScreenListener_CoopOwnerButton')).ForgetWorld();
	class'CoopSharedMovie'.static.MapUnloads();
	`log("world cleanup: map" @ MapName @ "unloads; dropped what outlives it so its world can be collected:" @ Kept
		@ "kept contexts of the network manager," @ Hits @ "with a hit component;" @ Screens @ "screens or lists kept by screen listeners",, 'CoopWorld');
}

// The contexts the network manager keeps (see the top of this file), and in Hits how many of them hold a component a
// projectile touched.
static function int KeptContexts(XComGameStateNetworkManager NetMgr, out int Hits)
{
	local XComGameStateContext_Ability Ability;
	local int i, Touch;

	Hits = 0;
	for (i = 0; i < NetMgr.ContextHistory.Length; i++)
	{
		Ability = XComGameStateContext_Ability(NetMgr.ContextHistory[i].ContextRef);
		if (Ability == none)
		{
			continue;
		}
		for (Touch = 0; Touch < Ability.InputContext.ProjectileEvents.Length; Touch++)
		{
			if (Ability.InputContext.ProjectileEvents[Touch].TraceInfo.HitComponent != none)
			{
				Hits++;
				break;
			}
		}
	}
	return NetMgr.ContextHistory.Length;
}

// A class's default object: a screen listener's events run on it, so its fields are the listener's.
static function Object DefaultObject(class ObjectClass)
{
	return FindObject(PathName(ObjectClass.Outer) $ ".Default__" $ ObjectClass.Name, ObjectClass);
}
