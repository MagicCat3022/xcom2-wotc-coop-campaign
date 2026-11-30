// The address box refuses text that is no dotted IPv4 address, with or without a port: a host name, an octet above
// 255, three octets, a port of 0 or above 65535, a port with a letter, two ports.
// Break: CoopMenu.ParseAddress takes an octet up to 256 or a port up to 65536, takes a port of 0, or takes three
// octets.
class CoopTest_AddressRefused extends CoopScriptTest;

function Run()
{
	class'CoopLink'.default.DefaultPort = 7778;
	ExpectStr("a host name", class'CoopTest_AddressAccepted'.static.Parsed("host.example.com"), "refused");
	ExpectStr("an octet of 256", class'CoopTest_AddressAccepted'.static.Parsed("192.168.1.256"), "refused");
	ExpectStr("three octets", class'CoopTest_AddressAccepted'.static.Parsed("192.168.1"), "refused");
	ExpectStr("a port of 0", class'CoopTest_AddressAccepted'.static.Parsed("192.168.1.20:0"), "refused");
	ExpectStr("a port of 65536", class'CoopTest_AddressAccepted'.static.Parsed("192.168.1.20:65536"), "refused");
	ExpectStr("a port with a letter", class'CoopTest_AddressAccepted'.static.Parsed("192.168.1.20:77a8"), "refused");
	ExpectStr("two ports", class'CoopTest_AddressAccepted'.static.Parsed("192.168.1.20:7778:7779"), "refused");
}
