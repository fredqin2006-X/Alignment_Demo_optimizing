using System;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;

public static class Wp7Relay
{
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetNamedPipeServerProcessId(SafePipeHandle pipe, out uint pid);

    public static async Task Run(string localName, string bridgeName, Process game)
    {
        using var lifetime = new CancellationTokenSource();
        game.Exited += (_, __) => lifetime.Cancel();
        game.EnableRaisingEvents = true;
        bool started = false;
        while (!game.HasExited)
        {
            using var local = new NamedPipeServerStream(localName, PipeDirection.InOut, 1,
                PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
            using var bridge = new NamedPipeClientStream(".", bridgeName, PipeDirection.InOut, PipeOptions.Asynchronous);
            await bridge.ConnectAsync(started ? Timeout.Infinite : 60000, lifetime.Token);
            if (!GetNamedPipeServerProcessId(bridge.SafePipeHandle, out uint owner) || owner != game.Id || game.HasExited)
                throw new InvalidOperationException("Bridge pipe belongs to another process");
            if (!started)
            {
                Console.WriteLine("READY " + owner);
                Console.Out.Flush();
                started = true;
            }
            await local.WaitForConnectionAsync(lifetime.Token);
            using var session = CancellationTokenSource.CreateLinkedTokenSource(lifetime.Token);
            var up = local.CopyToAsync(bridge, 65536, session.Token);
            var down = bridge.CopyToAsync(local, 65536, session.Token);
            await Task.WhenAny(up, down);
            session.Cancel();
            // Drain both pumps before disposing this pair. A late reply cannot reach the next client.
            try { await Task.WhenAll(up, down); }
            catch (OperationCanceledException) when (session.IsCancellationRequested) { }
            catch (IOException) { /* Either peer disconnected. Open a new pair. */ }
        }
    }
}
