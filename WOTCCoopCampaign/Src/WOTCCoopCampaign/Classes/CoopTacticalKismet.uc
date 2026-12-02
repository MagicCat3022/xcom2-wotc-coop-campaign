//---------------------------------------------------------------------------------------
//  FILE:    CoopTacticalKismet.uc
//  PURPOSE: The mission's kismet state travels with the turn. Kismet runs only on the machine that plays
//           the turn: its own actions and turn rules fire the map's events there, while a watching machine
//           replays frames, which fire none. Kismet variables and event counts live outside the history,
//           so without this the guest's kismet keeps the map's defaults: on an Avenger defense the guest's
//           RNF.OnslaughtMaxWaves stayed 3 (host 20), Mission.Objective 0 (host 2348), XCom.Squad.UnitsDeployed
//           0 (host 4) (run 20261128-102321-test_missiontimer_coop).
//           The machine that hands the turn over sends, ahead of the switch: every kismet int, float, bool and
//           game-state object variable, every event's trigger count and enabled flag, and every gate's open
//           flag. The receiver applies them before it begins its turn. Each object travels with the CRC of its
//           key and the CRC of its level's key, and the receiver sets each object it holds with the same key.
//           The key is the object's path name, except for a parcel the game streams in as a copy of its map: that
//           level's name carries an instance number each process counts for itself (lg_Factory_03_153 on the
//           host, lg_Factory_03_259 on a guest, run 20261129-190949-test_kismetrelay; a host that loaded a
//           mid-mission save has two-digit ones), so the key names such a level by its map and its offset on the
//           plot.
//           The two machines do not hold the same levels. The machine that creates a unit streams in its
//           character's cinematic maps (XComGameState_Unit.PostCreateInit): the host's @dropunit ChosenWarlock
//           brought CIN_XP_ChosenAssassin and CIN_XP_ChosenWarlock, 178 objects the guest did not hold (run
//           20261129-210204-test_effects_guest). The host builds the evac zone's blueprint level when it
//           visualizes the zone's placement (X2Actor_EvacZone.InitEvacZone): on a Chosen ambush BP_Evac_Zone, 14
//           objects, which the guest, watching from a later frame, did not hold (run
//           20261129-210201-test_ambush_guestclock). The objects of a level only one machine holds keep their
//           own state; an object without a match in a level both machines hold is logged as not applied.
//           Not carried, counted and named by class in the "kismet state sent" line: latent actions still
//           running when the turn passes (SeqAct_Latent: their actors live on the sender's map), object
//           variables holding actors other than units (map actors, pawns), and state kept inside other actions
//           rather than in a variable.
//---------------------------------------------------------------------------------------
class CoopTacticalKismet extends Object config(CoopCampaign);

const CHUNK = 200;    // ints per remote command

struct KismetObject
{
	var string Key;
	var string Level;      // the key of the object's level
	var int Code;          // CRC of Key
	var int LevelCode;     // CRC of Level
	var SequenceObject Object;
};

// What a receiver did with the sender's objects
struct KismetMatch
{
	var int Applied;              // objects both machines hold: set to the sender's value
	var int Changed;              // int and bool variables whose value that changed
	var int SenderOnly;           // the sender's objects in levels this machine does not hold
	var int SenderOnlyLevels;
	var string LocalOnlyLevels;   // levels the sender does not hold
	var int Unmatched;            // objects in levels both machines hold, without a match on the other or
	                              // sharing their code with another object
	var string UnmatchedLevels;
};

var config array<int> Incoming;      // receiver: the transfer so far, three ints per object (Pack)
var config int IncomingTotal;        // receiver: ints the transfer has in all

