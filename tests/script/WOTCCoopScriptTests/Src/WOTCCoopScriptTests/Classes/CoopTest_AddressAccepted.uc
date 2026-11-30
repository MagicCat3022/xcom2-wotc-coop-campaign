// The address box joins a dotted IPv4 address with or without a port: "192.168.1.20" at the default port, spaces
// ignored, and the limits of an address (each octet 255) and of a port (1 to 65535) still join.
// Break: CoopMenu.ParseAddress caps an octet at 254 or a port at 65534, or joins an address without a port at a port
// other than CoopLink.DefaultPort.
class CoopTest_AddressAccepted extends CoopScriptTest;

function Run()
{
	class'CoopLink'.default.DefaultPort = 7778;
	ExpectStr("an address without a port", Parsed("192.168.1.20"), "192.168.1.20:7778");
	ExpectStr("an address and a port, with spaces", Parsed(" 10.0.0.5 : 7790 "), "10.0.0.5:7790");
	ExpectStr("the highest address and port", Parsed("255.255.255.255:65535"), "255.255.255.255:65535");
	ExpectStr("the lowest address and port", Parsed("0.0.0.0:1"), "0.0.0.0:1");
}

// "host:port" as the address box would join it, "refused" for text it refuses
static function string Parsed(string Text)
{
	local string Host;
	local int Port;

	if (!class'CoopMenu'.static.ParseAddress(Text, Host, Port))
	{
		return "refused";
	}
	return Host $ ":" $ Port;
}
