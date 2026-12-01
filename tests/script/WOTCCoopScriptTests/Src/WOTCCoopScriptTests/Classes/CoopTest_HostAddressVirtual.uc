// The host dialog does not offer the PC's side of a network it hosts (an address in 172.16.0.0/12 ending in .1: WSL,
// Hyper-V, Docker; 192.168.56.0/24: VirtualBox): friends cannot reach it. It warns that another address in
// 172.16.0.0/12, another private address ending in .1 (a Mobile Hotspot, a PC under a .254 router, a VPN server) or one
// in 169.254.0.0/16 (no network address) can belong to a virtual adapter, and still offers it. A home network's
// address shows plainly. Only a virtual adapter's address turns the copy button off.
// Break: CoopMenu.AddressKind counts every private .1 address as virtual, drops the .1 rule or the VirtualBox network,
// ends the 172.16.0.0/12 range one step early or late, or drops 169.254.0.0/16; CoopMenu.OffersAddress offers a
// virtual adapter's address or refuses another kind.
class CoopTest_HostAddressVirtual extends CoopScriptTest;

function Run()
{
	ExpectKind("WSL's adapter", "172.19.64.1", "virtual");
	ExpectKind("the 172 range's first .1", "172.16.0.1", "virtual");
	ExpectKind("the 172 range's last .1", "172.31.255.1", "virtual");
	ExpectKind("VirtualBox's host-only adapter", "192.168.56.1", "virtual");
	ExpectKind("another address on VirtualBox's network", "192.168.56.20", "virtual");
	ExpectKind("a Mobile Hotspot's address", "192.168.137.1", "maybe virtual");
	ExpectKind("a PC on .1 under a .254 router", "192.168.0.1", "maybe virtual");
	ExpectKind("a VPN server on a 10.x network", "10.8.0.1", "maybe virtual");
	ExpectKind("a public address ending in .1", "11.0.0.1", "network");
	ExpectKind("the 172 range's first address", "172.16.0.2", "maybe virtual");
	ExpectKind("the 172 range's last address", "172.31.255.254", "maybe virtual");
	ExpectKind("an address just below the 172 range", "172.15.255.254", "network");
	ExpectKind("an address just above the 172 range", "172.32.0.2", "network");
	ExpectKind("a link-local address", "169.254.10.20", "maybe virtual");
	ExpectKind("a home network's address", "192.168.1.20", "network");
	ExpectKind("a 10.x network's address", "10.0.4.20", "network");
	Expect(!class'CoopMenu'.static.OffersAddress("virtual"), "the copy button copies a virtual adapter's address");
	Expect(class'CoopMenu'.static.OffersAddress("maybe virtual"), "the copy button is off for an address that may be virtual");
	Expect(class'CoopMenu'.static.OffersAddress("network"), "the copy button is off for a home network's address");
	Expect(class'CoopMenu'.static.OffersAddress("tailscale"), "the copy button is off for a Tailscale address");
}

function ExpectKind(string What, string Address, string Kind)
{
	ExpectStr(What $ " (" $ Address $ ")", class'CoopMenu'.static.AddressKind(Address), Kind);
}