// The kismet objects whose state travels, keyed.
static function array<KismetObject> Collect()
{
	local array<SequenceObject> All, Found;
	local array<KismetObject> Empty;
	local array<Object> Levels;
	local array<string> LevelKeys;
	local WorldInfo World;
	local LevelStreaming Streaming;
	local Sequence Root;
	local SequenceObject Entry;

	World = class'WorldInfo'.static.GetWorldInfo();
	Root = World.GetGameSequence();
	if (Root == none)
	{
		return Empty;
	}
	Root.FindSeqObjectsByClass(class'SeqVar_Int', true, Found);
	foreach Found(Entry) All.AddItem(Entry);
	Found.Length = 0;
	Root.FindSeqObjectsByClass(class'SeqVar_Float', true, Found);
	foreach Found(Entry) All.AddItem(Entry);
	Found.Length = 0;
	Root.FindSeqObjectsByClass(class'SeqVar_Bool', true, Found);
	foreach Found(Entry) All.AddItem(Entry);
	Found.Length = 0;
	Root.FindSeqObjectsByClass(class'SeqVar_Object', true, Found);
	foreach Found(Entry) All.AddItem(Entry);
	Found.Length = 0;
	Root.FindSeqObjectsByClass(class'SequenceEvent', true, Found);
	foreach Found(Entry) All.AddItem(Entry);
	Found.Length = 0;
	Root.FindSeqObjectsByClass(class'SeqAct_Gate', true, Found);
	foreach Found(Entry) All.AddItem(Entry);
	// a map streamed in as itself keeps its package's name and the level name PersistentLevel
	foreach World.StreamingLevels(Streaming)
	{
		if (Streaming.LoadedLevel != none && Streaming.LoadedLevel.Name != 'PersistentLevel')
		{
			Levels.AddItem(Streaming.LoadedLevel);
			LevelKeys.AddItem(LevelKey(Streaming.LoadedLevel.Name, Streaming.Offset));
		}
	}
	return KeyObjects(All, Levels, LevelKeys);
}

// LevelKeys[i] stands for Levels[i]'s path name in the key of each object inside that level; an object in no such
// level belongs to its package.
static function array<KismetObject> KeyObjects(array<SequenceObject> Objects, array<Object> Levels,
	array<string> LevelKeys)
{
	local array<KismetObject> Keyed;
	local KismetObject Item;
	local SequenceObject Entry;
	local Object Holder;
	local int Index;

	foreach Objects(Entry)
	{
		Item.Object = Entry;
		Item.Key = PathName(Entry);
		Item.Level = Left(Item.Key, InStr(Item.Key, "."));
		for (Holder = Entry.Outer; Holder != none; Holder = Holder.Outer)
		{
			Index = Levels.Find(Holder);
			if (Index != INDEX_NONE)
			{
				Item.Key = LevelKeys[Index] $ Mid(Item.Key, Len(PathName(Holder)));
				Item.Level = LevelKeys[Index];
				break;
			}
		}
		Item.Code = class'XComEngine'.static.GetStringCRC(Item.Key);
		Item.LevelCode = class'XComEngine'.static.GetStringCRC(Item.Level);
		Keyed.AddItem(Item);
	}
	return Keyed;
}

// A level streamed in as a copy of map M is named M_<instance number>: the key is M and the level's offset
static function string LevelKey(name LevelName, vector Offset)
{
	local string Map, Suffix;
	local int Cut;

	Map = string(LevelName);
	Cut = InStr(Map, "_", true);
	Suffix = Mid(Map, Cut + 1);
	if (Cut != INDEX_NONE && string(int(Suffix)) == Suffix)
	{
		Map = Left(Map, Cut);
	}
	return Map $ "@" $ Round(Offset.X) $ "," $ Round(Offset.Y) $ "," $ Round(Offset.Z);
}

// A game-state object by its id, a unit's visualizer by -(its unit's id) - 1; 0 = none, -1 = an object that
// cannot travel (the receiver keeps its own).
static function int ObjectCode(Object Value)
{
	if (Value == none)
	{
		return 0;
	}
	if (XComGameState_BaseObject(Value) != none)
	{
		return XComGameState_BaseObject(Value).ObjectID;
	}
	if (XGUnit(Value) != none)
	{
		return -XGUnit(Value).ObjectID - 1;
	}
	return -1;
}

// An object's state as one int; an event's is its trigger count times two plus its enabled flag
static function int ValueOf(SequenceObject Entry)
{
	if (SeqVar_Int(Entry) != none)
	{
		return SeqVar_Int(Entry).IntValue;
	}
	if (SeqVar_Float(Entry) != none)
	{
		return Round(SeqVar_Float(Entry).FloatValue * 1000.0f);
	}
	if (SeqVar_Bool(Entry) != none)
	{
		return SeqVar_Bool(Entry).bValue;
	}
	if (SeqVar_Object(Entry) != none)
	{
		return ObjectCode(SeqVar_Object(Entry).GetObjectValue());
	}
	if (SeqAct_Gate(Entry) != none)
	{
		return SeqAct_Gate(Entry).bOpen ? 1 : 0;
	}
	return SequenceEvent(Entry).TriggerCount * 2 + (SequenceEvent(Entry).bEnabled ? 1 : 0);
}

