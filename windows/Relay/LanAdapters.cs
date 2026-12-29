using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace WheelRelay;

internal sealed record LanAdapter(IPAddress IP,string Name,NetworkInterfaceType Kind,
    bool HasGateway,bool Virtual,int Prefix)
{
    private bool Wireless => Kind==NetworkInterfaceType.Wireless80211;
    private bool Local
    {
        get
        {
            var b=IP.GetAddressBytes();
            return b[0]==10 || b[0]==172 && (b[1]&240)==16 || b[0]==192 && b[1]==168;
        }
    }

    // A default route alone also matches many VPNs. Prefer a LAN with a
    // normal subnet. Keep virtual and point-to-point paths selectable.
    private int Rank => (Virtual?0:100)+(Local?30:0)+(HasGateway?16:0)+
        (Wireless?8:0)+(Prefix<=30?4:0);
    public string Label => $"{IP}   ·   {Name}"+(Virtual?"（虚拟）":"");

    internal static List<LanAdapter> Order(IEnumerable<LanAdapter> all) =>
        all.Where(a=>a.IP.AddressFamily==AddressFamily.InterNetwork && !IPAddress.IsLoopback(a.IP)
                && !a.IP.Equals(IPAddress.Any) && !a.IP.ToString().StartsWith("169.254."))
            .OrderByDescending(a=>a.Rank).ThenBy(a=>a.Name,StringComparer.OrdinalIgnoreCase)
            .ThenBy(a=>a.IP.ToString(),StringComparer.Ordinal).DistinctBy(a=>a.IP).ToList();

    internal static bool IsVirtual(NetworkInterfaceType type,string description,IPAddress ip)
    {
        var b=ip.GetAddressBytes();
        // 198.18.0.0/15 is commonly assigned to proxy TUN devices.
        if(b[0]==198 && (b[1]==18 || b[1]==19)) return true;
        if(type==NetworkInterfaceType.Tunnel || type==NetworkInterfaceType.Ppp || (int)type==53) return true;
        string[] tokens=["virtual","hyper-v","vmware","vpn","wintun","wireguard","tun adapter","tap-windows","tailscale","zerotier","mihomo"];
        return tokens.Any(word=>description.Contains(word,StringComparison.OrdinalIgnoreCase));
    }

    public static List<LanAdapter> Available()
    {
        var items=new List<LanAdapter>();
        foreach(var n in NetworkInterface.GetAllNetworkInterfaces())
        {
            try
            {
                if(n.OperationalStatus!=OperationalStatus.Up || n.NetworkInterfaceType==NetworkInterfaceType.Loopback) continue;
                var properties=n.GetIPProperties();
                var gateway=properties.GatewayAddresses.Any(g=>g.Address.AddressFamily==AddressFamily.InterNetwork &&
                    !g.Address.Equals(IPAddress.Any));
                foreach(var unicast in properties.UnicastAddresses)
                {
                    var ip=unicast.Address;
                    if(ip.AddressFamily!=AddressFamily.InterNetwork ||
                       unicast.DuplicateAddressDetectionState is DuplicateAddressDetectionState.Tentative
                           or DuplicateAddressDetectionState.Duplicate or DuplicateAddressDetectionState.Invalid) continue;
                    var virtualNic=IsVirtual(n.NetworkInterfaceType,n.Description+" "+n.Name,ip);
                    items.Add(new(ip,n.Name,n.NetworkInterfaceType,gateway,virtualNic,unicast.PrefixLength));
                }
            }
            catch(NetworkInformationException) { /* The adapter disappeared during enumeration. */ }
        }
        return Order(items);
    }
}
