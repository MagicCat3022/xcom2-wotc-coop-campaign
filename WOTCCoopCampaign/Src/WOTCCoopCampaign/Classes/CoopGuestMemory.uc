//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestMemory.uc
//  PURPOSE: A guest remembers, across game restarts, the hosts it joined (XComCoopGuest.ini in the player's config
//           folder), newest first, at most MAX_HOSTS:
//             - the player slot it had with each host. Soldiers belong to slots, so a guest that joins a host again
//               asks for its old slot and gets its soldiers back, even when several guests rejoin in another order;
//             - the host's player name and the date of the last join that reached the campaign, for the Join co-op
//               screen (CoopJoinScreen). A join that never reached the campaign (no answer, mods refused) keeps its
//               slot but is not listed.
//           The static functions that take a list are the logic; the others apply them to the config and save it.
//           Its own class and file: CoopLink's runtime state is config only so its defaults may be written, and must
//           never be saved.
//---------------------------------------------------------------------------------------
class CoopGuestMemory extends Object config(CoopGuest);

const MAX_HOSTS = 5;

struct RecentHost
{
	var string Host;        // dotted IPv4 address, or a Steam ID when bSteam
	var int Port;
	var bool bSteam;
	var int Slot;           // the player slot this guest had with that host (0 = none yet)
	var string HostName;    // the host player's name ("" until the host's roster names it)
	var string JoinedOn;    // "2026-11-29": the last join that reached the campaign ("" = none: not listed)
};

var config array<RecentHost> Hosts;    // newest first

// ---------------------------------------------------------------- logic

static function int FindHost(const out array<RecentHost> List, string Host, int Port)
{
	local int i;

	for (i = 0; i < List.Length; i++)
	{
		if (List[i].Host == Host && List[i].Port == Port)
		{
			return i;
		}
	}
	return INDEX_NONE;
}

// The host gave this guest a slot. Returns true when the list changed.
static function bool NoteSlot(out array<RecentHost> List, string Host, int Port, bool bSteam, int Slot)
{
	local RecentHost Entry;
	local int i;

	if (Host == "" || Slot <= 0)
	{
		return false;
	}
	i = FindHost(List, Host, Port);
	if (i != INDEX_NONE)
	{
		if (List[i].Slot == Slot && List[i].bSteam == bSteam)
		{
			return false;
		}
		List[i].Slot = Slot;
		List[i].bSteam = bSteam;
		return true;
	}
	Entry.Host = Host;
	Entry.Port = Port;
	Entry.bSteam = bSteam;
	Entry.Slot = Slot;
	List.InsertItem(0, Entry);
	if (List.Length > MAX_HOSTS)
	{
		List.Length = MAX_HOSTS;
	}
	return true;
}

// The guest reached that host's campaign on Today ("2026-11-29"): the host goes first in the list.
static function NoteJoined(out array<RecentHost> List, string Host, int Port, string HostName, string Today)
{
	local RecentHost Entry;
	local int i;

	i = FindHost(List, Host, Port);
	if (i != INDEX_NONE)
	{
		Entry = List[i];
		List.Remove(i, 1);
	}
	else
	{
		Entry.Host = Host;
		Entry.Port = Port;
	}
	Entry.JoinedOn = Today;
	if (HostName != "")
	{
		Entry.HostName = HostName;
	}
	List.InsertItem(0, Entry);
	if (List.Length > MAX_HOSTS)
	{
		List.Length = MAX_HOSTS;
	}
}

// Returns true when the list changed.
static function bool NoteHostName(out array<RecentHost> List, string Host, int Port, string HostName)
{
	local int i;

	i = FindHost(List, Host, Port);
	if (i == INDEX_NONE || HostName == "" || List[i].HostName == HostName)
	{
		return false;
	}
	List[i].HostName = HostName;
	return true;
}

// The hosts whose campaign this guest reached, newest first.
static function array<RecentHost> Joined(const out array<RecentHost> List)
{
	local array<RecentHost> Out;
	local int i;

	for (i = 0; i < List.Length; i++)
	{
		if (List[i].JoinedOn != "")
		{
			Out.AddItem(List[i]);
		}
	}
	return Out;
}

// The slot to ask this host for, 0 = any.
static function int SlotIn(const out array<RecentHost> List, string Host, int Port)
{
	local int i;

	i = FindHost(List, Host, Port);
	return (Host != "" && i != INDEX_NONE) ? List[i].Slot : 0;
}

// ---------------------------------------------------------------- this player's config

// CoopLink.GuestJoined: the host gave this guest a slot.
static function Remember(string Host, int Port, int Slot, optional bool bSteam)
{
	if (NoteSlot(default.Hosts, Host, Port, bSteam, Slot))
	{
		StaticSaveConfig();
		`log("remembered: player" @ Slot @ "with this host",, 'CoopLink');
	}
}

static function int SlotFor(string Host, int Port)
{
	return SlotIn(default.Hosts, Host, Port);
}

// UIScreenListener_CoopMenu: this guest is in the host's campaign (its Avenger or a mission).
static function JoinedCampaign()
{
	if (class'CoopLink'.default.GuestHost == "")
	{
		return;
	}
	JoinedToday(class'CoopLink'.default.GuestHost, class'CoopLink'.default.GuestPort,
		class'CoopRoster'.default.PlayerNames.Length > 0 ? class'CoopRoster'.default.PlayerNames[0] : "");
}

// This guest reached today the campaign of the host HostName at Host:Port; also CoopHarness's @remember with a name.
static function JoinedToday(string Host, int Port, string HostName)
{
	local int Y, Mo, DoW, D, H, Mi, S, Ms;
	local string Today;

	class'WorldInfo'.static.GetWorldInfo().GetSystemTime(Y, Mo, DoW, D, H, Mi, S, Ms);
	Today = Y $ "-" $ (Mo < 10 ? "0" : "") $ Mo $ "-" $ (D < 10 ? "0" : "") $ D;
	NoteJoined(default.Hosts, Host, Port, HostName, Today);
	StaticSaveConfig();
	`log("recent hosts: joined" @ Host $ ":" $ Port @ "on" @ Today,, 'CoopMenu');
}

// CoopRoster, guest: the host's player name arrived.
static function HostNamed(string HostName)
{
	if (NoteHostName(default.Hosts, class'CoopLink'.default.GuestHost, class'CoopLink'.default.GuestPort, HostName))
	{
		StaticSaveConfig();
	}
}

static function array<RecentHost> RecentHosts()
{
	return Joined(default.Hosts);
}