// Sets an object's state from ValueOf's int; 1 when an int or bool variable changed
static function int SetValue(SequenceObject Entry, int Value)
{
	local int Changed;

	if (SeqVar_Int(Entry) != none)
	{
		Changed = SeqVar_Int(Entry).IntValue != Value ? 1 : 0;
		SeqVar_Int(Entry).IntValue = Value;
	}
	else if (SeqVar_Float(Entry) != none)
	{
		SeqVar_Float(Entry).FloatValue = Value / 1000.0f;
	}
	else if (SeqVar_Bool(Entry) != none)
	{
		Changed = SeqVar_Bool(Entry).bValue != Value ? 1 : 0;
		SeqVar_Bool(Entry).bValue = Value;
	}
	else if (SeqVar_Object(Entry) != none)
	{
		if (Value == 0)
		{
			SeqVar_Object(Entry).SetObjectValue(none);
		}
		else if (Value > 0)
		{
			SeqVar_Object(Entry).SetObjectValue(`XCOMHISTORY.GetGameStateForObjectID(Value));
		}
		else if (Value < -1)
		{
			SeqVar_Object(Entry).SetObjectValue(`XCOMHISTORY.GetVisualizer(-Value - 1));
		}
	}
	else if (SeqAct_Gate(Entry) != none)
	{
		SeqAct_Gate(Entry).bOpen = Value != 0;
	}
	else
	{
		SequenceEvent(Entry).TriggerCount = Value >> 1;
		SequenceEvent(Entry).bEnabled = (Value & 1) != 0;
	}
	return Changed;
}

// The transfer: each object's code, level code and value
static function array<int> Pack(array<KismetObject> Objects)
{
	local array<int> Packed;
	local KismetObject Item;

	foreach Objects(Item)
	{
		Packed.AddItem(Item.Code);
		Packed.AddItem(Item.LevelCode);
		Packed.AddItem(ValueOf(Item.Object));
	}
	return Packed;
}

static function AddName(out string Names, string Name)
{
	if (InStr(" " $ Names $ " ", " " $ Name $ " ") == INDEX_NONE)
	{
		Names = Names == "" ? Name : Names @ Name;
	}
}

// Sets each object of Local (Collect) whose code the sender packed (Pack) to the sender's value. Objects are found by
// code (Find), not by walking two sorted lists: Sort with a script delegate leaves an array of a few hundred objects
// out of order. A code two objects share, on either machine, applies to neither.
static function KismetMatch Match(array<KismetObject> Local, array<int> Packed)
{
	local KismetMatch Result;
	local array<int> SenderCodes, SenderLevels, LocalLevels, Shared;
	local array<string> LocalLevelNames;
	local int i, Index;

	for (i = 0; i < Packed.Length; i += 3)
	{
		SenderCodes.AddItem(Packed[i]);
		if (SenderCodes.Find(Packed[i]) != SenderCodes.Length - 1)
		{
			Shared.AddItem(Packed[i]);
		}
		if (SenderLevels.Find(Packed[i + 1]) == INDEX_NONE)
		{
			SenderLevels.AddItem(Packed[i + 1]);
		}
	}
	for (i = 0; i < Local.Length; i++)
	{
		if (Local.Find('Code', Local[i].Code) != i)
		{
			Shared.AddItem(Local[i].Code);
		}
		if (LocalLevels.Find(Local[i].LevelCode) == INDEX_NONE)
		{
			LocalLevels.AddItem(Local[i].LevelCode);
			LocalLevelNames.AddItem(Local[i].Level);
			if (SenderLevels.Find(Local[i].LevelCode) == INDEX_NONE)
			{
				AddName(Result.LocalOnlyLevels, Local[i].Level);
			}
		}
	}
	for (i = 0; i < SenderLevels.Length; i++)
	{
		Result.SenderOnlyLevels += LocalLevels.Find(SenderLevels[i]) == INDEX_NONE ? 1 : 0;
	}
	// the sender's objects
	for (i = 0; i < SenderCodes.Length; i++)
	{
		Index = Shared.Find(SenderCodes[i]) == INDEX_NONE ? Local.Find('Code', SenderCodes[i]) : INDEX_NONE;
		if (Index != INDEX_NONE)
		{
			Result.Changed += SetValue(Local[Index].Object, Packed[3 * i + 2]);
			Result.Applied++;
			continue;
		}
		Index = LocalLevels.Find(Packed[3 * i + 1]);
		if (Index != INDEX_NONE)
		{
			Result.Unmatched++;
			AddName(Result.UnmatchedLevels, LocalLevelNames[Index]);
		}
		else
		{
			Result.SenderOnly++;
		}
	}
	// this machine's objects without a match, in levels the sender holds
	for (i = 0; i < Local.Length; i++)
	{
		if ((SenderCodes.Find(Local[i].Code) == INDEX_NONE || Shared.Find(Local[i].Code) != INDEX_NONE)
			&& SenderLevels.Find(Local[i].LevelCode) != INDEX_NONE)
		{
			Result.Unmatched++;
			AddName(Result.UnmatchedLevels, Local[i].Level);
		}
	}
	return Result;
}

