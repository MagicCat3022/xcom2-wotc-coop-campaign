// The heartbeat's tick logs the native DLL's counts of the link while something holds the link back: a stall the
// heartbeat names, or data that waits on the link, at most every NET_LOG_SECONDS; a packet that failed its read since
// the last ask logs at once. A quiet link logs nothing. A DLL whose features do not name "netstat" is not asked, and
// an answer that is not a netstat answer (an older DLL's error) logs nothing.
// Break: CoopNative.TickNetStat logs at every tick (no NET_LOG_SECONDS), holds a read failure for NET_LOG_SECONDS,
// logs the same read failures again, or asks a DLL without "netstat".
class CoopTest_NativeNetStatLogged extends CoopScriptTest;

function Run()
{
	class'CoopNative'.default.StatusLine = "coopnative 1 version=0.3.1 exe=steam-8270065 safe=0"
		@ "features=crash,delayednak,resendtimer,noackbadpacket,netstat";
	class'CoopNative'.default.NetLoggedAt = 0;
	class'CoopNative'.default.NetReadFails = 0;
	class'CoopNative'.default.LastNetLog = "";
	class'CoopNative'.default.TestNetStat = Answer(0, 0);
	class'CoopNative'.static.TickNetStat("");
	ExpectStr("the netstat logged for a quiet link", class'CoopNative'.default.LastNetLog, "");
	class'CoopNative'.static.TickNetStat("the host sent no beat for 7 s");
	ExpectStr("the netstat logged for a late host", class'CoopNative'.default.LastNetLog, "the host sent no beat for 7 s");
	class'CoopNative'.static.TickNetStat("the host sent no beat for 8 s");
	ExpectStr("the netstat logged at the next tick", class'CoopNative'.default.LastNetLog, "the host sent no beat for 7 s");
	class'CoopNative'.default.TestNetStat = Answer(0, 2);
	class'CoopNative'.static.TickNetStat("");
	ExpectStr("the netstat logged for packets that failed their read", class'CoopNative'.default.LastNetLog,
		"packets from a partner that failed their read since the last ask: 2");
	class'CoopNative'.default.LastNetLog = "";
	class'CoopNative'.default.NetLoggedAt -= class'CoopNative'.const.NET_LOG_SECONDS;
	class'CoopNative'.static.TickNetStat("");
	ExpectStr("the netstat logged for the same read failures", class'CoopNative'.default.LastNetLog, "");
	class'CoopNative'.default.TestNetStat = Answer(1, 2);
	class'CoopNative'.static.TickNetStat("");
	ExpectStr("the netstat logged while data waits", class'CoopNative'.default.LastNetLog,
		"channels that hold data back: 1");

	class'CoopNative'.default.NetLoggedAt = 0;
	class'CoopNative'.default.LastNetLog = "";
	class'CoopNative'.default.TestNetStat = "coopnative error unknown command \"netstat\" (status, events, menu, play)";
	class'CoopNative'.static.TickNetStat("the host sent no beat for 9 s");
	ExpectStr("the netstat logged for an error answer", class'CoopNative'.default.LastNetLog, "");
	class'CoopNative'.default.StatusLine = "coopnative 1 version=0.3.0 exe=steam-8270065 safe=0 features=crash";
	class'CoopNative'.default.TestNetStat = Answer(1, 0);
	class'CoopNative'.default.TestAsked.Length = 0;
	class'CoopNative'.static.TickNetStat("the host sent no beat for 9 s");
	Expect(class'CoopNative'.default.TestAsked.Find("netstat") == INDEX_NONE,
		"a DLL that does not count the link was asked for netstat");
	ExpectStr("the netstat logged for a DLL that does not count the link", class'CoopNative'.default.LastNetLog, "");
}

// The DLL's answer to "netstat" for one channel
static function string Answer(int Waiting, int ReadFails)
{
	return "coopnative netstat on=delayednak,resendtimer,noackbadpacket,netstat n=1 waiting=" $ Waiting
		@ "readfail=" $ ReadFails $ Chr(10)
		$ "ch=2 conn=1e374000 st=3 open=1 sent=40 recv=38 naks=3 resent=2 saved=1 timed=0 readfail=" $ ReadFails
		@ "out=" $ (Waiting > 0 ? 127 : 0) @ "unacked=" $ (Waiting > 0 ? 20 : 0) @ "oldest=" $ (Waiting > 0 ? 700 : 0)
		@ "q=" $ (Waiting > 0 ? 60 : 0) @ "in=0 deafms=0 heard=12 rtt=120";
}
