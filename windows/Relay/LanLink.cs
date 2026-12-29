using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using Wheel.Core;

namespace WheelRelay;

readonly record struct LanHealth(int Datagrams,int Streams,int Invalid,int Authenticated,int Replies,
    string? UdpIssue,string? TcpIssue)
{
    public string Summary(bool linked)
    {
        if(linked) return "已配对，正在传输数据";
        if(UdpIssue!=null && TcpIssue!=null) return "监听中断，请刷新连接";
        if(Invalid>0 && Authenticated==0) return "配对码不匹配，请重新扫码";
        if(Replies>0) return "已发送回复，等待手机确认";
        if(Authenticated>0) return "已收到有效请求，尚未回复";
        if(Streams>0) return "TCP 已到达，等待有效配对请求";
        return "尚未收到手机请求";
    }
}

// Both transports use the very same fixed-length authenticated record.
// Only the chosen local IPv4 address is exposed. No wildcard or broadcast.
sealed class LanLink : IDisposable
{
    private readonly Engine engine;
    private readonly int epoch;
    private readonly UdpClient? udp;
    private readonly TcpListener? tcp;
    private readonly byte[] key=RandomNumberGenerator.GetBytes(16);
    private readonly CancellationTokenSource stop=new();
    private readonly CancellationToken cancel;
    private readonly SemaphoreSlim clients=new(8,8);
    private int datagrams,streams,invalid,authenticated,replies;
    private volatile string? udpIssue,tcpIssue;
    public string Code => Convert.ToHexString(key);
    public string Payload { get; }
    public IPEndPoint Address { get; }
    public string Channels => (udpIssue,tcpIssue) switch
    {
        (null,null)=>"UDP + TCP",
        (null,_)=>"UDP",
        (_,null)=>"TCP",
        _=>"未监听"
    };
    public LanHealth Health => new(Volatile.Read(ref datagrams),Volatile.Read(ref streams),
        Volatile.Read(ref invalid),Volatile.Read(ref authenticated),Volatile.Read(ref replies),udpIssue,tcpIssue);

    public LanLink(IPAddress ip,Engine engine,int port=Wire.Port)
    {
        this.engine=engine;
        epoch=engine.Generation;
        cancel=stop.Token;
        Address=new IPEndPoint(ip,port);
        Payload=$"ETS2W1|{ip}|{Code}";
        try
        {
            // A policy or an existing program may block just one protocol.
            // Keep the other one usable and expose the exact failure in the UI.
            try
            {
                udp=new UdpClient(Address);
                Address=(IPEndPoint)udp.Client.LocalEndPoint!;
            }
            catch(SocketException e) {udpIssue=e.Message;}
            try
            {
                var listener=new TcpListener(Address);
                try {listener.Start(8);}
                catch {listener.Stop();throw;}
                tcp=listener;
                Address=(IPEndPoint)tcp.LocalEndpoint;
            }
            catch(SocketException e) {tcpIssue=e.Message;}
            if(udp==null && tcp==null)
                throw new IOException($"无法监听 {Address}。请检查网卡及端口占用。UDP {udpIssue} / TCP {tcpIssue}");
            if(udp!=null) _=RunUdp(udp);
            if(tcp!=null) _=Accept(tcp);
        }
        catch {Dispose();throw;}
    }

    private bool ReadReport(string peer,byte[] packet)
    {
        if(!Wire.Authenticate(packet,key))
        {
            Interlocked.Increment(ref invalid);
            return false;
        }
        Interlocked.Increment(ref authenticated);
        return engine.Receive(epoch,peer,packet.AsSpan(0,Wire.Length));
    }

    private async Task RunUdp(UdpClient socket)
    {
        long lastSent=-100;
        try
        {
            while(!cancel.IsCancellationRequested)
            {
                try
                {
                    var message=await socket.ReceiveAsync(cancel).ConfigureAwait(false);
                    Interlocked.Increment(ref datagrams);
                    if(!ReadReport(message.RemoteEndPoint.ToString(),message.Buffer)) continue;
                    long now=Environment.TickCount64;
                    if(now-lastSent<38) continue;
                    if(engine.Reply(epoch) is not { } reply) break;
                    await socket.SendAsync(Wire.Sign(reply,key),message.RemoteEndPoint,cancel).ConfigureAwait(false);
                    lastSent=now;
                    Interlocked.Increment(ref replies);
                }
                // ICMP responses to a closed phone socket and oversized packets
                // must not terminate the listener for the next scan.
                catch(SocketException e) when(e.SocketErrorCode is SocketError.ConnectionReset or
                    SocketError.ConnectionRefused or SocketError.MessageSize or SocketError.HostUnreachable or
                    SocketError.NetworkUnreachable or SocketError.NetworkReset) { }
            }
        }
        catch(Exception e) when(e is SocketException or ObjectDisposedException or OperationCanceledException)
        {
            if(!cancel.IsCancellationRequested) udpIssue=e.Message;
        }
    }

    private async Task Accept(TcpListener listener)
    {
        try
        {
            while(!cancel.IsCancellationRequested)
            {
                var client=await listener.AcceptTcpClientAsync(cancel).ConfigureAwait(false);
                if(!clients.Wait(0)) {client.Dispose(); continue;}
                Interlocked.Increment(ref streams);
                _=Serve(client);
            }
        }
        catch(Exception e) when(e is SocketException or ObjectDisposedException or OperationCanceledException or InvalidOperationException)
        {
            if(!cancel.IsCancellationRequested) tcpIssue=e.Message;
        }
    }

    private async Task Serve(TcpClient client)
    {
        string? peer=null;
        try
        {
            client.NoDelay=true;
            peer=$"TCP {client.Client.RemoteEndPoint}";
            using var stream=client.GetStream();
            using var deadline=CancellationTokenSource.CreateLinkedTokenSource(cancel);
            byte[] record=new byte[Wire.DatagramLength];
            while(!cancel.IsCancellationRequested)
            {
                // Bound half-open connections and incomplete records, including
                // the first one. The independent 300 ms drive watchdog still applies.
                deadline.CancelAfter(2500);
                await stream.ReadExactlyAsync(record,deadline.Token).ConfigureAwait(false);
                if(!ReadReport(peer,record) || engine.Reply(epoch) is not { } reply) break;
                await stream.WriteAsync(Wire.Sign(reply,key),deadline.Token).ConfigureAwait(false);
                Interlocked.Increment(ref replies);
            }
        }
        catch(Exception e) when(e is IOException or SocketException or ObjectDisposedException
            or OperationCanceledException or InvalidOperationException)
        {
            // One incomplete/dead client never tears down the other transport.
        }
        finally
        {
            if(peer!=null) engine.EndStream(epoch,peer);
            client.Dispose();
            clients.Release();
        }
    }

    public void Dispose()
    {
        stop.Cancel();
        udp?.Dispose();
        tcp?.Stop();
        stop.Dispose();
    }
}