static function Send()
{
	local array<KismetObject> Objects;
	local KismetObject Item;
	local array<int> Packed;
	local array<byte> Params;
	local SequenceObject Entry;
	local array<SequenceObject> Latent;
	local int Offset, i, Actors, Running;
	local string ActorClasses, LatentClasses;

	ActorClasses = "";
	Objects = Collect();
	Packed = Pack(Objects);
	foreach Objects(Item)
	{
		if (SeqVar_Object(Item.Object) != none && ObjectCode(SeqVar_Object(Item.Object).GetObjectValue()) == -1)
		{
			Actors++;
			if (InStr(ActorClasses, " " $ SeqVar_Object(Item.Object).GetObjectValue().Class.Name $ " ") == INDEX_NONE)
			{
				ActorClasses $= " " $ SeqVar_Object(Item.Object).GetObjectValue().Class.Name $ " ";
			}
		}
	}
	class'WorldInfo'.static.GetWorldInfo().GetGameSequence().FindSeqObjectsByClass(class'SeqAct_Latent', true, Latent);
	foreach Latent(Entry)
	{
		if (SeqAct_Latent(Entry).LatentActors.Length > 0)
		{
			Running++;
			LatentClasses $= " " $ Entry.Class.Name;
		}
	}
	for (Offset = 0; Offset < Packed.Length || Offset == 0; Offset += CHUNK)
	{
		Params.Length = 0;
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Packed.Length, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Offset, Params);
		for (i = Offset; i < Min(Packed.Length, Offset + CHUNK); ++i)
		{
			class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Packed[i], Params);
		}
		`XCOMNETMANAGER.SendRemoteCommand("CoopKismet", Params);
	}
	`log("kismet state sent:" @ Objects.Length @ "objects; not carried:" @ Actors
		@ "object variables holding other actors (" $ Repl(ActorClasses, "  ", " ") $ ")," @ Running
		@ "latent actions running (" $ LatentClasses @ ")",, 'CoopHandoff');
}

// "CoopKismet"(total, offset, ints...), after its sender's slot (CoopTacticalNet.ReceiveKismet): applied once every
// chunk is in.
static function Receive(array<byte> Params)
{
	local int Total, Offset, i;

	Total = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	Offset = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	if (Offset == 0)
	{
		default.Incoming.Length = 0;
		default.IncomingTotal = Total;
	}
	for (i = Offset; i < Min(Total, Offset + CHUNK); ++i)
	{
		default.Incoming.AddItem(class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params));
	}
	if (default.Incoming.Length >= default.IncomingTotal)
	{
		Apply();
	}
}

static function Apply()
{
	local KismetMatch Result;

	Result = Match(Collect(), default.Incoming);
	`log("kismet state applied:" @ Result.Applied @ "of the sender's" @ default.Incoming.Length / 3 @ "objects,"
		@ Result.Changed @ "int and bool variables changed;" @ Result.SenderOnly @ "objects in" @ Result.SenderOnlyLevels
		@ "levels only the sender holds; levels only this machine holds: [" $ Result.LocalOnlyLevels $ "]",, 'CoopHandoff');
	if (Result.Unmatched > 0)
	{
		`log("WARNING kismet state not applied to" @ Result.Unmatched @ "objects in levels both machines hold: ["
			$ Result.UnmatchedLevels $ "]",, 'CoopHandoff');
	}
	default.Incoming.Length = 0;
}
